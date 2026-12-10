import { Inject, Injectable, OnModuleDestroy, OnModuleInit, ServiceUnavailableException } from '@nestjs/common';
import { Pool, PoolClient } from 'pg';
import { PG_POOL } from './database.constants';

/**
 * Platform metadata and society subscriptions live in the primary DATABASE_URL database.
 * Keep this compatibility service for existing platform controllers, but never require a
 * second PLATFORM_DATABASE_URL connection.
 */
@Injectable()
export class PlatformDatabaseService implements OnModuleInit, OnModuleDestroy {
  constructor(@Inject(PG_POOL) private readonly pool: Pool | null) {}

  // The primary pool is shared with tenant queries; never close it from this wrapper.\n  async onModuleDestroy(): Promise<void> {}\n\n  async onModuleInit(): Promise<void> {
    if (!this.pool) return;
    // Idempotent startup migration: safe to run on every API restart.
    await this.pool.query(`
      ALTER TABLE societies
        ADD COLUMN IF NOT EXISTS subscription_status text NOT NULL DEFAULT 'ACTIVE',
        ADD COLUMN IF NOT EXISTS plan_name text NOT NULL DEFAULT 'DigiNest Annual Plan',
        ADD COLUMN IF NOT EXISTS annual_fee numeric(10,2) NOT NULL DEFAULT 3000,
        ADD COLUMN IF NOT EXISTS valid_until timestamptz;
      UPDATE societies
         SET subscription_status = 'ACTIVE',
             plan_name = COALESCE(NULLIF(plan_name, ''), 'DigiNest Annual Plan'),
             annual_fee = COALESCE(annual_fee, 3000),
             valid_until = COALESCE(valid_until, now() + interval '365 days')
       WHERE (status = 'active' OR is_demo = true)
         AND (subscription_status IS NULL OR subscription_status = 'TRIAL' OR valid_until IS NULL);
      ALTER TABLE societies ALTER COLUMN subscription_status SET DEFAULT 'PENDING_ACTIVATION';
    `);
  }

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
