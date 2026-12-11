import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Set at build time: flutter build apk --dart-define=API_BASE_URL=https://api.example.com/api/v1
const apiBaseUrl = String.fromEnvironment('API_BASE_URL');

class ApiException implements Exception {
  ApiException(this.message, [this.status]);
  final String message;
  final int? status;
  @override
  String toString() => message;
}

/// The signed-in member's place in a society, as returned by GET /society/me.
class Membership {
  Membership(this.json);
  final Map<String, dynamic> json;
  String get societyId => json['societyId'] as String;
  String get societyName => (json['societyName'] as String?) ?? 'Society';
  String get role => json['role'] as String;
  String? get unitNumber => json['unitNumber'] as String?;
  String? get unitId => json['unitId'] as String?;
  String? get name => json['name'] as String?;
  bool get isGuard => role == 'SECURITY_GUARD' || role == 'guard';
  bool get isOffice => role == 'society_admin' || role == 'committee_member';
}

class _ServerWaking implements Exception {}

class Api {
  Api._();
  static final Api instance = Api._();

  String? societyId;

  /// Tests replace the network, the sign-in token and the server address; the app never sets these.
  @visibleForTesting
  http.Client? httpClient;
  @visibleForTesting
  Future<String?> Function()? idTokenOverride;
  @visibleForTesting
  String? baseUrlOverride;

  String get baseUrl => baseUrlOverride ?? apiBaseUrl;

  Future<void> loadSociety() async {
    final prefs = await SharedPreferences.getInstance();
    societyId = prefs.getString('societyId');
  }

  Future<void> saveSociety(String? id) async {
    final prefs = await SharedPreferences.getInstance();
    societyId = id;
    if (id == null) {
      await prefs.remove('societyId');
    } else {
      await prefs.setString('societyId', id);
    }
  }

  Future<dynamic> get(String path) => _send('GET', path);
  Future<dynamic> post(String path, [Map<String, dynamic>? body]) => _send('POST', path, body);
  Future<dynamic> patch(String path, [Map<String, dynamic>? body]) => _send('PATCH', path, body);
  Future<dynamic> delete(String path) => _send('DELETE', path);

  /// Login + society headers, also used to load private photos.
  Future<Map<String, String>> authHeaders() async {
    if (baseUrl.isEmpty) throw ApiException('App setup is incomplete (API address missing).');
    final String? token;
    final override = idTokenOverride;
    if (override != null) {
      token = await override();
    } else {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) throw ApiException('Please log in again.');
      token = await user.getIdToken();
    }
    if (token == null) throw ApiException('Please log in again.');
    return {'Authorization': 'Bearer $token', if (societyId != null) 'X-Society-Id': societyId!};
  }

  String url(String path) => '$baseUrl$path';

  /// Form fields plus one JPEG photo.
  Future<dynamic> postWithPhoto(String path, Map<String, String> fields, List<int> photoBytes) async {
    final request = http.MultipartRequest('POST', Uri.parse(url(path)));
    request.headers.addAll(await authHeaders());
    request.fields.addAll(fields);
    request.files.add(http.MultipartFile.fromBytes('photo', photoBytes, filename: 'visitor.jpg', contentType: MediaType('image', 'jpeg')));
    return _finish(request, const Duration(seconds: 60));
  }

  Future<dynamic> _send(String method, String path, [Map<String, dynamic>? body]) async {
    Future<http.Request> build() async {
      final request = http.Request(method, Uri.parse(url(path)));
      request.headers.addAll(await authHeaders());
      request.headers['Content-Type'] = 'application/json';
      if (body != null) request.body = jsonEncode(body);
      return request;
    }
    try {
      return await _finish(await build(), const Duration(seconds: 20), wakeUpRetry: method == 'GET');
    } on _ServerWaking {
      // The server may be waking up after being idle (can take about a minute). Reading is safe to repeat once.
      return _finish(await build(), const Duration(seconds: 75));
    }
  }

  Future<dynamic> _finish(http.BaseRequest request, Duration timeout, {bool wakeUpRetry = false}) async {
    http.Response response;
    try {
      final client = httpClient;
      final streamed = await (client == null ? request.send() : client.send(request)).timeout(timeout);
      response = await http.Response.fromStream(streamed).timeout(timeout);
    } on TimeoutException {
      if (wakeUpRetry) throw _ServerWaking();
      throw ApiException('The server is starting up. Please wait a minute and try again.');
    } catch (_) {
      throw ApiException('Internet connection problem. Please try again.');
    }
    // A sleeping server's wake-up page answers 502/503 for a short time.
    if (wakeUpRetry && (response.statusCode == 502 || response.statusCode == 503)) throw _ServerWaking();
    dynamic data;
    try {
      data = response.body.isEmpty ? null : jsonDecode(utf8.decode(response.bodyBytes));
    } catch (_) {
      data = null;
    }
    if (response.statusCode >= 400) {
      final message = data is Map ? data['message'] : null;
      throw ApiException(message is List ? message.join(', ') : (message?.toString() ?? 'Something went wrong (${response.statusCode})'), response.statusCode);
    }
    return data;
  }

  Future<Membership> me() async => Membership(Map<String, dynamic>.from(await get('/society/me') as Map));

  /// Platform-level society directory. The server verifies Firebase identity and active platform-admin status.
  Future<List<Map<String, dynamic>>> platformSocieties() async {
    final data = await get('/platform/societies') as Map;
    final items = data['items'];
    if (items is! List) throw ApiException('Invalid platform society response.');
    return items.map((item) => Map<String, dynamic>.from(item as Map)).toList();
  }

  Future<Map<String, dynamic>> createPlatformSociety(Map<String, dynamic> body) async =>
      Map<String, dynamic>.from(await post('/platform/societies', body) as Map);

  Future<Map<String, dynamic>> updatePlatformSociety(String societyId, Map<String, dynamic> body) async =>
      Map<String, dynamic>.from(await patch('/platform/societies/$societyId', body) as Map);
}

