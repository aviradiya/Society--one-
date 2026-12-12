// DigiNest Play Store readiness suite.
//
// Runs the real screens against a fake DigiNest server (no Firebase, no network) and checks:
//  1. Role routing: Society Admin, Resident and Security Guard each land on their own screens.
//  2. Pre-Approve Guest in English and Gujarati on 360x800 and 412x915 phones: no overflow,
//     WhatsApp button above the fold, share image a true 1:1 square.
//  3. Guard gate: approved / already used / expired / invalid passes, QR debounce.
//  4. Bills, Notices, Polls, Vehicles and Members render (also with incomplete server data).
//  5. Offline, 25 s cold start and HTTP 500: a clean message and "Try again", never a crash.
//
// Any uncaught exception or RenderFlex overflow fails the test automatically.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:society_one/api.dart';
import 'package:society_one/localization.dart';
import 'package:society_one/main.dart';
import 'package:society_one/screens/bills.dart';
import 'package:society_one/screens/gate.dart';
import 'package:society_one/screens/guest_passes.dart';
import 'package:society_one/screens/home.dart';
import 'package:society_one/screens/join.dart';
import 'package:society_one/screens/notices.dart';
import 'package:society_one/screens/office/members.dart';
import 'package:society_one/screens/office/more.dart';
import 'package:society_one/screens/office/office_home.dart';
import 'package:society_one/screens/platform_admin.dart';
import 'package:society_one/screens/polls.dart';
import 'package:society_one/screens/resident_home.dart';
import 'package:society_one/screens/society_settings.dart';
import 'package:society_one/screens/vehicles.dart';
import 'package:society_one/theme.dart';
import 'package:society_one/visitor_widgets.dart';
import 'package:society_one/widgets.dart';

// ───────────────────────── Fake server ─────────────────────────

typedef Handler = FutureOr<http.Response> Function(http.Request request);

http.Response jsonResponse(Object? body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: {'content-type': 'application/json'});

/// In-memory DigiNest API. Unknown GETs answer an empty list, like a new society.
class FakeServer {
  final routes = <String, Handler>{};
  final calls = <http.Request>[];

  /// When set, every request goes here first (offline, timeouts, server errors).
  Handler? override;

  void on(String method, String path, Object? body, {int status = 200}) => routes['$method $path'] = (_) => jsonResponse(body, status);
  void handle(String method, String path, Handler handler) => routes['$method $path'] = handler;

  int count(String method, String path) => calls.where((r) => r.method == method && _path(r) == path).length;

  static String _path(http.Request r) => r.url.path.replaceFirst('/api/v1', '');

  late final http.Client client = MockClient((request) async {
    calls.add(request);
    final o = override;
    if (o != null) return await o(request);
    final handler = routes['${request.method} ${_path(request)}'];
    if (handler != null) return await handler(request);
    return jsonResponse({'items': []});
  });
}

FakeServer startServer({String? savedSocietyId}) {
  SharedPreferences.setMockInitialValues({if (savedSocietyId != null) 'societyId': savedSocietyId});
  final server = FakeServer();
  Api.instance
    ..httpClient = server.client
    ..idTokenOverride = (() async => 'test-id-token')
    ..baseUrlOverride = 'https://api.diginest.test/api/v1'
    ..societyId = null;
  appLocale.value = const Locale('en');
  JoinScreen.resetAutoOpen();
  return server;
}

// ───────────────────────── Test data ─────────────────────────

const adminJson = {'societyId': 'soc-1', 'societyName': 'Green Park', 'role': 'society_admin', 'unitNumber': 'A-101', 'unitId': 'u-1', 'name': 'Asha', 'unitType': 'FLAT'};
const residentJson = {'societyId': 'soc-1', 'societyName': 'Green Park', 'role': 'resident', 'unitNumber': 'A-101', 'unitId': 'u-1', 'name': 'Ravi', 'unitType': 'FLAT'};
const guardJson = {'societyId': 'soc-1', 'societyName': 'Green Park', 'role': 'SECURITY_GUARD', 'name': 'Mahesh'};

Membership member(Map<String, dynamic> json) => Membership(Map<String, dynamic>.from(json));

