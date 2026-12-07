import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../api.dart';
import '../widgets.dart';
import '../theme.dart';
import '../localization.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final phone = TextEditingController(text: '+91');
  final otp = TextEditingController();
  String? verificationId;
  bool busy = false;

  Future<void> sendOtp() async {
    final number = normalizePhone(phone.text.trim());
    if (!RegExp(r'^\+[1-9]\d{9,14}$').hasMatch(number)) {
      showMessage(context, tr(context, 'Enter your 10-digit mobile number'));
      return;
    }
    phone.text = number;
    setState(() => busy = true);
    try {
      await FirebaseAuth.instance.verifyPhoneNumber(
      phoneNumber: number,
      verificationCompleted: (credential) async {
        // Android can read the SMS automatically.
        try {
          await FirebaseAuth.instance.signInWithCredential(credential);
        } catch (_) {
          if (mounted) setState(() => busy = false);
        }
      },
      verificationFailed: (e) {
        if (!mounted) return;
        setState(() => busy = false);
        showMessage(context, e.message ?? tr(context, 'Could not send OTP'));
      },
      codeSent: (id, _) {
        if (!mounted) return;
        setState(() { verificationId = id; busy = false; });
        showMessage(context, tr(context, 'OTP sent'));
      },
      codeAutoRetrievalTimeout: (_) {},
      );
    } catch (_) {
      // e.g. no internet: never leave the button stuck on "Please wait…".
      if (!mounted) return;
      setState(() => busy = false);
      showMessage(context, tr(context, 'Could not send OTP. Check your internet and try again.'));
    }
  }

  Future<void> verify() async {
    if (verificationId == null) return;
    setState(() => busy = true);
    try {
      final credential = PhoneAuthProvider.credential(verificationId: verificationId!, smsCode: otp.text.trim());
      await FirebaseAuth.instance.signInWithCredential(credential);
    } catch (_) {
      if (mounted) showMessage(context, tr(context, 'Wrong or expired OTP'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ListView(padding: EdgeInsets.zero, children: [
        Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.only(right: 16, top: 8),
            child: PopupMenuButton<String>(
              tooltip: tr(context, 'Language'),
              onSelected: (code) => setAppLocale(Locale(code)),
              itemBuilder: (context) => [
                for (final locale in supportedAppLocales)
                  PopupMenuItem(value: locale.languageCode, child: Text(appLanguageNames[locale.languageCode] ?? locale.languageCode)),
              ],
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.translate, size: 20),
                const SizedBox(width: 6),
                Text(tr(context, 'Language')),
              ]),
            ),
          ),
        ),
        BrandHeader(title: 'Society One', subtitle: tr(context, 'Your society, on your phone')),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(verificationId == null ? tr(context, 'Login with mobile number') : tr(context, 'Enter the OTP'), style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                Text(verificationId == null ? tr(context, 'We will send a 6-digit code by SMS.') : '${tr(context, 'Sent to')} ${phone.text}', style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Colors.black54)),
                const SizedBox(height: 20),
                TextField(
                  controller: phone, keyboardType: TextInputType.phone, enabled: verificationId == null,
                  decoration: InputDecoration(labelText: tr(context, 'Mobile number'), prefixIcon: const Icon(Icons.phone_iphone)),
                ),
                if (verificationId != null) ...[
                  const SizedBox(height: 16),
                  TextField(
                    controller: otp, keyboardType: TextInputType.number, maxLength: 6, autofocus: true,
                    style: const TextStyle(fontSize: 22, letterSpacing: 8, fontWeight: FontWeight.bold),
                    decoration: InputDecoration(labelText: tr(context, 'OTP from SMS'), prefixIcon: const Icon(Icons.sms_outlined), counterText: ''),
                  ),
                ],
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: busy ? null : (verificationId == null ? sendOtp : verify),
                  child: Text(busy ? tr(context, 'Please wait…') : verificationId == null ? tr(context, 'Send OTP') : tr(context, 'Login')),
                ),
                if (verificationId != null)
                  TextButton(onPressed: busy ? null : () => setState(() { verificationId = null; otp.clear(); }), child: Text(tr(context, 'Change number'))),
              ]),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            const Icon(Icons.lock_outline, size: 16, color: Colors.black45),
            const SizedBox(width: 6),
            Flexible(child: Text(tr(context, 'Bills · Visitors · Complaints · Notices'), style: const TextStyle(color: Colors.black45))),
          ]),
        ),
      ]),
    );
  }
}
