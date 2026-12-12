import { Inject, Injectable, Logger, OnModuleDestroy, OnModuleInit, ServiceUnavailableException } from '@nestjs/common';
import { Pool, PoolClient } from 'pg';
import { MIGRATION_POOL, PG_POOL } from './database.constants';

/**
 * Platform metadata and society subscriptions live in the primary DATABASE_URL database.
 * Keep this compatibility service for existing platform controllers, but never require a
 * second PLATFORM_DATABASE_URL connection.
 */
@Injectable()
export class PlatformDatabaseService implements OnModuleInit, OnModuleDestroy {
  private readonly logger = new Logger(PlatformDatabaseService.name);
  private ensureColumnsPromise: Promise<void> | null = null;

  constructor(
    @Inject(PG_POOL) private readonly pool: Pool | null,
    @Inject(MIGRATION_POOL) private readonly migrationPool: Pool | null,
  ) {}

  async onModuleInit(): Promise<void> {
    try {
      await this.ensureSubscriptionColumns();
    } catch (error) {
      this.logger.error(`Subscription schema auto-ensure failed: ${error instanceof Error ? error.stack ?? error.message : String(error)}`);
      // Some hosted runtime roles cannot ALTER tables. The privileged Neon migration
      // remains the durable schema path; subscription reads still have a safe fallback.
    }
    try {
      await this.ensureUnitLabelSchema();
    } catch (error) {
      this.logger.error(`Society unit-label migration 022 failed: ${error instanceof Error ? error.stack ?? error.message : String(error)}`);
      // Do not grant DDL to society_app. Configure MIGRATIONS_DATABASE_URL with the Neon schema-owner role.
    }
    try {
      await this.ensureVisitorEntrySchema();
    } catch (error) {
      this.logger.error(`Visitor entry schema auto-ensure failed: ${error instanceof Error ? error.stack ?? error.message : String(error)}`);
      // The owner-run database migration creates the same schema when the runtime role
      // does not have DDL privileges. Other API modules must still start normally.
    }
  }

