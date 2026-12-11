import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'api.dart';
import 'push.dart';
import 'screens/home.dart';
import 'screens/join.dart';
import 'screens/login.dart';
import 'screens/platform_admin.dart';
import 'theme.dart';
import 'widgets.dart';
import 'localization.dart';

const _firebaseOptions = FirebaseOptions(
  apiKey: String.fromEnvironment('FIREBASE_API_KEY'),
  appId: String.fromEnvironment('FIREBASE_APP_ID'),
  messagingSenderId: String.fromEnvironment('FIREBASE_SENDER_ID'),
  projectId: String.fromEnvironment('FIREBASE_PROJECT_ID'),
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await loadAppLocale();
  String? setupError;
  if (_firebaseOptions.apiKey.isEmpty || _firebaseOptions.appId.isEmpty || apiBaseUrl.isEmpty) {
    setupError = 'This app is not set up yet.\nFirebase and API details must be added when building it.';
  } else {
    try {
      await Firebase.initializeApp(options: _firebaseOptions);
      await Push.initialize();
      await Api.instance.loadSociety();
    } catch (e) { setupError = 'Firebase could not start: $e'; }
  }
  runApp(DigiNestApp(setupError: setupError));
}

class DigiNestApp extends StatelessWidget {
  const DigiNestApp({super.key, this.setupError});
  final String? setupError;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Locale>(
    valueListenable: appLocale,
    builder: (context, locale, _) => MaterialApp(
      title: 'DigiNest', locale: locale, supportedLocales: supportedAppLocales,
      localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
      debugShowCheckedModeBanner: false, theme: buildAppTheme(),
      builder: (context, child) {
        final media = MediaQuery.of(context);
        final scale = media.textScaler.scale(1).clamp(1.0, 1.15);
        return MediaQuery(data: media.copyWith(textScaler: TextScaler.linear(scale)), child: child ?? const SizedBox.shrink());
      },
      home: setupError == null ? const SocietyAuthGate() : Scaffold(body: Center(child: Padding(padding: const EdgeInsets.all(32), child: Text(setupError!, textAlign: TextAlign.center)))),
    ),
  );
}

class SocietyAuthGate extends StatefulWidget {
  const SocietyAuthGate({super.key, this.authStates});

  /// Signed-in user stream (null = logged out). Tests pass their own; the app uses Firebase.
  @visibleForTesting
  final Stream<Object?>? authStates;
  @override
  State<SocietyAuthGate> createState() => _SocietyAuthGateState();
}
class _SocietyAuthGateState extends State<SocietyAuthGate> {
  Membership? membership;
  bool checking = false;
  String? error;
  bool platformChecked = false;
  bool platformChecking = false;
  bool platformAccess = false;
  List<Map<String, dynamic>> platformSocieties = [];
  List<Map<String, dynamic>> platformRequests = [];
  bool _signedIn = false;
  late final Stream<Object?> _authStates = widget.authStates ?? FirebaseAuth.instance.authStateChanges();

  Future<void> _loadMembership() async {
    if (checking) return;
    setState(() { checking = true; error = null; });
    try {
      if (Api.instance.societyId == null) return;
      final result = await Api.instance.me();
      if (!['society_admin', 'resident', 'guard', 'SECURITY_GUARD'].contains(result.role)) {
        await Api.instance.saveSociety(null);
        if (mounted) setState(() => error = 'Unauthorized. DigiNest is only for Society Admin, Resident and Security Guard accounts.');
        return;
      }
      unawaited(Push.register(false));
      if (mounted) setState(() => membership = result);
    } on ApiException catch (e) {
      if (e.status == 400 || e.status == 403) await Api.instance.saveSociety(null);
      if (mounted) setState(() => error = e.message);
    } catch (e) {
      if (mounted) setState(() => error = friendlyError(e));
    } finally { if (mounted) setState(() => checking = false); }
  }

  Future<void> _checkPlatformAdmin() async {
    if (platformChecked || platformChecking || !_signedIn || Api.instance.societyId != null) return;
    setState(() => platformChecking = true);
    try {
      final result = await Api.instance.get('/platform/societies') as Map;
      platformAccess = true;
      platformSocieties = (result['items'] as List? ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      final requests = await Api.instance.get('/platform/subscription-requests') as Map;
      platformRequests = (requests['items'] as List? ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (_) {
      platformAccess = false;
      platformSocieties = [];
      platformRequests = [];
    }
    if (mounted) setState(() { platformChecking = false; platformChecked = true; });
  }

  Future<void> _refreshPlatformSocieties() async {
    final result = await Api.instance.get('/platform/societies') as Map;
    final requests = await Api.instance.get('/platform/subscription-requests') as Map;
    if (mounted) {
      setState(() {
      platformSocieties = (result['items'] as List? ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      platformRequests = (requests['items'] as List? ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      });
    }
  }

  Future<void> _logout() async {
    await Push.unregister();
    await Api.instance.saveSociety(null);
    await FirebaseAuth.instance.signOut();
    if (mounted) setState(() { membership = null; error = null; platformChecked = false; platformAccess = false; platformSocieties = []; platformRequests = []; });
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<Object?>(
    stream: _authStates,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) return const Scaffold(body: Center(child: CircularProgressIndicator()));
      _signedIn = snapshot.data != null;
      if (!_signedIn) return const LoginScreen();
      if (membership != null) return HomeScreen(membership: membership!, onLogout: _logout);
      if (Api.instance.societyId == null && !platformChecked && !platformChecking) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _checkPlatformAdmin());
      }
      if (Api.instance.societyId == null && platformChecking) return const Scaffold(body: Center(child: CircularProgressIndicator()));
      if (Api.instance.societyId == null && platformChecked && platformAccess) {
        return PlatformAdminScreen(
          societies: platformSocieties,
          subscriptionRequests: platformRequests,
          onRefresh: _refreshPlatformSocieties,
          onCreate: (body) async {
            await Api.instance.post('/platform/societies', body);
            await _refreshPlatformSocieties();
          },
          onUpdate: (id, body) async {
            await Api.instance.patch('/platform/societies/$id', body);
            await _refreshPlatformSocieties();
          },
          onResolveRequest: (id, status) async {
            await Api.instance.patch('/platform/subscription-requests/$id', {'status': status});
            await _refreshPlatformSocieties();
          },
          onOpenSociety: (id) async {
            await Api.instance.saveSociety(id);
            await _loadMembership();
          },
          onLogout: _logout,
        );
      }
      if (Api.instance.societyId == null && platformChecked && !checking && error == null) return JoinScreen(onJoined: () { setState(() { membership = null; error = null; platformChecked = false; }); _loadMembership(); }, onLogout: _logout);
      if (!checking && error == null) WidgetsBinding.instance.addPostFrameCallback((_) => _loadMembership());
      return Scaffold(body: Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (error == null) const CircularProgressIndicator() else Text(error!, textAlign: TextAlign.center),
        if (error != null) ...[const SizedBox(height: 16), FilledButton(onPressed: _loadMembership, child: Text(tr(context, 'Try again'))), TextButton(onPressed: _logout, child: Text(tr(context, 'Logout')))],
      ]))));
    },
  );
}
