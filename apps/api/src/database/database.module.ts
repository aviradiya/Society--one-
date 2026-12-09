import { Module } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { Pool } from 'pg';
import { PG_POOL, PLATFORM_PG_POOL } from './database.constants';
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
    TenantDatabaseService,
    {
      provide: PLATFORM_PG_POOL,
      inject: [ConfigService],
      useFactory: (config: ConfigService) => {
        // Prefer a dedicated platform database when configured. Otherwise use the
        // application's primary database so platform endpoints do not silently fail
        // when only DATABASE_URL / DB_PASSWORD are present in the hosting environment.
        const platformUrl = config.get<string>('PLATFORM_DATABASE_URL') ?? config.get<string>('DATABASE_URL');
        const platformPassword = config.get<string>('PLATFORM_DB_PASSWORD') ?? config.get<string>('DB_PASSWORD');
        const connectionString = withPassword(platformUrl, platformPassword);
        if (!connectionString) return null;
        return new Pool({ connectionString, max: 2, connectionTimeoutMillis: 5000 });
      },
    },
    PlatformDatabaseService,
  ],
  exports: [PG_POOL, TenantDatabaseService, PlatformDatabaseService],
})
export class DatabaseModule {}
