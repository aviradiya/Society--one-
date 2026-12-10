import { Injectable, Logger } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { firebaseApp } from '../common/firebase-app';
import { getMessaging } from 'firebase-admin/messaging';
import { TenantDatabaseService } from '../database/tenant-database.service';

export interface PushMessage {
  title: string;
  body: string;
  /** Small key/value hints so the app can open the right screen, e.g. { type: 'visitor', id: '...' }. */
  data?: Record<string, string>;
}

export type Audience =
  | { kind: 'unit'; unitId: string }
  | { kind: 'units'; unitIds: string[] }
  | { kind: 'users'; userIds: string[] }
  | { kind: 'society' }
  | { kind: 'roles'; roles: string[] };

export interface PushSender {
  send(tokens: string[], message: PushMessage): Promise<{ invalidTokens: string[] }>;
}

/** Android channel the app creates with a loud sound, for "someone is at the gate" and the gate's replies. */
export const VISITOR_CHANNEL = 'visitor_alerts';

/** Android settings for one message: visitor messages ring on the visitor channel, others use the default sound. */
export function androidConfig(message: PushMessage) {
  const visitor = message.data?.type === 'visitor';
  return {
    priority: 'high' as const,
    notification: {
      sound: 'default',
      defaultSound: true,
      ...(visitor ? { channelId: VISITOR_CHANNEL, priority: 'max' as const, defaultVibrateTimings: true } : {}),
    },
  };
}

const INVALID_TOKEN_CODES = new Set([
  'messaging/registration-token-not-registered',
  'messaging/invalid-registration-token',
  'messaging/invalid-argument',
]);

/** Sends through Firebase Cloud Messaging, at most 500 tokens per call (FCM limit). */
export class FcmSender implements PushSender {
  private readonly logger = new Logger(FcmSender.name);
  constructor(private readonly projectId?: string) {}

  async send(tokens: string[], message: PushMessage) {
    const app = firebaseApp(this.projectId);
    const messaging = getMessaging(app);
    const invalidTokens: string[] = [];
    for (let i = 0; i < tokens.length; i += 500) {
      const batch = tokens.slice(i, i + 500);
      const result = await messaging.sendEachForMulticast({
        tokens: batch,
        notification: { title: message.title, body: message.body },
        data: message.data,
        android: androidConfig(message),
      });
      result.responses.forEach((response, index) => {
        if (!response.success) {
          const code = response.error?.code ?? 'messaging/unknown-error';
          this.logger.warn(`[FCM] Send failed for one device: ${code}`);
          if (INVALID_TOKEN_CODES.has(code)) invalidTokens.push(batch[index]);
        }
      });
      this.logger.log(`[FCM] Batch result: ${result.successCount} delivered, ${result.failureCount} failed.`);
    }
    return { invalidTokens };
  }
}

/**
 * Push notifications are best-effort: a failure here must never undo or fail the action
 * that triggered it, so every public method swallows and logs errors.
 * Call only AFTER the database transaction has committed.
 */
@Injectable()
export class NotificationsService {
  private readonly logger = new Logger(NotificationsService.name);
  private sender: PushSender | null;

  constructor(private readonly tenantDb: TenantDatabaseService, config: ConfigService) {
    // 'true' = on; 'auto' = on once a service account (FIREBASE_SERVICE_ACCOUNT) is configured.
    const setting = (config.get<string>('PUSH_NOTIFICATIONS_ENABLED') ?? 'auto').toLowerCase();
    const hasCredentials = Boolean(config.get<string>('FIREBASE_SERVICE_ACCOUNT')?.trim() || process.env.FIREBASE_SERVICE_ACCOUNT?.trim());
    const projectId = config.get<string>('FIREBASE_PROJECT_ID');
    const requested = setting === 'true' || (setting === 'auto' && hasCredentials);
    if (!requested) {
      this.logger.warn(`[FCM] Push sender disabled (PUSH_NOTIFICATIONS_ENABLED=${setting}).`);
      this.sender = null;
    } else if (!hasCredentials) {
      this.logger.error('[FCM] Push sender not initialized: FIREBASE_SERVICE_ACCOUNT is missing. Add the Firebase Admin service-account JSON as a Render secret.');
      this.sender = null;
    } else if (!projectId) {
      this.logger.error('[FCM] FIREBASE_PROJECT_ID is missing; push sender not initialized.');
      this.sender = null;
    } else {
      this.sender = new FcmSender(projectId);
      this.logger.log(`[FCM] Push sender enabled for Firebase project ${projectId}.`);
    }
  }

  /** For tests. */
  useSender(sender: PushSender | null) {
    this.sender = sender;
  }

  async notify(societyId: string, audience: Audience, message: PushMessage, excludeUserId?: string): Promise<number> {
    if (!this.sender) {
      this.logger.warn(`[FCM] Notification skipped: sender is not configured (type=${message.data?.type ?? 'unknown'}).`);
      return 0;
    }
    try {
      const tokens = await this.tokensFor(societyId, audience, excludeUserId);
      if (!tokens.length) {
        this.logger.warn(`[FCM] Notification skipped: no registered device tokens (audience=${audience.kind}, type=${message.data?.type ?? 'unknown'}).`);
        return 0;
      }
      this.logger.log(`[FCM] Sending ${message.data?.type ?? 'general'} notification to ${tokens.length} device(s).`);
      const { invalidTokens } = await this.sender.send(tokens, message);
      if (invalidTokens.length) {
        await this.removeTokens(invalidTokens);
        this.logger.warn(`[FCM] Removed ${invalidTokens.length} expired/invalid device token(s).`);
      }
      return tokens.length - invalidTokens.length;
    } catch (error) {
      this.logger.warn(`Push notification failed: ${error instanceof Error ? error.message : String(error)}`);
      return 0;
    }
  }

  private async tokensFor(societyId: string, audience: Audience, excludeUserId?: string): Promise<string[]> {
    return this.tenantDb.withSociety(societyId, async (client) => {
      const result = await client.query(
        `SELECT DISTINCT d.fcm_token AS token
         FROM memberships m
         JOIN roles r ON r.id = m.role_id
         JOIN users u ON u.id = m.user_id AND u.status = 'active'
         JOIN user_devices d ON d.user_id = m.user_id
         WHERE m.society_id = $1 AND m.status = 'active'
           AND ($2::uuid IS NULL OR m.unit_id = $2::uuid)
           AND ($3::uuid[] IS NULL OR m.user_id = ANY($3::uuid[]))
           AND ($4::text[] IS NULL OR r.code = ANY($4::text[]))
           AND ($5::uuid IS NULL OR m.user_id <> $5::uuid)
           AND ($6::uuid[] IS NULL OR m.unit_id = ANY($6::uuid[]))
         LIMIT 20000`,
        [
          societyId,
          audience.kind === 'unit' ? audience.unitId : null,
          audience.kind === 'users' ? audience.userIds : null,
          audience.kind === 'roles' ? audience.roles : null,
          excludeUserId ?? null,
          audience.kind === 'units' ? audience.unitIds : null,
        ],
      );
      return result.rows.map((r) => r.token as string);
    });
  }

  private async removeTokens(tokens: string[]) {
    await this.tenantDb.withoutTenant((client) => client.query('DELETE FROM user_devices WHERE fcm_token = ANY($1::text[])', [tokens]));
  }
}
