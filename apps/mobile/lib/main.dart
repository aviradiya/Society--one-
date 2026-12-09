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
import 'localization.dart';

/// Firebase settings are passed at build time with --dart-define so no keys live in the code.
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
      await Api.instance.loadSociety();
    } catch (e) {
      setupError = 'Firebase could not start: $e';
    }
  }
  runApp(SocietyOneApp(setupError: setupError));
}

class SocietyOneApp extends StatelessWidget {
  const SocietyOneApp({super.key, this.setupError});
  final String? setupError;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Locale>(
      valueListenable: appLocale,
      builder: (context, locale, _) => MaterialApp(
        title: 'DigiNest',
        locale: locale,
        supportedLocales: supportedAppLocales,
        // Real MaterialLocalizations for every supported language. Missing these was why switching
        // to Hindi/Gujarati/Marathi left the NavigationBar with no localizations and the release
        // build painted a grey box over the tabs.
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        debugShowCheckedModeBanner: false,
        theme: buildAppTheme(),
        builder: (context, child) {
          final media = MediaQuery.of(context);
          final scale = media.textScaler.scale(1).clamp(1.0, 1.15);
          return MediaQuery(
            data: media.copyWith(textScaler: TextScaler.linear(scale)),
            child: child ?? const SizedBox.shrink(),
          );
        },
        home: setupError != null
            ? Scaffold(body: Center(child: Padding(padding: const EdgeInsets.all(32), child: Text(setupError!, textAlign: TextAlign.center))))
            : const AuthGate(),
      ),
    );
  }
}

/// Login → join society → home, decided by current state.
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});
  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  Membership? membership;
  bool isPlatformAdmin = false;
  bool platformChecked = false;
  List<Map<String, dynamic>> platformSocieties = [];
  bool checking = false;
  String? error;

  Future<void> _loadMembership() async {
    if (checking) return;
    setState(() { checking = true; error = null; });
    try {
      try {
        final items = await Api.instance.platformSocieties();
        if (mounted) setState(() { isPlatformAdmin = true; platformChecked = true; platformSocieties = items; });
        return;
      } on ApiException catch (e) {
        if (e.status != 403) rethrow;
        if (mounted) setState(() { isPlatformAdmin = false; platformChecked = true; });
      }
      if (Api.instance.societyId == null) return;
      final m = await Api.instance.me();
      // Never wait for push setup: on a slow network it can take very long and the app would sit on a spinner.
      unawaited(Push.register(m.isGuard));
      if (mounted) setState(() => membership = m);
    } on ApiException catch (e) {
      // Membership gone or society ID wrong: forget it and ask to join again.
      if (e.status == 403 || e.status == 400) await Api.instance.saveSociety(null);
      if (mounted) setState(() => error = e.message);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => checking = false);
    }
  }

  Future<void> _openPlatformSociety(String societyId) async {
    await Api.instance.saveSociety(societyId);
    if (mounted) setState(() { membership = null; error = null; });
    try {
      final m = await Api.instance.me();
      if (mounted) setState(() => membership = m);
    } catch (e) {
      if (mounted) {
        await Api.instance.saveSociety(null);
        setState(() => error = e.toString());
      }
    }
  }

  Future<void> _returnToPlatform() async {
    await Api.instance.saveSociety(null);
    if (mounted) setState(() { membership = null; error = null; });
  }

  Future<void> _switchSociety(String societyId) async {
    if (societyId == Api.instance.societyId) return;
    await Api.instance.saveSociety(societyId);
    if (!mounted) return;
    setState(() { membership = null; error = null; });
    await _loadMembership();
  }

  Future<void> _logout() async {
    await Push.unregister();
    await Api.instance.saveSociety(null);
    await FirebaseAuth.instance.signOut();
    setState(() { membership = null; isPlatformAdmin = false; platformChecked = false; platformSocieties = []; });
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) return const Scaffold(body: Center(child: CircularProgressIndicator()));
        if (snapshot.data == null) return const LoginScreen();
        if (isPlatformAdmin && membership == null) return PlatformAdminScreen(
          societies: platformSocieties,
          onRefresh: () async { final items = await Api.instance.platformSocieties(); if (mounted) setState(() => platformSocieties = items); },
          onCreate: (body) async { await Api.instance.createPlatformSociety(body); final items = await Api.instance.platformSocieties(); if (mounted) setState(() => platformSocieties = items); },
          onUpdate: (id, body) async { await Api.instance.updatePlatformSociety(id, body); final items = await Api.instance.platformSocieties(); if (mounted) setState(() => platformSocieties = items); },
          onOpenSociety: _openPlatformSociety,
          onLogout: _logout,
        );
        if (!platformChecked) {
          if (!checking) WidgetsBinding.instance.addPostFrameCallback((_) => _loadMembership());
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        if (Api.instance.societyId == null) {
          return JoinScreen(onJoined: () { membership = null; _loadMembership(); }, onLogout: _logout);
        }
        if (membership != null) return HomeScreen(membership: membership!, onLogout: _logout, onSocietyChanged: _switchSociety, onReturnToPlatform: isPlatformAdmin ? _returnToPlatform : null);
        if (!checking && error == null) WidgetsBinding.instance.addPostFrameCallback((_) => _loadMembership());
        return Scaffold(
          body: Center(
            child: error == null
                ? const CircularProgressIndicator()
                : Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(error!, textAlign: TextAlign.center),
                      const SizedBox(height: 16),
                      FilledButton(onPressed: _loadMembership, child: const Text('Try again')),
                      TextButton(onPressed: _logout, child: const Text('Logout')),
                    ]),
                  ),
          ),
        );
      },
    );
  }
}
