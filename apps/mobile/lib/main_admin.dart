import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'api.dart';
import 'screens/login.dart';
import 'screens/platform_admin.dart';
import 'theme.dart';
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
    setupError = 'DigiNest Admin is not configured. Firebase and API build settings are required.';
  } else {
    try { await Firebase.initializeApp(options: _firebaseOptions); }
    catch (e) { setupError = 'Firebase could not start: $e'; }
  }
  runApp(DigiNestAdminApp(setupError: setupError));
}

class DigiNestAdminApp extends StatelessWidget {
  const DigiNestAdminApp({super.key, this.setupError});
  final String? setupError;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Locale>(
    valueListenable: appLocale,
    builder: (context, locale, _) => MaterialApp(
      title: 'DigiNest Admin', locale: locale, supportedLocales: supportedAppLocales,
      localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
      debugShowCheckedModeBanner: false, theme: buildAppTheme(),
      home: setupError == null
        ? const PlatformAuthGate()
        : Scaffold(body: Center(child: Padding(padding: const EdgeInsets.all(32), child: Text(setupError!, textAlign: TextAlign.center)))),
    ),
  );
}

class PlatformAuthGate extends StatefulWidget {
  const PlatformAuthGate({super.key});
  @override
  State<PlatformAuthGate> createState() => _PlatformAuthGateState();
}
class _PlatformAuthGateState extends State<PlatformAuthGate> {
  String? checkedUid;
  bool checking = false;
  bool authorized = false;
  bool unauthorized = false;
  String? error;
  List<Map<String, dynamic>> societies = [];
  List<Map<String, dynamic>> subscriptionRequests = [];

  Future<void> _checkPlatformRole(User user) async {
    if (checking || checkedUid == user.uid) return;
    setState(() { checking = true; checkedUid = user.uid; error = null; unauthorized = false; authorized = false; });
    try {
      final data = await Api.instance.platformSocieties();
      final requests = await Api.instance.get('/platform/subscription-requests') as Map;
      if (mounted) setState(() { societies = data; subscriptionRequests = (requests['items'] as List? ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList(); authorized = true; unauthorized = false; });
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          authorized = false;
          unauthorized = e.status == 401 || e.status == 403;
          error = unauthorized ? 'Unauthorized. This app is only for DigiNest Platform Super Admins.' : e.message;
          if (!unauthorized) checkedUid = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() { error = e.toString(); checkedUid = null; });
    } finally { if (mounted) setState(() => checking = false); }
  }

  Future<void> _refresh() async {
    final data = await Api.instance.platformSocieties();
    final requests = await Api.instance.get('/platform/subscription-requests') as Map;
    if (mounted) {
      setState(() {
        societies = data;
        subscriptionRequests = (requests['items'] as List? ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      });
    }
  }

  Future<void> _logout() async {
    await FirebaseAuth.instance.signOut();
    if (mounted) setState(() { checkedUid = null; checking = false; authorized = false; unauthorized = false; error = null; societies = []; subscriptionRequests = []; });
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<User?>(
    stream: FirebaseAuth.instance.authStateChanges(),
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) return const Scaffold(body: Center(child: CircularProgressIndicator()));
      final user = snapshot.data;
      if (user == null) return const LoginScreen();
      if (checkedUid != user.uid && !checking) WidgetsBinding.instance.addPostFrameCallback((_) => _checkPlatformRole(user));
      if (checking) return const Scaffold(body: Center(child: CircularProgressIndicator()));
      if (unauthorized) return _AccessMessage(title: 'Unauthorized', message: error ?? 'This account is not a DigiNest Platform Super Admin.', onLogout: _logout);
      if (authorized) {
        return PlatformAdminScreen(
        societies: societies,
        subscriptionRequests: subscriptionRequests,
        onRefresh: _refresh,
        onCreate: (body) async { await Api.instance.createPlatformSociety(body); await _refresh(); },
        onUpdate: (id, body) async { await Api.instance.updatePlatformSociety(id, body); await _refresh(); },
        onResolveRequest: (id, status) async { await Api.instance.patch('/platform/subscription-requests/$id', {'status': status}); await _refresh(); },
        onOpenSociety: (_) async {},
        onLogout: _logout,
        );
      }
      return _AccessMessage(title: 'Connection error', message: error ?? 'Could not verify platform access.', onRetry: () => setState(() { checkedUid = null; error = null; }), onLogout: _logout);
    },
  );
}

class _AccessMessage extends StatelessWidget {
  const _AccessMessage({required this.title, required this.message, required this.onLogout, this.onRetry});
  final String title;
  final String message;
  final VoidCallback onLogout;
  final VoidCallback? onRetry;
  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(child: Padding(padding: const EdgeInsets.all(28), child: Column(mainAxisSize: MainAxisSize.min, children: [
      const Icon(Icons.admin_panel_settings_outlined, size: 56),
      const SizedBox(height: 16),
      Text(title, style: Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height: 8),
      Text(message, textAlign: TextAlign.center),
      if (onRetry != null) ...[const SizedBox(height: 20), FilledButton(onPressed: onRetry, child: const Text('Try again'))],
      const SizedBox(height: 8),
      TextButton(onPressed: onLogout, child: const Text('Logout')),
    ]))),
  );
}

