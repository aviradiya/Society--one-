import { App, cert, getApp, getApps, initializeApp } from 'firebase-admin/app';

/**
 * One shared firebase-admin app.
 * - FIREBASE_SERVICE_ACCOUNT (the service-account JSON, pasted as a host secret) enables
 *   Admin API calls: push notifications, photo storage, revoked-session checks.
 * - Without it, only ID-token verification works (it needs just the project ID).
 */
export function firebaseApp(projectId?: string): App {
  if (getApps().length) return getApp();
  const raw = process.env.FIREBASE_SERVICE_ACCOUNT?.trim();
  if (raw) {
    let account: Record<string, string>;
    try {
      account = JSON.parse(raw);
    } catch {
      throw new Error('FIREBASE_SERVICE_ACCOUNT is not valid JSON');
    }
    // Hosts sometimes store the key with literal "\n" sequences.
    if (account.private_key) account.private_key = account.private_key.replace(/\\n/g, '\n');
    return initializeApp({ credential: cert(account), projectId: projectId || account.project_id });
  }
  return initializeApp(projectId ? { projectId } : undefined);
}
