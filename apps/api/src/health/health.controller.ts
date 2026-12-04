import { Controller, Get, Inject, ServiceUnavailableException } from '@nestjs/common';
import type { Pool } from 'pg';
import { PG_POOL } from '../database/database.constants';

@Controller('health')
export class HealthController {
  constructor(@Inject(PG_POOL) private readonly pool: Pool | null) {}

  @Get()
  async check() {
    if (!this.pool) {
      throw new ServiceUnavailableException('Database unavailable');
    }

    try {
      await this.pool.query('SELECT 1');
    } catch {
      // Do not expose database connection details in the public health response.
      throw new ServiceUnavailableException('Database unavailable');
    }

    return {
      status: 'ok',
      service: 'society-one-api',
      version: '0.1.0',
      database: 'connected',
    };
  }
}