/// Accepts how people type an Indian mobile number: 9876543210, 98765 43210, 919876543210, +91 98765-43210.
String normalizePhone(String value) {
  final digits = value.replaceAll(RegExp(r'[\s-]'), '');
  if (RegExp(r'^[6-9]\d{9}$').hasMatch(digits)) return '+91$digits';
  if (RegExp(r'^91[6-9]\d{9}$').hasMatch(digits)) return '+$digits';
  return digits;
}

/// Indian style: ₹1,500 · ₹12,000 · ₹1,25,000 · ₹1,500.50
String rupees(dynamic paise) {
  final raw = (paise is num ? paise : num.tryParse('$paise') ?? 0).round();
  final sign = raw < 0 ? '-' : '';
  final abs = raw.abs();
  final whole = (abs ~/ 100).toString();
  final rest = abs % 100;
  String grouped;
  if (whole.length <= 3) {
    grouped = whole;
  } else {
    var head = whole.substring(0, whole.length - 3);
    final parts = <String>[];
    while (head.length > 2) {
      parts.insert(0, head.substring(head.length - 2));
      head = head.substring(0, head.length - 2);
    }
    parts.insert(0, head);
    grouped = '${parts.join(',')},${whole.substring(whole.length - 3)}';
  }
  return '$sign₹$grouped${rest == 0 ? '' : '.${rest.toString().padLeft(2, '0')}'}';
}

String shortDateTime(String? iso) {
  if (iso == null) return '—';
  final d = DateTime.tryParse(iso)?.toLocal();
  if (d == null) return '—';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
}

String shortDate(String? iso) => iso == null ? '—' : shortDateTime(iso).split(' ').first;

const statusLabels = <String, String>{
  'expired': 'No answer',
  'open': 'Open', 'assigned': 'Assigned', 'in_progress': 'In progress', 'resolved': 'Resolved', 'closed': 'Closed', 'reopened': 'Reopened',
  'pending': 'Waiting', 'approved': 'Approved', 'rejected': 'Denied',
  'issued': 'Due', 'part_paid': 'Part paid', 'paid': 'Paid', 'overdue': 'Overdue', 'void': 'Cancelled',
  'claimed': 'Being verified', 'verified': 'Verified', 'failed': 'Denied',
};
