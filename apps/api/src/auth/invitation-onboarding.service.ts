import { Injectable, UnauthorizedException, GoneException } from '@nestjs/common';
import { createHash, randomBytes } from 'node:crypto';
import { DecodedIdToken } from 'firebase-admin/auth';
import { TenantDatabaseService } from '../database/tenant-database.service';

@Injectable()
export class InvitationOnboardingService {
  constructor(private readonly tenantDb: TenantDatabaseService) {}

  static createSecret(): string {
    return randomBytes(32).toString('base64url');
  }

  static hashSecret(secret: string): string {
    return createHash('sha256').update(secret, 'utf8').digest('hex');
  }

  async redeem(secret: string, firebaseUser: DecodedIdToken): Promise<{
    societyId: string;
    userId: string;
    role: string;
    unitId: string | null;
  }> {
    const uid = firebaseUser.uid;
    const phone = firebaseUser.phone_number;
    if (!uid || !phone || !/^\+[1-9][0-9]{7,14}$/.test(phone)) {
      throw new UnauthorizedException('A verified Firebase phone number is required');
    }
    if (!secret || secret.length < 32 || secret.length > 256) {
      throw new UnauthorizedException('Invitation is invalid');
    }

    return this.redeemByHash(InvitationOnboardingService.hashSecret(secret), firebaseUser);
  }

  /**
   * Security Guard first login: the phone number is already verified by Firebase OTP, so a
   * single pending guard invitation issued to exactly that number is accepted without the
   * guard pasting the code. Anything else (none, several, other roles) returns joined: false
   * and the app shows the manual invitation-code screen.
   */
  async autoJoinGuard(firebaseUser: DecodedIdToken): Promise<
    { joined: false } | { joined: true; societyId: string; userId: string; role: string; unitId: string | null }
  > {
    const uid = firebaseUser.uid;
    const phone = firebaseUser.phone_number;
    if (!uid || !phone || !/^\+[1-9][0-9]{7,14}$/.test(phone)) {
      throw new UnauthorizedException('A verified Firebase phone number is required');
    }
    const pending = await this.tenantDb.withoutTenant((client) => client.query(
      `SELECT i.token_hash AS "tokenHash"
       FROM society_invitations i
       JOIN roles r ON r.id = i.role_id
       WHERE i.phone_e164 = $1 AND r.code = 'guard'
         AND i.redeemed_at IS NULL AND i.revoked_at IS NULL AND i.expires_at > now()
       ORDER BY i.created_at DESC
       LIMIT 2`,
      [phone],
    ));
    if (pending.rowCount !== 1) return { joined: false };
    const joined = await this.redeemByHash(String(pending.rows[0].tokenHash), firebaseUser);
    return { joined: true, ...joined };
  }

  private async redeemByHash(tokenHash: string, firebaseUser: DecodedIdToken): Promise<{
    societyId: string;
    userId: string;
    role: string;
    unitId: string | null;
  }> {
    const uid = firebaseUser.uid;
    const phone = firebaseUser.phone_number;
    return this.tenantDb.withInvitationToken(tokenHash, async (client, societyId) => {
      const found = await client.query(
        `SELECT id, phone_e164, role_id, unit_id, display_name, expires_at, redeemed_at, revoked_at
         FROM society_invitations
         WHERE token_hash = $1 AND society_id = $2
         FOR UPDATE`,
        [tokenHash, societyId],
      );
      const invitation = found.rows[0];
      if (!invitation) throw new UnauthorizedException('Invitation is invalid');
      if (invitation.redeemed_at || invitation.revoked_at || new Date(invitation.expires_at).getTime() <= Date.now()) {
        throw new GoneException('Invitation has expired or is no longer available');
      }
      if (invitation.phone_e164 !== phone) {
        throw new UnauthorizedException('This invitation was issued for a different phone number');
      }

      const userResult = await client.query(
        `INSERT INTO users(firebase_uid, phone_e164, display_name, email)
         VALUES ($1, $2, $3, $4)
         ON CONFLICT (firebase_uid) DO UPDATE
           SET phone_e164 = EXCLUDED.phone_e164,
               display_name = COALESCE(EXCLUDED.display_name, users.display_name),
               email = COALESCE(EXCLUDED.email, users.email)
           WHERE users.phone_e164 = EXCLUDED.phone_e164
         RETURNING id`,
        [uid, phone, invitation.display_name ?? firebaseUser.name ?? null, firebaseUser.email ?? null],
      );
      const userId = userResult.rows[0]?.id as string | undefined;
      if (!userId) throw new UnauthorizedException('Firebase account does not match the registered member');

      const roleResult = await client.query('SELECT code FROM roles WHERE id = $1', [invitation.role_id]);
      const role = roleResult.rows[0]?.code as string | undefined;
      if (!role) throw new UnauthorizedException('Invitation role is invalid');

      await client.query(
        `INSERT INTO memberships(society_id, user_id, unit_id, role_id, member_type, status, joined_at)
         VALUES ($1, $2, $3, $4, 'other', 'active', now())
         ON CONFLICT (society_id, user_id, role_id) DO UPDATE
           SET unit_id = EXCLUDED.unit_id, status = 'active', joined_at = COALESCE(memberships.joined_at, now())`,
        [societyId, userId, invitation.unit_id, invitation.role_id],
      );
      await client.query(
        'UPDATE society_invitations SET redeemed_at = now() WHERE id = $1',
        [invitation.id],
      );
      return { societyId, userId, role, unitId: invitation.unit_id ?? null };
    });
  }
}
