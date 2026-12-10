import { Inject, Injectable, OnModuleDestroy, ServiceUnavailableException } from '@nestjs/common';
import { Pool, PoolClient } from 'pg';
import { PLATFORM_PG_POOL } from './database.constants';

@Injectable()
export class PlatformDatabaseService implements OnModuleDestroy {
  constructor(@Inject(PLATFORM_PG_POOL) private readonly pool: Pool | null) {}

  async onModuleDestroy(): Promise<void> {
    await this.pool?.end();
  }

  async withPlatformAccess<T>(work: (client: PoolClient) => Promise<T>): Promise<T> {
    if (!this.pool) {
      throw new ServiceUnavailableException('Platform database access is not configured');
    }
    const client = await this.pool.connect();
    let releaseError: Error | undefined;
    try {
      await client.query('BEGIN');
      const result = await work(client);
      await client.query('COMMIT');
      return result;
    } catch (error) {
      // Preserve the original query/commit error even if PostgreSQL also rejects ROLLBACK.
      try {
        await client.query('ROLLBACK');
      } catch (rollbackError) {
        // Discard a connection whose transaction state could not be reset.
        releaseError = rollbackError instanceof Error ? rollbackError : new Error('Rollback failed');
      }
      throw error;
    } finally {
      client.release(releaseError);
    }
  }
}
