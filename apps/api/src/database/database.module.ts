import { Module } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { Pool } from 'pg';
import { PG_POOL } from './database.constants';
import { TenantDatabaseService } from './tenant-database.service';

@Module({
  providers: [
    {
      provide: PG_POOL,
      inject: [ConfigService],
      useFactory: (config: ConfigService) => {
        const connectionString = config.get<string>('DATABASE_URL');
        if (!connectionString) return null;
        return new Pool({ connectionString, max: 10, connectionTimeoutMillis: 5000 });
      },
    },
    TenantDatabaseService,
  ],
  exports: [PG_POOL, TenantDatabaseService],
})
export class DatabaseModule {}
