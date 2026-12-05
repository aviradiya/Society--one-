import { TenantDatabaseService } from '../database/tenant-database.service';

/**
 * An operator can pre-register someone (e.g. the first Society Admin) by phone before they
 * have ever logged in: their users row carries a 'pending:' placeholder instead of a
 * Firebase UID. The first time that phone number logs in, verified by Firebase OTP,
 * the placeholder is replaced with the real UID. A phone already linked to another UID
 * is never taken over.
 */
export async function claimPendingAccount(tenantDb: TenantDatabaseService, uid: string, phone?: string): Promise<void> {
  if (!phone || !/^\+[1-9]\d{7,14}$/.test(phone)) return;
  await tenantDb.withoutTenant((client) => client.query(
    `UPDATE users SET firebase_uid = $1
     WHERE phone_e164 = $2 AND firebase_uid LIKE 'pending:%'
       AND NOT EXISTS (SELECT 1 FROM users WHERE firebase_uid = $1)`,
    [uid, phone],
  ));
}
