import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../widgets.dart';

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
    final number = phone.text.trim();
    if (!RegExp(r'^\+[1-9]\d{9,14}$').hasMatch(number)) {
      showMessage(context, 'મોબાઇલ નંબર +91 સાથે લખો');
      return;
    }
    setState(() => busy = true);
    await FirebaseAuth.instance.verifyPhoneNumber(
      phoneNumber: number,
      verificationCompleted: (credential) async {
        // Android can read the SMS automatically.
        await FirebaseAuth.instance.signInWithCredential(credential);
      },
      verificationFailed: (e) {
        if (!mounted) return;
        setState(() => busy = false);
        showMessage(context, e.message ?? 'OTP મોકલી ન શકાયો');
      },
      codeSent: (id, _) {
        if (!mounted) return;
        setState(() { verificationId = id; busy = false; });
        showMessage(context, 'OTP મોકલ્યો છે');
      },
      codeAutoRetrievalTimeout: (_) {},
    );
  }

  Future<void> verify() async {
    if (verificationId == null) return;
    setState(() => busy = true);
    try {
      final credential = PhoneAuthProvider.credential(verificationId: verificationId!, smsCode: otp.text.trim());
      await FirebaseAuth.instance.signInWithCredential(credential);
    } catch (_) {
      if (mounted) showMessage(context, 'OTP ખોટો છે અથવા સમય પૂરો થયો');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.all(24), children: [
          const SizedBox(height: 48),
          Text('Society One', style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          const Text('તમારી સોસાયટી, તમારા ફોનમાં'),
          const SizedBox(height: 40),
          TextField(
            controller: phone, keyboardType: TextInputType.phone, enabled: verificationId == null,
            decoration: const InputDecoration(labelText: 'મોબાઇલ નંબર', border: OutlineInputBorder()),
          ),
          if (verificationId != null) ...[
            const SizedBox(height: 16),
            TextField(
              controller: otp, keyboardType: TextInputType.number, maxLength: 6,
              decoration: const InputDecoration(labelText: 'SMS માં આવેલો OTP', border: OutlineInputBorder()),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: busy ? null : (verificationId == null ? sendOtp : verify),
            child: Padding(padding: const EdgeInsets.all(12), child: Text(busy ? 'રાહ જુઓ…' : verificationId == null ? 'OTP મોકલો' : 'Login')),
          ),
          if (verificationId != null)
            TextButton(onPressed: busy ? null : () => setState(() { verificationId = null; otp.clear(); }), child: const Text('નંબર બદલો')),
        ]),
      ),
    );
  }
}
