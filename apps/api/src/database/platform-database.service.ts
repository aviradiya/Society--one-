import { Inject, Injectable, ServiceUnavailableException } from '@nestjs/common';
import { Pool, PoolClient } from 'pg';
import { PLATFORM_PG_POOL } from './database.constants';

@Injectable()
export class PlatformDatabaseService {
  constructor(@Inject(PLATFORM_PG_POOL) private readonly pool: Pool | null) {}

  async withPlatformAccess<T>(work: (client: PoolClient) => Promise<T>): Promise<T> {
    if (!this.pool) {
      throw new ServiceUnavailableException('Platform database access is not configured');
    }
    const client = await this.pool.connect();
    try {
      await client.query('BEGIN');
      const result = await work(client);
      await client.query('COMMIT');
      return result;
    } catch (error) {
      await client.query('ROLLBACK');
      throw error;
    } finally {
      client.release();
    }
  }
}