  /** Ensure visitor storage exists on startup without issuing ALTER against already-migrated tables. */
  async ensureVisitorEntrySchema(): Promise<void> {
    if (!this.pool) return;
    const [visitorColumn, invitationColumn, table] = await Promise.all([
      this.pool.query(`SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='visitors' AND column_name='vehicle_number'`),
      this.pool.query(`SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='society_invitations' AND column_name='display_name'`),
      this.pool.query(`SELECT 1 FROM information_schema.tables WHERE table_schema='public' AND table_name='visitor_entries'`),
    ]);
    // A production app role may not own the existing tables. Only attempt DDL when
    // the corresponding object is actually missing; the owner-run migration handles that case.
    if (!visitorColumn.rowCount) await this.pool.query(`ALTER TABLE visitors ADD COLUMN vehicle_number VARCHAR(32)`);
    if (!invitationColumn.rowCount) await this.pool.query(`ALTER TABLE society_invitations ADD COLUMN display_name VARCHAR(160)`);
    await this.pool.query(`CREATE TABLE IF NOT EXISTS visitor_passes (
      id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
      society_id UUID NOT NULL REFERENCES societies(id) ON DELETE CASCADE,
      unit_id UUID NOT NULL REFERENCES units(id) ON DELETE CASCADE,
      pass_code_hash VARCHAR(64) NOT NULL,
      expires_at TIMESTAMPTZ NOT NULL,
      created_by UUID NOT NULL REFERENCES users(id),
      redeemed_at TIMESTAMPTZ,
      redeemed_by UUID REFERENCES users(id),
      visitor_name VARCHAR(160),
      purpose VARCHAR(16),
      valid_date DATE,
      is_pre_approved BOOLEAN NOT NULL DEFAULT false
    )`);
    await this.pool.query(`ALTER TABLE visitor_passes
      ADD COLUMN IF NOT EXISTS visitor_name VARCHAR(160),
      ADD COLUMN IF NOT EXISTS purpose VARCHAR(16),
      ADD COLUMN IF NOT EXISTS valid_date DATE,
      ADD COLUMN IF NOT EXISTS is_pre_approved BOOLEAN NOT NULL DEFAULT false`);
    await this.pool.query(`CREATE UNIQUE INDEX IF NOT EXISTS visitor_passes_society_hash_uq
      ON visitor_passes(society_id, pass_code_hash)`);
    await this.pool.query(`CREATE INDEX IF NOT EXISTS visitor_passes_valid_today_idx
      ON visitor_passes(society_id, valid_date) WHERE is_pre_approved = true AND redeemed_at IS NULL`);
    await this.pool.query(`ALTER TABLE visitor_passes ENABLE ROW LEVEL SECURITY`);
    await this.pool.query(`ALTER TABLE visitor_passes FORCE ROW LEVEL SECURITY`);
    const passPolicy = await this.pool.query(`SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='visitor_passes' AND policyname='visitor_passes_tenant_isolation'`);
    if (!passPolicy.rowCount) await this.pool.query(`CREATE POLICY visitor_passes_tenant_isolation ON visitor_passes
      USING (society_id = NULLIF(current_setting('app.current_society_id', true), '')::uuid)
      WITH CHECK (society_id = NULLIF(current_setting('app.current_society_id', true), '')::uuid)`);
    if (!table.rowCount) {
      await this.pool.query(`CREATE TABLE visitor_entries (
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
      await this.pool.query(`CREATE POLICY visitor_entries_tenant_isolation ON visitor_entries
        USING (society_id = NULLIF(current_setting('app.current_society_id', true), '')::uuid)
        WITH CHECK (society_id = NULLIF(current_setting('app.current_society_id', true), '')::uuid)`);
      await this.pool.query(`CREATE INDEX visitor_entries_society_created_idx ON visitor_entries(society_id, created_at DESC)`);
      await this.pool.query(`CREATE INDEX visitor_entries_society_flat_status_idx ON visitor_entries(society_id, unit_id, status)`);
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


  /**
   * Apply migration 022 on API startup using a dedicated schema-owner connection.
   * The normal society_app role is deliberately NODDL; never elevate its grants.
   */
  async ensureUnitLabelSchema(): Promise<void> {
    if (!this.migrationPool) {
      this.logger.warn('Migration 022 not auto-applied: configure MIGRATIONS_DATABASE_URL (Neon schema-owner connection) on the API service.');
      return;
    }
    const client = await this.migrationPool.connect();
    try {
      await client.query('BEGIN');
      await client.query(`ALTER TABLE public.societies
        ADD COLUMN IF NOT EXISTS unit_type VARCHAR(20),
        ADD COLUMN IF NOT EXISTS unit_label_gu VARCHAR(40),
        ADD COLUMN IF NOT EXISTS unit_label_en VARCHAR(40)`);
      await client.query(`DO $migration$
        BEGIN
          IF NOT EXISTS (
            SELECT 1 FROM pg_constraint
            WHERE conname = 'societies_unit_type_check'
              AND conrelid = 'public.societies'::regclass
          ) THEN
            ALTER TABLE public.societies
              ADD CONSTRAINT societies_unit_type_check
              CHECK (unit_type IS NULL OR unit_type IN ('FLAT','BUNGALOW','HOUSE','ROW_HOUSE','CUSTOM'));
          END IF;
        END
      $migrationimport { Inject, Injectable, Logger, OnModuleDestroy, OnModuleInit, ServiceUnavailableException } from '@nestjs/common';
import { Pool, PoolClient } from 'pg';
import { MIGRATION_POOL, PG_POOL } from './database.constants';

/**
 * Platform metadata and society subscriptions live in the primary DATABASE_URL database.
 * Keep this compatibility service for existing platform controllers, but never require a
 * second PLATFORM_DATABASE_URL connection.
 */
@Injectable()
export class PlatformDatabaseService implements OnModuleInit, OnModuleDestroy {
  private readonly logger = new Logger(PlatformDatabaseService.name);
  private ensureColumnsPromise: Promise<void> | null = null;

  constructor(
    @Inject(PG_POOL) private readonly pool: Pool | null,
    @Inject(MIGRATION_POOL) private readonly migrationPool: Pool | null,
  ) {}

  async onModuleInit(): Promise<void> {
    try {
      await this.ensureSubscriptionColumns();
    } catch (error) {
      this.logger.error(`Subscription schema auto-ensure failed: ${error instanceof Error ? error.stack ?? error.message : String(error)}`);
      // Some hosted runtime roles cannot ALTER tables. The privileged Neon migration
      // remains the durable schema path; subscription reads still have a safe fallback.
    }
    try {
      await this.ensureUnitLabelSchema();
    } catch (error) {
      this.logger.error(`Society unit-label migration 022 failed: ${error instanceof Error ? error.stack ?? error.message : String(error)}`);
      // Do not grant DDL to society_app. Configure MIGRATIONS_DATABASE_URL with the Neon schema-owner role.
    }
    try {
      await this.ensureVisitorEntrySchema();
    } catch (error) {
      this.logger.error(`Visitor entry schema auto-ensure failed: ${error instanceof Error ? error.stack ?? error.message : String(error)}`);
      // The owner-run database migration creates the same schema when the runtime role
      // does not have DDL privileges. Other API modules must still start normally.
    }
  }

  /** Ensure visitor storage exists on startup without issuing ALTER against already-migrated tables. */
  async ensureVisitorEntrySchema(): Promise<void> {
    if (!this.pool) return;
    const [visitorColumn, invitationColumn, table] = await Promise.all([
      this.pool.query(`SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='visitors' AND column_name='vehicle_number'`),
      this.pool.query(`SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='society_invitations' AND column_name='display_name'`),
      this.pool.query(`SELECT 1 FROM information_schema.tables WHERE table_schema='public' AND table_name='visitor_entries'`),
    ]);
    // A production app role may not own the existing tables. Only attempt DDL when
    // the corresponding object is actually missing; the owner-run migration handles that case.
    if (!visitorColumn.rowCount) await this.pool.query(`ALTER TABLE visitors ADD COLUMN vehicle_number VARCHAR(32)`);
    if (!invitationColumn.rowCount) await this.pool.query(`ALTER TABLE society_invitations ADD COLUMN display_name VARCHAR(160)`);
    await this.pool.query(`CREATE TABLE IF NOT EXISTS visitor_passes (
      id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
      society_id UUID NOT NULL REFERENCES societies(id) ON DELETE CASCADE,
      unit_id UUID NOT NULL REFERENCES units(id) ON DELETE CASCADE,
      pass_code_hash VARCHAR(64) NOT NULL,
      expires_at TIMESTAMPTZ NOT NULL,
      created_by UUID NOT NULL REFERENCES users(id),
      redeemed_at TIMESTAMPTZ,
      redeemed_by UUID REFERENCES users(id),
      visitor_name VARCHAR(160),
      purpose VARCHAR(16),
      valid_date DATE,
      is_pre_approved BOOLEAN NOT NULL DEFAULT false
    )`);
    await this.pool.query(`ALTER TABLE visitor_passes
      ADD COLUMN IF NOT EXISTS visitor_name VARCHAR(160),
      ADD COLUMN IF NOT EXISTS purpose VARCHAR(16),
      ADD COLUMN IF NOT EXISTS valid_date DATE,
      ADD COLUMN IF NOT EXISTS is_pre_approved BOOLEAN NOT NULL DEFAULT false`);
    await this.pool.query(`CREATE UNIQUE INDEX IF NOT EXISTS visitor_passes_society_hash_uq
      ON visitor_passes(society_id, pass_code_hash)`);
    await this.pool.query(`CREATE INDEX IF NOT EXISTS visitor_passes_valid_today_idx
      ON visitor_passes(society_id, valid_date) WHERE is_pre_approved = true AND redeemed_at IS NULL`);
    await this.pool.query(`ALTER TABLE visitor_passes ENABLE ROW LEVEL SECURITY`);
    await this.pool.query(`ALTER TABLE visitor_passes FORCE ROW LEVEL SECURITY`);
    const passPolicy = await this.pool.query(`SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='visitor_passes' AND policyname='visitor_passes_tenant_isolation'`);
    if (!passPolicy.rowCount) await this.pool.query(`CREATE POLICY visitor_passes_tenant_isolation ON visitor_passes
      USING (society_id = NULLIF(current_setting('app.current_society_id', true), '')::uuid)
      WITH CHECK (society_id = NULLIF(current_setting('app.current_society_id', true), '')::uuid)`);
    if (!table.rowCount) {
      await this.pool.query(`CREATE TABLE visitor_entries (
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
      await this.pool.query(`CREATE POLICY visitor_entries_tenant_isolation ON visitor_entries
        USING (society_id = NULLIF(current_setting('app.current_society_id', true), '')::uuid)
        WITH CHECK (society_id = NULLIF(current_setting('app.current_society_id', true), '')::uuid)`);
      await this.pool.query(`CREATE INDEX visitor_entries_society_created_idx ON visitor_entries(society_id, created_at DESC)`);
      await this.pool.query(`CREATE INDEX visitor_entries_society_flat_status_idx ON visitor_entries(society_id, unit_id, status)`);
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

);
      await client.query('COMMIT');
      this.logger.log('Database migration 022 verified/applied: society unit labels are available.');
    } catch (error) {
      try { await client.query('ROLLBACK'); } catch { /* retain the original migration error */ }
      throw error;
    } finally {
      client.release();
    }
  }

  // The primary pool is shared with tenant queries; only close the dedicated migration pool.
  async onModuleDestroy(): Promise<void> {
    await this.migrationPool?.end();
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