String today() {
  final d = DateTime.now();
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

Map<String, dynamic> createdPass() => {
      'id': 'pass-1',
      'passCode': '482913',
      'qrPayload': jsonEncode({'type': 'DIGINEST_VISITOR_PASS', 'passCode': '482913'}),
      'visitorName': 'Kiran Patel',
      'flatNumber': 'A-101',
      'purpose': 'Guest',
      'validDate': today(),
    };

// ───────────────────────── Harness ─────────────────────────

const phone360 = Size(360, 800);
const phone412 = Size(412, 915);

void useScreen(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

/// [textScale] 1.15 is the largest the app allows (DigiNestApp clamps the phone's font size).
Widget app(Widget home, {Locale locale = const Locale('en'), double textScale = 1.0}) => MaterialApp(
      locale: locale,
      supportedLocales: supportedAppLocales,
      localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
      theme: buildAppTheme(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
        child: UnitLabelScope(child: child ?? const SizedBox.shrink()),
      ),
      home: home,
    );

/// Simulates the on-screen keyboard taking the bottom of the phone.
void openKeyboard(WidgetTester tester, {double height = 320}) {
  tester.view.viewInsets = FakeViewPadding(bottom: height);
  addTearDown(tester.view.resetViewInsets);
}

/// A screen as the app shows it from a menu: with its own top bar.
Widget page(String title, Widget body, {Locale locale = const Locale('en')}) =>
    app(Builder(builder: (context) => Scaffold(appBar: AppBar(title: Text(tr(context, title))), body: body)), locale: locale);

/// Lets requests, animations and setState calls finish (spinners never "settle", so no pumpAndSettle).
Future<void> settle(WidgetTester tester, {int frames = 12}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Unmounts everything so periodic refresh timers stop, and checks nothing was thrown.
Future<void> finish(WidgetTester tester) async {
  expect(tester.takeException(), isNull);
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}

/// The app's own wording for [english] in the current language.
String t(WidgetTester tester, String english) => tr(tester.element(find.byType(Scaffold).first), english);

Finder inDialog(Finder finder) => find.descendant(of: find.byType(Dialog), matching: finder);

Future<void> tapText(WidgetTester tester, String text) async {
  final finder = find.text(text).first;
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await settle(tester);
}

// ───────────────────────── 1. Role routing & auth ─────────────────────────

void main() {
  // Every test starts with the default unit label (Flat / ફ્લેટ) unless it sets its own.
  setUp(() => societyUnitLabel.value = UnitLabel.fallback);

  group('Role routing & auth', () {
    testWidgets('Society Admin opens Admin office + member tabs and never the Super Admin console', (tester) async {
      useScreen(tester, phone360);
      final server = startServer();
      // Not a platform admin: the console check is refused.
      server.on('GET', '/platform/societies', {'message': 'Forbidden'}, status: 403);
      server.on('GET', '/me/societies', {
        'items': [{'societyId': 'soc-1', 'societyName': 'Green Park', 'role': 'society_admin'}],
      });
      server.on('GET', '/society/me', adminJson);

      await tester.pumpWidget(app(SocietyAuthGate(authStates: Stream<Object?>.value('admin-uid'))));
      await settle(tester, frames: 20);

      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(OfficeHomeScreen), findsOneWidget);
      expect(find.byType(PlatformAdminScreen), findsNothing);
      expect(find.byType(GateScreen), findsNothing);
      for (final tab in ['Office', 'Bills', 'Notices', 'Polls', 'More']) {
        expect(find.descendant(of: find.byType(NavigationBar), matching: find.text(tab)), findsOneWidget, reason: tab);
      }
      // The admin's own flat (member side) is shown in the header.
      expect(find.text('Flat A-101'), findsOneWidget);
      expect(Api.instance.societyId, 'soc-1');
      expect(server.count('GET', '/platform/societies'), 1);
      await finish(tester);
    });

    testWidgets('Resident opens the resident view with their Flat / House No. filled in and locked', (tester) async {
      useScreen(tester, phone360);
      final server = startServer(savedSocietyId: 'soc-1');
      await Api.instance.loadSociety();
      server.on('GET', '/society/me', residentJson);

      await tester.pumpWidget(app(SocietyAuthGate(authStates: Stream<Object?>.value('resident-uid'))));
      await settle(tester, frames: 20);

      expect(find.byType(ResidentHomeScreen), findsOneWidget);
      expect(find.byType(OfficeHomeScreen), findsNothing);
      expect(find.byType(GateScreen), findsNothing);
      expect(find.byType(PlatformAdminScreen), findsNothing);
      for (final tab in ['Home', 'Bills', 'Notices', 'Polls', 'More']) {
        expect(find.descendant(of: find.byType(NavigationBar), matching: find.text(tab)), findsOneWidget, reason: tab);
      }
      expect(find.text('Flat A-101'), findsOneWidget);
      // No platform console lookup for someone with a society.
      expect(server.count('GET', '/platform/societies'), 0);

      await tapText(tester, '+ Pre-Approve Guest');
      expect(find.byType(GuestPassesScreen), findsOneWidget);
      final flatField = find.widgetWithText(TextField, 'A-101').first;
      expect(flatField, findsOneWidget);
      expect(tester.widget<TextField>(flatField).readOnly, isTrue);
      expect(find.text('Flat number *'), findsOneWidget);
      await finish(tester);
    });

    testWidgets('Security Guard first OTP login auto-joins the pending invitation and opens GuardGateScreen', (tester) async {
      useScreen(tester, phone360);
      final server = startServer();
      server.on('GET', '/platform/societies', {'message': 'Forbidden'}, status: 403);
      server.on('GET', '/me/societies', {'items': []});
      server.on('POST', '/society/invitations/auto-join-guard', {'joined': true, 'societyId': 'soc-1'});
      server.on('GET', '/society/me', guardJson);

      await tester.pumpWidget(app(SocietyAuthGate(authStates: Stream<Object?>.value('guard-uid'))));
      await settle(tester, frames: 20);

      expect(server.count('POST', '/society/invitations/auto-join-guard'), 1);
      expect(Api.instance.societyId, 'soc-1');
      expect(find.byType(GateScreen), findsOneWidget);
      expect(find.byType(ResidentHomeScreen), findsNothing);
      expect(find.byType(OfficeHomeScreen), findsNothing);
      expect(find.byType(PlatformAdminScreen), findsNothing);
      expect(find.byType(JoinScreen), findsNothing);
      expect(find.text('SECURITY GATE'), findsOneWidget);
      expect(find.text('Scan Guest QR'), findsOneWidget);
      await finish(tester);
    });

    testWidgets('Unknown role is refused instead of opening any dashboard', (tester) async {
      useScreen(tester, phone360);
      final server = startServer(savedSocietyId: 'soc-1');
      await Api.instance.loadSociety();
      server.on('GET', '/society/me', {...residentJson, 'role': 'SUPER_ADMIN'});
      server.on('GET', '/platform/societies', {'message': 'Forbidden'}, status: 403);

      await tester.pumpWidget(app(SocietyAuthGate(authStates: Stream<Object?>.value('uid'))));
      await settle(tester, frames: 20);

      expect(find.byType(HomeScreen), findsNothing);
      expect(find.byType(PlatformAdminScreen), findsNothing);
      expect(find.textContaining('Unauthorized'), findsOneWidget);
      await finish(tester);
    });
  });

  // ───────────────────────── 2. Visitor QR pass & localization ─────────────────────────

  group('Pre-Approve Guest QR pass', () {
    for (final size in [phone360, phone412]) {
      for (final language in ['en', 'gu']) {
        final label = '${size.width.toInt()}x${size.height.toInt()} $language';

        testWidgets('renders without overflow, WhatsApp button above the fold, square share image ($label)', (tester) async {
          useScreen(tester, size);
          final server = startServer();
          server.on('POST', '/visitors/pre-approve', createdPass());
          final locale = Locale(language);
          appLocale.value = locale;

          await tester.pumpWidget(page('Pre-Approve Guest', GuestPassesScreen(membership: member(residentJson)), locale: locale));
          await settle(tester);

          final title = language == 'gu' ? 'મહેમાનને પૂર્વ-મંજૂરી' : 'Pre-Approve Guest';
          expect(find.text(title), findsOneWidget);
          expect(find.text(language == 'gu' ? '+ મહેમાનને પૂર્વ-મંજૂરી' : '+ Pre-Approve Guest'), findsOneWidget);
          expect(tester.takeException(), isNull);

          await tester.enterText(find.widgetWithText(TextField, t(tester, 'Guest name *')), 'Kiran Patel');
          await tapText(tester, t(tester, 'Generate QR Pass'));
          await settle(tester);

          expect(server.count('POST', '/visitors/pre-approve'), 1);
          expect(find.byType(Dialog), findsOneWidget);

          // Share button: on screen and tappable without scrolling.
          final shareText = language == 'gu' ? 'WhatsApp પર શેર કરો' : 'Share on WhatsApp';
          final share = inDialog(find.text(shareText));
          expect(share, findsOneWidget);
          expect(share.hitTestable(), findsOneWidget);
          final shareRect = tester.getRect(share);
          expect(shareRect.top, greaterThanOrEqualTo(0));
          expect(shareRect.bottom, lessThanOrEqualTo(size.height), reason: 'WhatsApp button must be above the fold');
          final scrollable = inDialog(find.byType(Scrollable)).first;
          expect(tester.state<ScrollableState>(scrollable).position.pixels, 0);
          expect(inDialog(find.text('482913')), findsWidgets);

          // The exported WhatsApp image: exactly square, and nothing inside is cut off.
          final image = find.byKey(passShareImageKey);
          expect(image, findsOneWidget);
          final box = tester.getRect(image);
          expect(box.width, 400);
          expect(box.height, 400);
          expect(find.descendant(of: image, matching: find.byType(Text)), findsWidgets);
          for (final element in find.descendant(of: image, matching: find.byType(Text)).evaluate()) {
            final rect = tester.getRect(find.byElementPredicate((e) => identical(e, element)));
            expect(box.inflate(0.5).contains(rect.topLeft) && box.inflate(0.5).contains(rect.bottomRight), isTrue,
                reason: 'Text clipped outside the square share image: $rect not in $box');
          }
          final qrRect = tester.getRect(find.descendant(of: image, matching: find.byType(QrImageView)).first);
          expect(box.contains(qrRect.topLeft) && box.inflate(0.5).contains(qrRect.bottomRight), isTrue);

          final boundary = tester.renderObject<RenderRepaintBoundary>(find.ancestor(of: image, matching: find.byType(RepaintBoundary)).first);
          final png = await tester.runAsync(() => boundary.toImage(pixelRatio: 3.0));
          expect(png, isNotNull);
          expect(png!.width, 1200);
          expect(png.height, 1200);
          png.dispose();

          await tapText(tester, t(tester, 'Close'));
          expect(find.byType(Dialog), findsNothing);
          // The new pass is listed below the form.
          await tester.scrollUntilVisible(find.text('Kiran Patel'), 200, scrollable: find.byType(Scrollable).first);
          expect(find.text('Kiran Patel'), findsOneWidget);
          await finish(tester);
        });
      }
    }

    testWidgets('Resident Home pre-approve card fits in Gujarati on a 360px phone', (tester) async {
      useScreen(tester, phone360);
      startServer();
      appLocale.value = const Locale('gu');
      await tester.pumpWidget(app(Scaffold(body: ResidentHomeScreen(membership: member(residentJson), goTo: (_) {})), locale: const Locale('gu')));
      await settle(tester);
      expect(find.text('+ મહેમાનને પૂર્વ-મંજૂરી'), findsOneWidget);
      await finish(tester);
    });

    testWidgets('pass list works offline from passes saved on this phone', (tester) async {
      useScreen(tester, phone360);
      final server = startServer();
      final saved = {'pass-9': {...createdPass(), 'id': 'pass-9', 'visitorName': 'Saved Guest', 'createdAt': DateTime.now().toIso8601String()}};
      SharedPreferences.setMockInitialValues({'diginest_guest_passes_soc-1': jsonEncode(saved)});
      server.override = (_) => throw const SocketException('Network is unreachable');

      await tester.pumpWidget(page('Pre-Approve Guest', GuestPassesScreen(membership: member(residentJson))));
      await settle(tester);
      // The list sits below the form: scroll to it like a person would.
      final list = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(find.text('Showing passes saved on this phone. Pull down to refresh.'), 200, scrollable: list);
      await tester.scrollUntilVisible(find.text('Saved Guest'), 200, scrollable: list);
      expect(find.text('Saved Guest'), findsOneWidget);
      expect(find.text('PIN: 482913'), findsOneWidget);
      await finish(tester);
    });
  });

  // ───────────────────────── 3. Guard QR scan & pass verification ─────────────────────────

  group('GuardGateScreen pass verification', () {
    Future<FakeServer> openGate(WidgetTester tester, {Future<String?> Function(BuildContext)? scanner, Locale locale = const Locale('en')}) async {
      useScreen(tester, phone360);
      final server = startServer();
      server.on('GET', '/visitors/today', {
        'items': [
          {'visitorId': 'v-1', 'visitorName': 'Courier', 'unitNumber': 'A-101', 'visitorType': 'delivery', 'purpose': 'Parcel', 'approvalStatus': 'approved'},
          // Incomplete row from an older server: must not crash the list.
          {'visitorName': 'Unknown'},
        ],
      });
      server.on('GET', '/society/units/directory', {
        'items': [{'unitId': 'u-1', 'unitNumber': 'A-101'}],
      });
      await tester.pumpWidget(app(Scaffold(body: GuardGateScreen(scanner: scanner)), locale: locale));
      await settle(tester);
      return server;
    }

    Future<void> typeCode(WidgetTester tester, String code) async {
      await tapText(tester, t(tester, 'Enter Code'));
      await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), code);
      await tapText(tester, 'OK');
    }

    testWidgets('valid 6-digit code shows APPROVED', (tester) async {
      final server = await openGate(tester);
      expect(find.text('Courier → A-101'), findsOneWidget);
      server.on('POST', '/visitors/verify-pass', {'visitorName': 'Kiran Patel', 'flatNumber': 'A-101', 'purpose': 'guest', 'status': 'APPROVED'});
      await typeCode(tester, '482 913');
      expect(server.count('POST', '/visitors/verify-pass'), 1);
      expect(jsonDecode(server.calls.lastWhere((r) => r.method == 'POST').body), {'passCode': '482913'});
      expect(find.text('Entry Approved'), findsOneWidget);
      expect(find.text('APPROVED'), findsOneWidget);
      expect(find.text('Kiran Patel'), findsOneWidget);
      await tapText(tester, 'Done');
      await finish(tester);
    });

    testWidgets('already used code shows Already Used, not approved', (tester) async {
      final server = await openGate(tester);
      server.on('POST', '/visitors/verify-pass', {'message': 'Already Used', 'statusCode': 409}, status: 409);
      await typeCode(tester, '482913');
      expect(find.text('Pass not valid'), findsOneWidget);
      expect(find.text('Already Used'), findsOneWidget);
      expect(find.text('APPROVED'), findsNothing);
      await tapText(tester, 'Done');
      await finish(tester);
    });

    testWidgets('expired or unknown code shows the server reason', (tester) async {
      final server = await openGate(tester);
      server.on('POST', '/visitors/verify-pass', {'message': 'This pass has expired'}, status: 400);
      await typeCode(tester, '111111');
      expect(find.text('Pass not valid'), findsOneWidget);
      expect(find.text('This pass has expired'), findsOneWidget);
      await tapText(tester, 'Done');
      await finish(tester);
    });

    testWidgets('badly typed code is rejected on the phone without calling the server', (tester) async {
      final server = await openGate(tester);
      await typeCode(tester, '12ab');
      expect(server.count('POST', '/visitors/verify-pass'), 0);
      expect(find.text('Enter or scan a valid 6-digit pass code'), findsOneWidget);
      await finish(tester);
    });

    testWidgets('scanned DigiNest QR is verified; a foreign QR is refused', (tester) async {
      var next = jsonEncode({'type': 'DIGINEST_VISITOR_PASS', 'passCode': '482913'});
      final server = await openGate(tester, scanner: (_) async => next);
      server.on('POST', '/visitors/verify-pass', {'visitorName': 'Kiran Patel', 'flatNumber': 'A-101', 'purpose': 'guest'});

      await tapText(tester, 'Scan Guest QR');
      expect(find.text('APPROVED'), findsOneWidget);
      await tapText(tester, 'Done');

      next = 'https://example.com/not-a-pass';
      await tapText(tester, 'Scan Guest QR');
      expect(find.text('Not a DigiNest pass QR code'), findsOneWidget);
      expect(server.count('POST', '/visitors/verify-pass'), 1);
      await tapText(tester, 'Done');
      await finish(tester);
    });

    testWidgets('rapid duplicate scans send the pass to the server only once', (tester) async {
      final reply = Completer<http.Response>();
      final server = await openGate(tester, scanner: (_) async => '482913');
      server.handle('POST', '/visitors/verify-pass', (_) => reply.future);

      await tester.tap(find.text('Scan Guest QR'));
      await tester.pump();
      await tester.tap(find.text('Scan Guest QR'));
      await tester.pump();
      await tester.tap(find.text('Scan Guest QR'));
      await tester.pump();
      expect(server.count('POST', '/visitors/verify-pass'), 1);

      reply.complete(jsonResponse({'visitorName': 'Kiran Patel', 'flatNumber': 'A-101'}));
      await settle(tester);
      expect(find.text('Entry Approved'), findsOneWidget);
      await tapText(tester, 'Done');
      expect(server.count('POST', '/visitors/verify-pass'), 1);
      await finish(tester);
    });

    testWidgets('gate works offline: clean message, no crash', (tester) async {
      final server = await openGate(tester);
      server.override = (_) => throw const SocketException('Network is unreachable');
      await typeCode(tester, '482913');
      expect(find.text('Pass not valid'), findsOneWidget);
      expect(find.text('Internet connection problem. Please try again.'), findsOneWidget);
      await tapText(tester, 'Done');
      await finish(tester);
    });

    testWidgets('gate screen fits in Gujarati on a 360px phone', (tester) async {
      await openGate(tester, locale: const Locale('gu'));
      expect(find.text('મહેમાનનો QR સ્કેન કરો'), findsOneWidget);
      expect(find.text('કોડ લખો'), findsOneWidget);
      await finish(tester);
    });

    test('camera debounce accepts only the first QR value', () {
      final once = ScanOnce();
      expect(once.accept([null, '   ']), isNull);
      expect(once.done, isFalse);
      expect(once.accept([null, '482913', '999999']), '482913');
      expect(once.accept(['482913']), isNull);
      expect(once.accept(['111111']), isNull);
      expect(once.done, isTrue);
    });

    test('pass code is read from DigiNest QR formats only', () {
      expect(passCodeFromQr('482913'), '482913');
      expect(passCodeFromQr(' 482913\n'), '482913');
      expect(passCodeFromQr(jsonEncode({'type': 'DIGINEST_VISITOR_PASS', 'passCode': '482913'})), '482913');
      expect(passCodeFromQr(jsonEncode({'passCode': 48291})), isNull);
      expect(passCodeFromQr('https://example.com'), isNull);
      expect(passCodeFromQr('{"broken json'), isNull);
      expect(passCodeFromQr(''), isNull);
    });
  });

  // ───────────────────────── 4. Core modules ─────────────────────────

  group('Core modules render without errors', () {
    testWidgets('Bills: due, paid and incomplete invoices', (tester) async {
      useScreen(tester, phone360);
      final server = startServer();
      server.on('GET', '/society/billing/invoices', {
        'items': [
          {'invoiceId': 'i-1', 'status': 'issued', 'billingPeriod': '2026-12-01', 'totalPaise': 150000, 'paidPaise': 0, 'balancePaise': 150000, 'dueDate': '2026-12-10', 'invoiceNumber': 'GP-12'},
          {'invoiceId': 'i-2', 'status': 'paid', 'billingPeriod': '2026-11-01', 'totalPaise': 150000, 'paidPaise': 150000, 'balancePaise': 0},
          {'invoiceId': 'i-3'},
        ],
      });
      await tester.pumpWidget(page('Bills', BillsScreen(membership: member(residentJson))));
      await settle(tester);
      expect(find.textContaining('Maintenance'), findsNWidgets(3));
      expect(find.textContaining('₹1,500'), findsWidgets);
      await finish(tester);
    });

    testWidgets('Notices: resident list and office WhatsApp-shareable notices', (tester) async {
      useScreen(tester, phone360);
      final server = startServer();
      server.on('GET', '/society/notices', {
        'items': [
          {'noticeId': 'n-1', 'title': 'Water off tomorrow', 'body': '10 am to 2 pm', 'priority': 'important', 'publishedAt': '2026-12-10T05:00:00Z'},
          {'noticeId': 'n-2', 'title': null, 'body': null},
        ],
      });
      server.on('GET', '/society/complaints/flat-notices', {
        'items': [{'category': 'Noise', 'message': 'Please keep music low after 10 pm', 'createdAt': '2026-12-09T15:00:00Z'}],
      });
      await tester.pumpWidget(page('Notices', const NoticesScreen()));
      await settle(tester);
      expect(find.text('Water off tomorrow'), findsOneWidget);
      expect(find.text('Please keep music low after 10 pm'), findsOneWidget);
      await finish(tester);

      await tester.pumpWidget(page('Notices', const NoticesManageScreen()));
      await settle(tester);
      expect(find.text('Water off tomorrow'), findsOneWidget);
      expect(find.text('WhatsApp group'), findsWidgets);
      await finish(tester);
    });

    testWidgets('Polls: Yes/No vote is sent once after confirmation', (tester) async {
      useScreen(tester, phone360);
      final server = startServer();
      server.on('GET', '/society/polls', {
        'items': [
          {
            'pollId': 'p-1', 'title': 'Should we install CCTV?', 'isOpen': true, 'canVote': true, 'endsAt': '2026-12-20T18:29:00Z',
            'options': [{'optionId': 'o-yes', 'label': 'Yes'}, {'optionId': 'o-no', 'label': 'No'}],
          },
          {'pollId': 'p-2', 'title': 'Old poll', 'resultsVisible': true, 'options': [{'optionId': 'a', 'label': 'Yes', 'votes': 12}, {'label': null}]},
        ],
      });
      server.on('POST', '/society/polls/p-1/vote', {'ok': true});
      await tester.pumpWidget(page('Polls', PollsScreen(membership: member(residentJson))));
      await settle(tester);
      expect(find.text('Should we install CCTV?'), findsOneWidget);
      expect(find.text('12 votes'), findsOneWidget);

      await tester.tap(find.widgetWithText(RadioListTile<String>, 'Yes'));
      await settle(tester);
      expect(find.text('Submit your vote?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Yes'));
      await settle(tester);
      expect(server.count('POST', '/society/polls/p-1/vote'), 1);
      expect(jsonDecode(server.calls.lastWhere((r) => r.method == 'POST').body), {'optionId': 'o-yes'});
      await finish(tester);
    });

    testWidgets('Vehicle number lookup: directory, search and guard search dialog', (tester) async {
      useScreen(tester, phone360);
      final server = startServer();
      server.on('GET', '/vehicles', {
        'items': [{'id': 'veh-1', 'vehicleNumber': 'GJ05AB1234', 'vehicleType': 'CAR', 'flatNumber': 'A-101', 'ownerName': 'Ravi', 'phoneNumber': '+919876543210', 'unitId': 'u-1'}],
      });
      await tester.pumpWidget(page('Vehicles', VehiclesScreen(membership: member(residentJson))));
      await settle(tester);
      expect(find.text('GJ05AB 1234'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'GJ05');
      await settle(tester);
      expect(server.calls.any((r) => r.url.path.endsWith('/vehicles') && r.url.queryParameters['search'] == 'GJ05'), isTrue);
      await finish(tester);

      await tester.pumpWidget(app(Scaffold(body: GuardGateScreen(scanner: (_) async => null))));
      await settle(tester);
      await tapText(tester, 'Search Vehicles');
      await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), 'GJ05AB1234');
      await tapText(tester, 'OK');
      expect(find.text('Vehicle Directory'), findsOneWidget);
      expect(find.text('GJ05AB 1234'), findsOneWidget);
      await tapText(tester, 'Close');
      await finish(tester);
    });

    for (final language in ['en', 'gu']) {
      testWidgets('Bungalow society: Members screen uses the saved unit label, Guard Name uses the name keyboard ($language)', (tester) async {
        useScreen(tester, phone360);
        societyUnitLabel.value = UnitLabel.presetOf('BUNGALOW')!;
        final server = startServer();
        server.on('GET', '/society/invitations/members', {
          'items': [
            {'membershipId': 'm-1', 'name': 'Asha', 'phone': '+919800000001', 'role': 'society_admin', 'unit': 'A-101', 'status': 'active'},
            {'membershipId': 'm-2', 'name': null, 'phone': null, 'role': 'guard', 'status': 'active'},
          ],
        });
        server.on('GET', '/society/units', {
          'items': [{'unitId': 'u-1', 'unitNumber': 'A-101', 'status': 'active', 'activeMembers': 1}],
        });
        final locale = Locale(language);
        appLocale.value = locale;
        await tester.pumpWidget(page('Flats & Members', MembersScreen(membership: member(adminJson)), locale: locale));
        await settle(tester);
        expect(find.text(language == 'gu' ? 'બંગલો અને સભ્યો' : 'Bungalows & Members'), findsOneWidget);
        expect(find.text(language == 'gu' ? 'બંગલો' : 'Bungalows'), findsOneWidget);
        expect(find.text('Asha'), findsOneWidget);

        await tapText(tester, t(tester, 'Add member'));
        expect(find.descendant(of: find.byType(BottomSheet), matching: find.text(t(tester, 'Add a member'))), findsOneWidget);
        await tapText(tester, t(tester, 'Security Guard'));
        final guardName = find.byKey(const ValueKey('guard-name-field'));
        expect(guardName, findsOneWidget);
        expect(tester.widget<TextField>(guardName).keyboardType, TextInputType.name);
        expect(tester.widget<TextField>(find.byKey(const ValueKey('member-phone-field'))).keyboardType, TextInputType.phone);
        await tester.enterText(guardName, 'Mahesh Solanki');
        await tester.pump();
        expect(find.text('Mahesh Solanki'), findsOneWidget);
        await finish(tester);
      });
    }

    testWidgets('Society Admin office dashboard and resident home render in Gujarati', (tester) async {
      useScreen(tester, phone360);
      startServer();
      appLocale.value = const Locale('gu');
      await tester.pumpWidget(app(HomeScreen(membership: member(adminJson), onLogout: () {}), locale: const Locale('gu')));
      await settle(tester);
      expect(find.byType(OfficeHomeScreen), findsOneWidget);
      await finish(tester);

      await tester.pumpWidget(app(HomeScreen(membership: member(residentJson), onLogout: () {}), locale: const Locale('gu')));
      await settle(tester);
      expect(find.byType(ResidentHomeScreen), findsOneWidget);
      await finish(tester);

      await tester.pumpWidget(app(HomeScreen(membership: member(guardJson), onLogout: () {}), locale: const Locale('gu')));
      await settle(tester);
      expect(find.byType(GateScreen), findsOneWidget);
      await finish(tester);
    });
  });

  // ───────────────────────── 5. Offline / cold start / server errors ─────────────────────────

  group('Offline, cold start and server errors never crash', () {
    const invoices = {
      'items': [{'invoiceId': 'i-1', 'status': 'issued', 'billingPeriod': '2026-12-01', 'totalPaise': 150000, 'paidPaise': 0, 'balancePaise': 150000}],
    };

    Future<FakeServer> openBills(WidgetTester tester, Handler failure) async {
      useScreen(tester, phone360);
      final server = startServer();
      server.on('GET', '/society/billing/invoices', invoices);
      server.override = failure;
      await tester.pumpWidget(page('Bills', BillsScreen(membership: member(residentJson))));
      await settle(tester);
      return server;
    }

    testWidgets('Airplane mode (SocketException): message + Try again recovers', (tester) async {
      final server = await openBills(tester, (_) => throw const SocketException('Network is unreachable'));
      expect(find.text('Internet connection problem. Please try again.'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      expect(tester.takeException(), isNull);

      server.override = null;
      await tapText(tester, 'Try again');
      expect(find.textContaining('Maintenance'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
      await finish(tester);
    });

    testWidgets('Render cold start: a 25 s first answer is retried and the list loads', (tester) async {
      useScreen(tester, phone360);
      final server = startServer();
      var attempts = 0;
      server.handle('GET', '/society/billing/invoices', (_) {
        attempts++;
        if (attempts == 1) return Future<http.Response>.delayed(const Duration(seconds: 25), () => jsonResponse(invoices));
        return jsonResponse(invoices);
      });
      await tester.pumpWidget(page('Bills', BillsScreen(membership: member(residentJson))));
      await tester.pump(const Duration(seconds: 21));
      await settle(tester);
      expect(attempts, 2);
      expect(find.textContaining('Maintenance'), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      await finish(tester);
    });

    testWidgets('Server that never wakes (TimeoutException): clean message + Try again', (tester) async {
      final server = await openBills(tester, (_) => Completer<http.Response>().future);
      await tester.pump(const Duration(seconds: 21));
      await tester.pump(const Duration(seconds: 76));
      await settle(tester);
      expect(find.text('The server is starting up. Please wait a minute and try again.'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      expect(server.calls.length, 2);
      await finish(tester);
    });

    testWidgets('Timeout thrown by the network layer is handled', (tester) async {
      await openBills(tester, (_) => throw TimeoutException('slow'));
      expect(find.text('The server is starting up. Please wait a minute and try again.'), findsOneWidget);
      await finish(tester);
    });

    testWidgets('HTTP 500 with a message and HTTP 500 HTML page', (tester) async {
      await openBills(tester, (_) => jsonResponse({'message': 'Internal server error'}, 500));
      expect(find.text('Internal server error'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      await finish(tester);

      await openBills(tester, (_) => http.Response('<html>Bad Gateway</html>', 500));
      expect(find.text('Something went wrong (500)'), findsOneWidget);
      await finish(tester);
    });

    testWidgets('Unexpected server data (list instead of object) shows a friendly error', (tester) async {
      await openBills(tester, (_) => jsonResponse(['not', 'an', 'object']));
      expect(find.text(unexpectedResponseMessage), findsOneWidget);
      await finish(tester);
    });

    testWidgets('App start offline shows the error and Try again, then opens the home screen', (tester) async {
      useScreen(tester, phone360);
      final server = startServer(savedSocietyId: 'soc-1');
      await Api.instance.loadSociety();
      server.on('GET', '/society/me', residentJson);
      server.override = (_) => throw const SocketException('Network is unreachable');

      await tester.pumpWidget(app(SocietyAuthGate(authStates: Stream<Object?>.value('uid'))));
      await settle(tester, frames: 20);
      expect(find.text('Internet connection problem. Please try again.'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      // A network error must not forget the society.
      expect(Api.instance.societyId, 'soc-1');

      server.override = null;
      await tapText(tester, 'Try again');
      await settle(tester, frames: 20);
      expect(find.byType(ResidentHomeScreen), findsOneWidget);
      await finish(tester);
    });

    testWidgets('App start with HTTP 500 shows the server message', (tester) async {
      useScreen(tester, phone360);
      final server = startServer(savedSocietyId: 'soc-1');
      await Api.instance.loadSociety();
      server.on('GET', '/society/me', {'message': 'Database unavailable'}, status: 500);
      await tester.pumpWidget(app(SocietyAuthGate(authStates: Stream<Object?>.value('uid'))));
      await settle(tester, frames: 20);
      expect(find.text('Database unavailable'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      await finish(tester);
    });

    for (final failure in <String, Handler>{
      'offline': (_) => throw const SocketException('Network is unreachable'),
      'HTTP 500': (_) => jsonResponse({'message': 'Internal server error'}, 500),
    }.entries) {
      testWidgets('every resident, admin and guard tab survives ${failure.key}', (tester) async {
        useScreen(tester, phone360);
        for (final json in [residentJson, adminJson, guardJson]) {
          final server = startServer();
          server.override = failure.value;
          await tester.pumpWidget(app(HomeScreen(membership: member(json), onLogout: () {})));
          await settle(tester);
          final bar = find.byType(NavigationBar);
          if (bar.evaluate().isNotEmpty) {
            final labels = tester.widget<NavigationBar>(bar).destinations.length;
            for (var i = 0; i < labels; i++) {
              await tester.tap(find.descendant(of: bar, matching: find.byType(NavigationDestination)).at(i));
              await settle(tester);
              expect(tester.takeException(), isNull);
            }
          }
          await finish(tester);
        }
      });
    }

    testWidgets('Polls offline shows Try again; pre-approve offline shows a message', (tester) async {
      useScreen(tester, phone360);
      final server = startServer();
      server.override = (_) => throw const SocketException('Network is unreachable');
      await tester.pumpWidget(page('Polls', PollsScreen(membership: member(residentJson))));
      await settle(tester);
      expect(find.text('Internet connection problem. Please try again.'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      await finish(tester);

      await tester.pumpWidget(page('Pre-Approve Guest', GuestPassesScreen(membership: member(residentJson))));
      await settle(tester);
      await tester.enterText(find.widgetWithText(TextField, 'Guest name *'), 'Kiran');
      await tapText(tester, 'Generate QR Pass');
      expect(find.textContaining('Internet connection problem'), findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
      await finish(tester);
    });
  });

  // ───────────────────────── 6. Gujarati / English layout sweep ─────────────────────────

  group('Gujarati & English layout sweep (360x800, largest app text size)', () {
    for (final language in ['en', 'gu']) {
      for (final scale in [1.0, 1.15]) {
        for (final role in {'resident': residentJson, 'admin': adminJson, 'guard': guardJson}.entries) {
          testWidgets('${role.key}: every tab, language and logout dialogs ($language, text x$scale)', (tester) async {
            useScreen(tester, phone360);
            final server = startServer();
            server.on('GET', '/society/billing/invoices', {
              'items': [{'invoiceId': 'i-1', 'status': 'issued', 'billingPeriod': '2026-12-01', 'totalPaise': 1250000, 'paidPaise': 0, 'balancePaise': 1250000, 'dueDate': '2026-12-10', 'invoiceNumber': 'GP-2026-12-A-101'}],
            });
            server.on('GET', '/society/notices', {
              'items': [{'noticeId': 'n-1', 'title': 'પાણી પુરવઠો આવતીકાલે સવારે ૧૦ થી બપોરે ૨ વાગ્યા સુધી બંધ રહેશે', 'body': 'કૃપા કરીને અગાઉથી પાણી ભરી રાખો.', 'priority': 'important', 'publishedAt': '2026-12-10T05:00:00Z'}],
            });
            server.on('GET', '/society/polls', {
              'items': [{'pollId': 'p-1', 'title': 'શું આપણે સોસાયટીમાં CCTV કેમેરા લગાવવા જોઈએ?', 'isOpen': true, 'canVote': true, 'options': [{'optionId': 'y', 'label': 'હા'}, {'optionId': 'n', 'label': 'ના'}]}],
            });
            server.on('GET', '/visitors/today', {
              'items': [{'visitorId': 'v-1', 'visitorName': 'રમેશભાઈ પટેલ (કુરિયર ડિલિવરી)', 'unitNumber': 'B-1204', 'visitorType': 'delivery', 'purpose': 'Parcel', 'approvalStatus': 'pending'}],
            });
            final locale = Locale(language);
            appLocale.value = locale;
            await tester.pumpWidget(app(HomeScreen(membership: member(role.value), onLogout: () {}), locale: locale, textScale: scale));
            await settle(tester);

            final bar = find.byType(NavigationBar);
            if (role.key == 'guard') {
              expect(bar, findsNothing);
              expect(find.byType(GateScreen), findsOneWidget);
            } else {
              final count = tester.widget<NavigationBar>(bar).destinations.length;
              expect(count, 5);
              for (var i = 0; i < count; i++) {
                await tester.tap(find.descendant(of: bar, matching: find.byType(NavigationDestination)).at(i));
                await settle(tester);
                expect(tester.takeException(), isNull, reason: 'tab $i');
              }
            }

            // Language dialog (top bar) and logout confirmation.
            await tester.tap(find.text(language == 'gu' ? 'ગુ' : 'EN'));
            await settle(tester);
            expect(find.text(t(tester, 'Choose language')), findsOneWidget);
            expect(find.text('ગુજરાતી'), findsOneWidget);
            await tester.tapAt(const Offset(5, 5));
            await settle(tester);
            await tester.tap(find.byIcon(Icons.logout));
            await settle(tester);
            expect(find.text(t(tester, 'Log out?')), findsOneWidget);
            await tester.tap(find.widgetWithText(TextButton, t(tester, 'No')));
            await settle(tester);
            await finish(tester);
          });
        }
      }

      testWidgets('guard New entry sheet with the keyboard open ($language)', (tester) async {
        useScreen(tester, phone360);
        final server = startServer();
        server.on('GET', '/society/units/directory', {'items': [{'unitId': 'u-1', 'unitNumber': 'A-101'}]});
        final locale = Locale(language);
        await tester.pumpWidget(app(Scaffold(body: GuardGateScreen(scanner: (_) async => null)), locale: locale, textScale: 1.15));
        await settle(tester);
        await tapText(tester, t(tester, 'New entry'));
        openKeyboard(tester);
        await settle(tester);
        final send = find.text(t(tester, 'Send to flat owner'));
        await tester.ensureVisible(send);
        await settle(tester);
        expect(send.hitTestable(), findsOneWidget);
        expect(tester.getRect(send).bottom, lessThanOrEqualTo(800 - 320));
        // Required fields are checked on the phone, inside the sheet.
        await tester.tap(send);
        await settle(tester);
        expect(find.text(t(tester, 'Enter the name')), findsOneWidget);
        await finish(tester);
      });

      testWidgets('admin Create poll and New notice sheets with the keyboard open ($language)', (tester) async {
        useScreen(tester, phone360);
        final server = startServer();
        final locale = Locale(language);
        await tester.pumpWidget(page('Polls', PollsScreen(membership: member(adminJson)), locale: locale));
        await settle(tester);
        await tapText(tester, t(tester, 'Create poll'));
        openKeyboard(tester);
        await settle(tester);
        await tester.enterText(find.byType(TextField).first, 'શું આપણે સોસાયટીના મુખ્ય દરવાજા પર નવો CCTV કેમેરા લગાવવો જોઈએ?');
        await settle(tester);
        final publish = find.text(t(tester, 'Publish poll'));
        // Scroll the sheet to its end, as a person would with the keyboard still open.
        final scroll = find.ancestor(of: publish, matching: find.byType(Scrollable)).first;
        final pos = tester.state<ScrollableState>(scroll).position;
        pos.jumpTo(pos.maxScrollExtent);
        await tester.pump();
        final rect = tester.getRect(publish);
        expect(rect.top, greaterThanOrEqualTo(tester.getRect(scroll).top));
        expect(rect.bottom, lessThanOrEqualTo(800 - 320), reason: 'Publish button hidden under the keyboard');
        // Reachable means it works: tapping it publishes the Yes/No poll.
        await tester.tap(publish);
        await settle(tester);
        expect(server.count('POST', '/society/polls'), 1);
        await finish(tester);

        await tester.pumpWidget(page('Notices', const NoticesManageScreen(), locale: locale));
        await settle(tester);
        await tapText(tester, 'New notice');
        await settle(tester);
        final publishNotice = find.text('Publish to all members');
        await tester.ensureVisible(publishNotice);
        await settle(tester);
        expect(tester.getRect(publishNotice).bottom, lessThanOrEqualTo(800 - 320));
        await tester.tap(publishNotice);
        await settle(tester);
        // Empty form: the sheet closes and the office is told what is missing.
        expect(find.text('Publish to all members'), findsNothing);
        expect(find.text('Write a title and a message'), findsOneWidget);
        await finish(tester);
      });

      testWidgets('resident visitor approval sheet ($language)', (tester) async {
        useScreen(tester, phone360);
        final server = startServer();
        server.on('GET', '/society/visitors/v-9', {
          'visitorId': 'v-9', 'visitorName': 'સુરેશભાઈ ગોવિંદભાઈ પ્રજાપતિ', 'visitorType': 'service', 'purpose': 'પ્લમ્બર - રસોડાનો નળ',
          'phone': '+919876543210', 'unitNumber': 'A-101', 'approvalStatus': 'pending', 'entryAt': DateTime.now().toIso8601String(),
        });
        final locale = Locale(language);
        await tester.pumpWidget(app(Scaffold(body: Builder(builder: (context) => Center(
          child: FilledButton(onPressed: () => showVisitorApproval(context, 'v-9'), child: const Text('open')),
        ))), locale: locale, textScale: 1.15));
        await tester.tap(find.text('open'));
        await settle(tester);
        expect(find.text('સુરેશભાઈ ગોવિંદભાઈ પ્રજાપતિ'), findsOneWidget);
        expect(find.text(t(tester, 'Approve')).hitTestable(), findsOneWidget);
        expect(find.text(t(tester, 'Deny')).hitTestable(), findsOneWidget);
        await finish(tester);
      });
    }
  });

  // ───────────────────────── 6b. More tab, Polls tab and Subscription in Gujarati ─────────────────────────

  group('Gujarati More, bottom navigation and Subscription', () {
    const moreGu = {
      'વાહનો': 'સોસાયટીના તમામ વાહનોની યાદી',
      'હિસાબ-કિતાબ': 'આવક અને ખર્ચની વિગત',
      'સુવિધા બુકિંગ': 'કોમન પ્લોટ અને ક્લબ હાઉસ બુકિંગ',
    };
    const adminSettingsGu = {
      'સોસાયટી પ્રોફાઇલ': 'સોસાયટીનું નામ અને રહેઠાણનો પ્રકાર બદલો',
      'UPI સેટિંગ્સ': 'સોસાયટી પેમેન્ટની વિગતો',
      'સબસ્ક્રિપ્શન': 'વાર્ષિક પ્લાન સ્ટેટસ અને મુદત',
    };
    const englishLeftovers = [
      'Vehicles', 'Society-wide vehicle directory', 'Accounts', 'Income vs Expense summary', 'Amenity Booking',
      'Common plot & club house booking', 'Settings', 'Society Profile', 'Edit society name and unit type', 'UPI settings',
      'Society payment details', 'Subscription', 'Annual plan status & validity', 'Polls',
    ];

    for (final size in [phone360, phone412]) {
      final label = '${size.width.toInt()}x${size.height.toInt()}';

      testWidgets('admin: bottom bar and More fully Gujarati ($label)', (tester) async {
        useScreen(tester, size);
        startServer();
        appLocale.value = const Locale('gu');
        await tester.pumpWidget(app(HomeScreen(membership: member(adminJson), onLogout: () {}), locale: const Locale('gu'), textScale: 1.15));
        await settle(tester);
        final bar = find.byType(NavigationBar);
        for (final tab in ['ઓફિસ', 'બિલ', 'નોટિસ', 'પોલ્સ', 'વધુ']) {
          expect(find.descendant(of: bar, matching: find.text(tab)), findsOneWidget, reason: tab);
        }
        await tester.tap(find.descendant(of: bar, matching: find.text('વધુ')));
        await settle(tester);
        for (final e in {...moreGu, ...adminSettingsGu}.entries) {
          await tester.scrollUntilVisible(find.text(e.value), 100, scrollable: find.byType(Scrollable).last);
          expect(find.text(e.key), findsOneWidget, reason: e.key);
          expect(find.text(e.value), findsOneWidget, reason: e.value);
        }
        expect(find.text('સેટિંગ્સ'), findsOneWidget);
        for (final english in englishLeftovers) {
          expect(find.text(english), findsNothing, reason: 'English left in Gujarati mode: $english');
        }
        await finish(tester);
      });

      testWidgets('resident: More fully Gujarati ($label)', (tester) async {
        useScreen(tester, size);
        startServer();
        appLocale.value = const Locale('gu');
        await tester.pumpWidget(app(HomeScreen(membership: member(residentJson), onLogout: () {}), locale: const Locale('gu'), textScale: 1.15));
        await settle(tester);
        final bar = find.byType(NavigationBar);
        expect(find.descendant(of: bar, matching: find.text('પોલ્સ')), findsOneWidget);
        await tester.tap(find.descendant(of: bar, matching: find.text('વધુ')));
        await settle(tester);
        for (final e in moreGu.entries) {
          expect(find.text(e.key), findsOneWidget, reason: e.key);
          expect(find.text(e.value), findsOneWidget, reason: e.value);
        }
        for (final english in englishLeftovers) {
          expect(find.text(english), findsNothing, reason: 'English left in Gujarati mode: $english');
        }
        await finish(tester);
      });

      for (final status in ['ACTIVE', 'PENDING']) {
        testWidgets('Subscription screen in Gujarati, $status ($label)', (tester) async {
          useScreen(tester, size);
          final server = startServer();
          server.on('GET', '/society/subscription', {'status': status, 'planName': 'DigiNest Annual Plan', 'annualFee': 3000, 'validUntil': '2027-12-10T00:00:00Z'});
          await tester.pumpWidget(page('Subscription', const SocietySubscriptionScreen(), locale: const Locale('gu')));
          await settle(tester);
          for (final text in [
            'સબસ્ક્રિપ્શન', 'DigiNest વાર્ષિક પ્લાન', '₹૩,૦૦૦ / વર્ષ (લોન્ચ ઓફર)', 'હાલનું સ્ટેટસ',
            if (status == 'ACTIVE') 'સક્રિય (ACTIVE)' else 'એક્ટિવેશન બાકી (PENDING ACTIVATION)',
            'એક્ટિવેશન / રિન્યૂઅલ',
            'મેન્યુઅલ B2B એક્ટિવેશન અથવા રિન્યૂઅલ માટે DigiNest સપોર્ટનો સંપર્ક કરો. એપની અંદર કોઈ પેમેન્ટ ગેટવે કે Play Billing નો ઉપયોગ થતો નથી.',
            'WhatsApp પર સપોર્ટ / રિન્યૂ કરો', 'સ્ટેટસ રિફ્રેશ કરો',
          ]) {
            await tester.scrollUntilVisible(find.text(text), 100, scrollable: find.byType(Scrollable).last);
            expect(find.text(text), findsOneWidget, reason: text);
          }
          expect(find.textContaining('માન્ય તારીખ:'), findsOneWidget);
          for (final english in ['Subscription', 'Current Status', 'Activation / Renewal', 'Refresh status', 'Contact Support / Renew on WhatsApp', 'DigiNest Annual Plan']) {
            expect(find.text(english), findsNothing, reason: english);
          }
          await finish(tester);
        });
      }
    }

    testWidgets('English mode is unchanged (More, Polls tab, Subscription)', (tester) async {
      useScreen(tester, phone360);
      final server = startServer();
      server.on('GET', '/society/subscription', {'status': 'ACTIVE', 'annualFee': 3000, 'validUntil': '2027-12-10T00:00:00Z'});
      await tester.pumpWidget(app(HomeScreen(membership: member(adminJson), onLogout: () {})));
      await settle(tester);
      expect(find.descendant(of: find.byType(NavigationBar), matching: find.text('Polls')), findsOneWidget);
      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('More')));
      await settle(tester);
      for (final text in ['Vehicles', 'Society-wide vehicle directory', 'Accounts', 'Amenity Booking', 'Settings']) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      await finish(tester);

      await tester.pumpWidget(page('Subscription', const SocietySubscriptionScreen()));
      await settle(tester);
      for (final text in ['Subscription', 'DigiNest Annual Plan', '₹3000 / year (Launch Offer)', 'Current Status', 'ACTIVE', 'Activation / Renewal', 'Contact Support / Renew on WhatsApp', 'Refresh status']) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      await finish(tester);
    });
  });

  // ───────────────────────── 7. Malformed server data ─────────────────────────

  group('Malformed server responses give controlled errors, never a TypeError', () {
    test('JSON helpers', () {
      expect(jsonMap({'a': 1}), {'a': 1});
      expect(() => jsonMap(['x']), throwsA(isA<ApiException>()));
      expect(() => jsonMap(null), throwsA(isA<ApiException>()));
      expect(jsonMapOrNull(null), isNull);
      expect(jsonItems({'items': [{'a': 1}, 'junk', 3, null]}), [{'a': 1}]);
      expect(jsonItems({}), isEmpty);
      expect(() => jsonItems({'items': 'oops'}), throwsA(isA<ApiException>()));
      expect(jsonNum(150000), 150000);
      expect(jsonNum('1500'), 1500);
      expect(jsonNum('abc'), 0);
      expect(jsonNum(null, 7), 7);
      expect(jsonText(12), '12');
      expect(jsonText(''), isNull);
      expect(jsonText(null), isNull);
    });

    test('membership with missing or wrong-typed fields does not throw', () {
      final empty = Membership({});
      expect(empty.societyId, '');
      expect(empty.role, '');
      expect(empty.societyName, 'Society');
      expect(empty.unitNumber, isNull);
      expect(empty.isGuard, isFalse);
      final odd = Membership({'societyId': 42, 'role': 'resident', 'unitNumber': 101, 'name': null});
      expect(odd.societyId, '42');
      expect(odd.unitNumber, '101');
    });

    for (final reply in <String, Object?>{'empty object': {}, 'list': ['x'], 'no role': {'societyId': 'soc-1'}}.entries) {
      testWidgets('membership reply: ${reply.key}', (tester) async {
        useScreen(tester, phone360);
        final server = startServer(savedSocietyId: 'soc-1');
        await Api.instance.loadSociety();
        server.on('GET', '/society/me', reply.value);
        await tester.pumpWidget(app(SocietyAuthGate(authStates: Stream<Object?>.value('uid'))));
        await settle(tester, frames: 20);
        expect(find.byType(HomeScreen), findsNothing);
        expect(find.text('Try again'), findsOneWidget);
        final shown = find.text('Your society details could not be read. Please try again.').evaluate().length +
            find.text(unexpectedResponseMessage).evaluate().length;
        expect(shown, 1);
        await finish(tester);
      });
    }

    testWidgets('visitor list: items is not a list, and rows with wrong types', (tester) async {
      useScreen(tester, phone360);
      final server = startServer();
      server.on('GET', '/visitors/today', {'items': 'oops'});
      await tester.pumpWidget(app(Scaffold(body: GuardGateScreen(scanner: (_) async => null))));
      await settle(tester);
      expect(find.text(unexpectedResponseMessage), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);

      server.on('GET', '/visitors/today', {
        'items': ['junk', 7, {'visitorId': 5, 'visitorName': 12, 'approvalStatus': 3, 'hasPhoto': 'yes', 'visitorType': 9}],
      });
      await tapText(tester, 'Try again');
      expect(find.textContaining('12 →'), findsOneWidget);
      await finish(tester);
    });

    testWidgets('visitor approval sheet with missing fields', (tester) async {
      useScreen(tester, phone360);
      final server = startServer();
      server.on('GET', '/society/visitors/v-1', {'visitorName': null, 'approvalStatus': null, 'phone': 98765, 'entryAt': 5});
      await tester.pumpWidget(app(Scaffold(body: Builder(builder: (context) => Center(
        child: FilledButton(onPressed: () => showVisitorApproval(context, 'v-1'), child: const Text('open')),
      )))));
      await tester.tap(find.text('open'));
      await settle(tester);
      expect(find.text('Someone is at the gate'), findsOneWidget);
      await finish(tester);
    });

    testWidgets('invoices with strings where numbers belong', (tester) async {
      useScreen(tester, phone360);
      final server = startServer();
      server.on('GET', '/society/billing/invoices', {
        'items': [
          {'invoiceId': 'i-1', 'status': 5, 'billingPeriod': 7, 'totalPaise': '150000', 'paidPaise': null, 'balancePaise': 'abc', 'claimedPaise': '0', 'dueDate': 20261210},
          {'invoiceId': 'i-2', 'status': 'issued', 'payablePaise': '50000', 'balancePaise': '50000'},
        ],
      });
      await tester.pumpWidget(page('Bills', BillsScreen(membership: member(residentJson))));
      await settle(tester);
      expect(find.textContaining('Maintenance'), findsNWidgets(2));
      expect(find.textContaining('₹1,500'), findsWidgets);
      await finish(tester);

      await tester.pumpWidget(app(Scaffold(body: ResidentHomeScreen(membership: member(residentJson), goTo: (_) {}))));
      await settle(tester);
      expect(find.textContaining('₹500'), findsWidgets);
      await finish(tester);
    });

    testWidgets('vehicles with numbers, nulls and junk rows', (tester) async {
      useScreen(tester, phone360);
      final server = startServer();
      server.on('GET', '/vehicles', {
        'items': ['junk', {'id': 1, 'vehicleNumber': 1234, 'vehicleType': null, 'flatNumber': null, 'ownerName': 5, 'phoneNumber': null}],
      });
      await tester.pumpWidget(page('Vehicles', VehiclesScreen(membership: member(residentJson))));
      await settle(tester);
      expect(find.text('1234'), findsOneWidget);
      await finish(tester);
    });

    testWidgets('polls with options that are not a list, junk options and numeric labels', (tester) async {
      useScreen(tester, phone360);
      final server = startServer();
      server.on('GET', '/society/polls', {
        'items': [
          {'pollId': 'p-1', 'title': 'Broken options', 'isOpen': true, 'canVote': true, 'options': {'a': 1}},
          {'pollId': 'p-2', 'title': 99, 'isOpen': true, 'canVote': true, 'options': ['junk', {'optionId': 1, 'label': 2026}]},
          'junk',
        ],
      });
      await tester.pumpWidget(page('Polls', PollsScreen(membership: member(residentJson))));
      await settle(tester);
      expect(find.text('Broken options'), findsOneWidget);
      expect(find.text('99'), findsOneWidget);
      expect(find.text('2026'), findsOneWidget);
      await finish(tester);
    });
  });

  // ───────────────────────── 8. Brand palette & WCAG contrast ─────────────────────────

  group('Terracotta / Espresso / Champagne Gold / Ivory palette', () {
    double contrast(Color a, Color b) {
      final la = a.computeLuminance(), lb = b.computeLuminance();
      return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
    }

    Color tint(Color c, double alpha) => Color.alphaBlend(c.withValues(alpha: alpha), Colors.white);

    test('exact brand tokens', () {
      expect(brandTerracotta, const Color(0xFF8C4A27));
      expect(brandTerracottaLight, const Color(0xFFA65A32));
      expect(brandEspresso, const Color(0xFF1E1A18));
      expect(brandEspressoSoft, const Color(0xFF2C2522));
      expect(brandGold, const Color(0xFFD4AF6A));
      expect(brandGoldLight, const Color(0xFFE6C88B));
      expect(pageBackground, const Color(0xFFFAF7F2));
      expect(cardBorder, const Color(0xFFE8DFD3));
    });

    test('text and status pills meet WCAG AA (4.5:1)', () {
      final pairs = <String, (Color, Color)>{
        'white on terracotta app bar / buttons': (Colors.white, brandTerracotta),
        'white on warm terracotta gradient end': (Colors.white, brandTerracottaLight),
        'white on espresso hero': (Colors.white, brandEspresso),
        'light gold on espresso': (brandGoldLight, brandEspressoSoft),
        'espresso on gold badge / % pill': (brandEspresso, brandGold),
        'headings on ivory': (textStrong, pageBackground),
        'muted text on ivory': (textMuted, pageBackground),
        'muted text on white card': (textMuted, Colors.white),
        'terracotta links / selected tab on white': (brandTerracotta, Colors.white),
        'ACTIVE pass pill': (brandGoldInk, tint(brandGoldInk, 0.12)),
        'Checked in pill': (statusOkInk, tint(statusOkInk, 0.12)),
        'Expired pill': (textMuted, tint(textMuted, 0.12)),
        'APPROVED / paid chip': (Colors.green.shade800, tint(Colors.green, 0.12)),
        'Denied / overdue chip': (Colors.red.shade800, tint(Colors.red, 0.12)),
        'PENDING / other chip': (Colors.blueGrey.shade800, tint(Colors.blueGrey, 0.12)),
        'waiting text': (statusWaitInk, Colors.white),
        'denied text': (statusBadInk, Colors.white),
        'approved text': (statusOkInk, Colors.white),
        'snack bar': (Colors.white, brandEspresso),
      };
      for (final e in pairs.entries) {
        expect(contrast(e.value.$1, e.value.$2), greaterThanOrEqualTo(4.5), reason: e.key);
      }
      // Icons need 3:1: selected tab icon on the gold indicator.
      expect(contrast(brandTerracotta, tint(brandGold, 0.35)), greaterThanOrEqualTo(3.0));
    });

    test('theme wires the palette into the app bar, buttons and navigation', () {
      final theme = buildAppTheme();
      expect(theme.colorScheme.primary, brandTerracotta);
      expect(theme.scaffoldBackgroundColor, pageBackground);
      expect(theme.appBarTheme.backgroundColor, brandTerracotta);
      expect(theme.filledButtonTheme.style!.backgroundColor!.resolve({}), brandTerracotta);
      expect(theme.navigationBarTheme.indicatorColor, brandGold.withValues(alpha: 0.35));
      expect(theme.navigationBarTheme.iconTheme!.resolve({WidgetState.selected})!.color, brandTerracotta);
      expect(theme.cardTheme.color, Colors.white);
    });

    for (final language in ['en', 'gu']) {
      testWidgets('home heroes use espresso with gold accents, app bar terracotta ($language)', (tester) async {
        useScreen(tester, phone360);
        startServer();
        appLocale.value = Locale(language);
        await tester.pumpWidget(app(HomeScreen(membership: member(residentJson), onLogout: () {}), locale: Locale(language)));
        await settle(tester);
        final gradients = tester.widgetList<Container>(find.byType(Container))
            .map((c) => c.decoration)
            .whereType<BoxDecoration>()
            .map((d) => d.gradient)
            .whereType<LinearGradient>()
            .toList();
        expect(gradients, contains(brandGradient));
        expect(gradients, contains(heroGradient));
        await finish(tester);
      });
    }
  });

  test('friendlyError never shows Dart internals', () {
    expect(friendlyError(ApiException('Already Used', 409)), 'Already Used');
    expect(friendlyError(TypeError()), 'Something went wrong. Please try again.');
    expect(friendlyError(const FormatException('x')), 'Something went wrong. Please try again.');
  });

  group('Unit type / label (Flat, Bungalow, House, Row-House or a custom word)', () {
    testWidgets('Society Profile: picking Bungalow saves it and switches the app to "બંગલો"', (tester) async {
      useScreen(tester, phone360);
      final server = startServer();
      server.on('GET', '/society/me', adminJson);
      server.on('PATCH', '/societies/current', {
        'societyId': 'soc-1', 'societyName': 'Green Park', 'unitType': 'BUNGALOW', 'unitLabelGu': 'બંગલો', 'unitLabelEn': 'Bungalow',
      });
      appLocale.value = const Locale('gu');
      await tester.pumpWidget(page('Society Profile', const SocietyProfileScreen(), locale: const Locale('gu')));
      await settle(tester);
      expect(find.text('રહેઠાણનો પ્રકાર'), findsOneWidget);
      for (final chip in ['ફ્લેટ / Flat', 'બંગલો / Bungalow', 'મકાન / House', 'રો-હાઉસ / Row-House']) {
        expect(find.text(chip), findsOneWidget, reason: chip);
      }

      await tapText(tester, 'બંગલો / Bungalow');
      expect(find.textContaining('બંગલો અને સભ્યો'), findsOneWidget);
      expect(find.textContaining('બંગલો ઉમેરો'), findsOneWidget);
      expect(find.textContaining('બંગલો 35'), findsOneWidget);

      await tapText(tester, 'ફેરફાર સાચવો');
      final body = jsonDecode(server.calls.lastWhere((r) => r.method == 'PATCH').body) as Map;
      expect(body['name'], 'Green Park');
      expect(body['unitType'], 'BUNGALOW');
      expect(body['unitLabelGu'], 'બંગલો');
      expect(body['unitLabelEn'], 'Bungalow');
      expect(societyUnitLabel.value.type, 'BUNGALOW');
      await finish(tester);
    });

    testWidgets('Society Profile: Save button stays above the Android navigation bar', (tester) async {
      useScreen(tester, phone360);
      tester.view.viewPadding = const FakeViewPadding(bottom: 48);
      tester.view.padding = const FakeViewPadding(bottom: 48);
      final server = startServer();
      server.on('GET', '/society/me', adminJson);
      appLocale.value = const Locale('gu');
      await tester.pumpWidget(page('Society Profile', const SocietyProfileScreen(), locale: const Locale('gu')));
      await settle(tester);
      await tester.drag(find.byType(ListView).first, const Offset(0, -2000));
      await settle(tester);
      final save = tester.getRect(find.text('ફેરફાર સાચવો'));
      expect(save.bottom, lessThanOrEqualTo(800 - 48), reason: 'Save button is under the navigation bar');
      await finish(tester);
    });

    testWidgets('Society Profile: the admin can type any word of their own', (tester) async {
      useScreen(tester, phone360);
      final server = startServer();
      server.on('GET', '/society/me', adminJson);
      server.on('PATCH', '/societies/current', {'societyId': 'soc-1', 'societyName': 'Green Park'});
      appLocale.value = const Locale('gu');
      await tester.pumpWidget(page('Society Profile', const SocietyProfileScreen(), locale: const Locale('gu')));
      await settle(tester);

      await tester.enterText(find.widgetWithText(TextField, 'પોતાનો શબ્દ (ગુજરાતી)'), 'વિલા');
      await tester.enterText(find.widgetWithText(TextField, 'પોતાનો શબ્દ (અંગ્રેજી)'), 'Villa');
      await settle(tester);
      expect(find.textContaining('વિલા અને સભ્યો'), findsOneWidget);

      await tapText(tester, 'ફેરફાર સાચવો');
      final body = jsonDecode(server.calls.lastWhere((r) => r.method == 'PATCH').body) as Map;
      expect(body['unitType'], 'CUSTOM');
      expect(body['unitLabelGu'], 'વિલા');
      expect(body['unitLabelEn'], 'Villa');
      expect(societyUnitLabel.value.en, 'Villa');
      await finish(tester);
    });

    testWidgets('Bungalows tab: rename A-101 to 1, turned-off bungalows sit in a closed section', (tester) async {
      useScreen(tester, phone360);
      societyUnitLabel.value = UnitLabel.presetOf('BUNGALOW')!;
      final server = startServer();
      server.on('GET', '/society/units', {'items': [
        {'unitId': '11111111-1111-4111-8111-111111111111', 'unitNumber': 'A-101', 'status': 'active', 'activeMembers': 1},
        {'unitId': '22222222-2222-4222-8222-222222222222', 'unitNumber': 'B-102', 'status': 'inactive', 'activeMembers': 0},
      ]});
      server.on('PATCH', '/society/units/11111111-1111-4111-8111-111111111111', {'unitId': '11111111-1111-4111-8111-111111111111', 'unitNumber': '1', 'status': 'active'});
      await tester.pumpWidget(page('Flats & Members', MembersScreen(membership: member(adminJson))));
      await settle(tester);
      await tapText(tester, 'Bungalows');
      expect(find.text('A-101'), findsOneWidget);
      // B-102 is turned off: hidden inside the closed "Turned off (1)" section.
      expect(find.text('Turned off (1)'), findsOneWidget);
      expect(find.text('B-102'), findsNothing);

      await tester.tap(find.byIcon(Icons.edit_outlined).first);
      await settle(tester);
      expect(find.text('Change bungalow number — A-101'), findsOneWidget);
      await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), '1');
      await tapText(tester, 'OK');
      final patch = server.calls.lastWhere((r) => r.method == 'PATCH');
      expect(jsonDecode(patch.body), {'unitNumber': '1'});
      await finish(tester);
    });

    testWidgets('Bungalow society: header shows "Bungalow A-101" and Add unit has no Floor field', (tester) async {
      useScreen(tester, phone360);
      final server = startServer();
      server.on('GET', '/platform/societies', {'message': 'Forbidden'}, status: 403);
      server.on('GET', '/me/societies', {
        'items': [{'societyId': 'soc-1', 'societyName': 'Green Park', 'role': 'society_admin'}],
      });
      server.on('GET', '/society/me', {...adminJson, 'unitType': 'BUNGALOW', 'unitLabelGu': 'બંગલો', 'unitLabelEn': 'Bungalow'});
      await tester.pumpWidget(app(SocietyAuthGate(authStates: Stream<Object?>.value('admin-uid'))));
      await settle(tester, frames: 20);
      expect(find.text('Bungalow A-101'), findsOneWidget);
      await finish(tester);

      server.on('GET', '/society/units', {'items': [{'unitId': 'u-1', 'unitNumber': '35', 'status': 'active', 'activeMembers': 1, 'floorNumber': 2}]});
      await tester.pumpWidget(page('Flats & Members', MembersScreen(membership: member(adminJson))));
      await settle(tester);
      expect(find.text('Bungalows & Members'), findsOneWidget);
      await tapText(tester, 'Bungalows');
      // Bungalows have no floors: the saved floor is not shown.
      expect(find.textContaining('Floor'), findsNothing);
      await finish(tester);
    });
  });
}
