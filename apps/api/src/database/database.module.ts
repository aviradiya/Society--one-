import { Module } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { Pool } from 'pg';
import { MIGRATION_POOL, PG_POOL } from './database.constants';
import { PlatformDatabaseService } from './platform-database.service';
import { TenantDatabaseService } from './tenant-database.service';

/**
 * Lets the host keep the (non-secret) database address in DATABASE_URL and the password
 * alone in DB_PASSWORD. A password already inside DATABASE_URL is never overwritten.
 */
export function withPassword(databaseUrl?: string, password?: string): string | undefined {
  if (!databaseUrl) return undefined;
  const pw = password?.trim();
  if (!pw) return databaseUrl;
  try {
    const url = new URL(databaseUrl);
    if (url.password) return databaseUrl;
    url.password = encodeURIComponent(pw);
    return url.toString();
  } catch {
    return databaseUrl;
  }
}

@Module({
  providers: [
    {
      provide: PG_POOL,
      inject: [ConfigService],
      useFactory: (config: ConfigService) => {
        const connectionString = withPassword(config.get<string>('DATABASE_URL'), config.get<string>('DB_PASSWORD'));
        if (!connectionString) return null;
        return new Pool({ connectionString, max: 10, connectionTimeoutMillis: 5000 });
      },
    },
    {
      provide: MIGRATION_POOL,
      inject: [ConfigService],
      useFactory: (config: ConfigService) => {
        // DDL is intentionally isolated from society_app, which has no schema privileges.
        const connectionString = withPassword(config.get<string>('MIGRATIONS_DATABASE_URL'), config.get<string>('MIGRATIONS_DB_PASSWORD'));
        if (!connectionString) return null;
        return new Pool({ connectionString, max: 2, connectionTimeoutMillis: 5000 });
      },
    },
    TenantDatabaseService,
    PlatformDatabaseService,
  ],
  exports: [PG_POOL, TenantDatabaseService, PlatformDatabaseService],
})
export class DatabaseModule {}
