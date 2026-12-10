import { BadRequestException, ForbiddenException, Injectable } from '@nestjs/common';
import { TenantDatabaseService } from '../database/tenant-database.service';
import { oneOf } from '../common/tenant-request';

export const DEVICE_PLATFORMS = ['android', 'ios', 'web'] as const;

/**
 * Registers the phone's FCM token for the signed-in Firebase user.
 * A token identifies one app install; if it was registered by another account on the same
 * phone, it moves to the current account so the previous account stops receiving pushes there.
 */
@Injectable()
export class DevicesService {
  constructor(private readonly tenantDb: TenantDatabaseService) {}

  async register(firebaseUid: string, body: Record<string, unknown>) {
    const platform = oneOf(body.platform, DEVICE_PLATFORMS, 'platform');
    const token = typeof body.fcmToken === 'string' ? body.fcmToken.trim() : '';
    if (token.length < 20 || token.length > 4096) throw new BadRequestException('fcmToken is invalid');
    return this.tenantDb.withoutTenant(async (client) => {
      const user = await client.query(`SELECT id FROM users WHERE firebase_uid = $1 AND status = 'active'`, [firebaseUid]);
      if (!user.rowCount) throw new ForbiddenException('Join a society with your invitation first');
      const userId = user.rows[0].id as string;
      await client.query(
        `INSERT INTO user_devices (user_id, platform, fcm_token) VALUES ($1,$2,$3)
         ON CONFLICT (fcm_token) DO UPDATE SET user_id = EXCLUDED.user_id, platform = EXCLUDED.platform, last_seen_at = now()`,
        [userId, platform, token],
      );
      return { registered: true };
    });
  }

  /** Called on logout. Only removes the token if it belongs to the caller. */
  async unregister(firebaseUid: string, body: Record<string, unknown>) {
    const token = typeof body.fcmToken === 'string' ? body.fcmToken.trim() : '';
    if (!token) throw new BadRequestException('fcmToken is required');
    return this.tenantDb.withoutTenant(async (client) => {
      await client.query(
        `DELETE FROM user_devices d USING users u
         WHERE d.user_id = u.id AND u.firebase_uid = $1 AND d.fcm_token = $2`,
        [firebaseUid, token],
      );
      return { unregistered: true };
    });
  }
}
