import { Inject, Injectable, Logger, OnModuleDestroy, OnModuleInit, ServiceUnavailableException } from '@nestjs/common';
import { Pool, PoolClient } from 'pg';
import { PG_POOL } from './database.constants';

/**
 * Platform metadata and society subscriptions live in the primary DATABASE_URL database.
 * Keep this compatibility service for existing platform controllers, but never require a
 * second PLATFORM_DATABASE_URL connection.
 */
@Injectable()
export class PlatformDatabaseService implements OnModuleInit, OnModuleDestroy {
  private readonly logger = new Logger(PlatformDatabaseService.name);
  private ensureColumnsPromise: Promise<void> | null = null;

  constructor(@Inject(PG_POOL) private readonly pool: Pool | null) {}

  async onModuleInit(): Promise<void> {
    try {
      await this.ensureSubscriptionColumns();
    } catch (error) {
      this.logger.error(`Subscription schema auto-ensure failed: ${error instanceof Error ? error.stack ?? error.message : String(error)}`);
      // Some hosted runtime roles cannot ALTER tables. The privileged Neon migration
      // remains the durable schema path; subscription reads still have a safe fallback.
    }
    try {
      await this.ensureVisitorEntrySchema();
    } catch (error) {
      this.logger.error(`Visitor entry schema auto-ensure failed: ${error instanceof Error ? error.stack ?? error.message : String(error)}`);
      // The owner-run database migration creates the same schema when the runtime role
      // does not have DDL privileges. Other API modules must still start normally.
    }
  }

  /** Create visitor compatibility storage on startup; the privileged SQL migration is the durable path. */
  async ensureVisitorEntrySchema(): Promise<void> {
    if (!this.pool) return;
    await this.pool.query(`ALTER TABLE visitors ADD COLUMN IF NOT EXISTS vehicle_number VARCHAR(32)`);
    await this.pool.query(`ALTER TABLE society_invitations ADD COLUMN IF NOT EXISTS display_name VARCHAR(160)`);
    await this.pool.query(`CREATE TABLE IF NOT EXISTS visitor_entries (
      id UUID PRIMARY KEY,
      society_id UUID NOT NULL REFERENCES societies(id) ON DELETE CASCADE,
      unit_id UUID NOT NULL REFERENCES units(id) ON DELETE CASCADE,
      flat_number VARCHAR(32) NOT NULL,
      visitor_name VARCHAR(160) NOT NULL,
      visitor_phone VARCHAR(20) NOT NULL,
      purpose VARCHAR(240) NOT NULL,
      vehicle_number VARCHAR(32),
      status VARCHAR(16) NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING','APPROVED','REJECTED')),
      created_by_guard_id UUID NOT NULL REFERENCES users(id),
      created_at TIMESTAMPTZ NOT NULL DEFAULT now()
    )`);
    await this.pool.query(`ALTER TABLE visitor_entries ENABLE ROW LEVEL SECURITY`);
    await this.pool.query(`ALTER TABLE visitor_entries FORCE ROW LEVEL SECURITY`);
    await this.pool.query(`DROP POLICY IF EXISTS visitor_entries_tenant_isolation ON visitor_entries`);
    await this.pool.query(`CREATE POLICY visitor_entries_tenant_isolation ON visitor_entries
      USING (society_id = NULLIF(current_setting('app.current_society_id', true), '')::uuid)
      WITH CHECK (society_id = NULLIF(current_setting('app.current_society_id', true), '')::uuid)`);
    await this.pool.query(`CREATE INDEX IF NOT EXISTS visitor_entries_society_created_idx ON visitor_entries(society_id, created_at DESC)`);
    await this.pool.query(`CREATE INDEX IF NOT EXISTS visitor_entries_society_flat_status_idx ON visitor_entries(society_id, unit_id, status)`);
  }

  // Retry before subscription queries in case startup raced a database/schema restore.
  async ensureSubscriptionColumns(): Promise<void> {
    if (!this.pool) return;
    if (!this.ensureColumnsPromise) {
      this.ensureColumnsPromise = (async () => {
        await this.pool!.query(`ALTER TABLE societies
          ADD COLUMN IF NOT EXISTS subscription_status VARCHAR(32) DEFAULT 'ACTIVE',
          ADD COLUMN IF NOT EXISTS plan_name VARCHAR(100) DEFAULT 'DigiNest Annual Plan',
          ADD COLUMN IF NOT EXISTS annual_fee INTEGER DEFAULT 3000,
          ADD COLUMN IF NOT EXISTS valid_until TIMESTAMPTZ DEFAULT (NOW() + INTERVAL '365 days')`);
        await this.pool!.query(`UPDATE societies
          SET subscription_status = 'ACTIVE',
              plan_name = COALESCE(NULLIF(plan_name, ''), 'DigiNest Annual Plan'),
              annual_fee = COALESCE(annual_fee, 3000),
              valid_until = NOW() + INTERVAL '365 days'
          WHERE valid_until IS NULL`);
      })().catch((error) => {
        this.ensureColumnsPromise = null;
        throw error;
      });
    }
    await this.ensureColumnsPromise;
  }

  // The primary pool is shared with tenant queries; never close it from this wrapper.
  async onModuleDestroy(): Promise<void> {}

  async withPlatformAccess<T>(work: (client: PoolClient) => Promise<T>): Promise<T> {
    if (!this.pool) {
      throw new ServiceUnavailableException('Primary database (DATABASE_URL) is not configured');
    }
    const client = await this.pool.connect();
    let releaseError: Error | undefined;
    try {
      await client.query('BEGIN');
      const result = await work(client);
      await client.query('COMMIT');
      return result;
    } catch (error) {
      try {
        await client.query('ROLLBACK');
      } catch (rollbackError) {
        releaseError = rollbackError instanceof Error ? rollbackError : new Error('Rollback failed');
      }
      throw error;
    } finally {
      client.release(releaseError);
    }
  }
}
