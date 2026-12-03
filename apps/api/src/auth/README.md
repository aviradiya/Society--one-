# Firebase Authentication foundation

- Firebase Phone Auth runs in the Flutter client; the client sends its Firebase ID token as `Authorization: Bearer <token>`.
- `FirebaseAuthGuard` verifies token signature, expiry and revocation with Firebase Admin SDK and stores the decoded identity on `request.firebaseUser`.
- Configure `FIREBASE_PROJECT_ID` and Application Default Credentials (ADC) in the API runtime. Never commit service-account JSON or private keys.
- This guard is exported by `AuthModule` but is not applied globally. Apply it only to protected controllers; keep health checks public.
- This is only the identity-verification layer. PostgreSQL user provisioning, membership lookup, role checks, tenant scoping/RLS and authorization tests are still pending.
- Do not store OTP codes or passwords in PostgreSQL or put society business records in Firestore.
