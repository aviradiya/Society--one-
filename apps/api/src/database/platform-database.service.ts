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
