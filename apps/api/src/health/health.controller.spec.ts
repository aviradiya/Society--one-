import { Test } from '@nestjs/testing';
import { Pool } from 'pg';
import { PG_POOL } from '../database/database.constants';
import { HealthController } from './health.controller';

describe('HealthController', () => {
  const query = jest.fn();

  const createController = async (pool: Pool | null) => {
    const moduleRef = await Test.createTestingModule({
      controllers: [HealthController],
      providers: [{ provide: PG_POOL, useValue: pool }],
    }).compile();

    return moduleRef.get(HealthController);
  };

  beforeEach(() => {
    query.mockReset();
  });

  it('reports liveness without requiring a database', async () => {
    const controller = await createController(null);
    expect(controller.live()).toEqual({
      status: 'ok',
      service: 'society-one-api',
      version: '0.1.0',
    });
    expect(query).not.toHaveBeenCalled();
  });

  it('returns readiness when the database responds', async () => {
    query.mockResolvedValue({ rows: [{ '?column?': 1 }] });
    const controller = await createController({ query } as unknown as Pool);

    await expect(controller.check()).resolves.toEqual({
      status: 'ok',
      service: 'society-one-api',
      version: '0.1.0',
      database: 'connected',
    });
    expect(query).toHaveBeenCalledWith('SELECT 1');
  });

  it('returns service unavailable when database configuration is missing', async () => {
    const controller = await createController(null);
    await expect(controller.check()).rejects.toMatchObject({ status: 503 });
  });

  it('returns service unavailable when the database query fails', async () => {
    query.mockRejectedValue(new Error('private database connection detail'));
    const controller = await createController({ query } as unknown as Pool);
    await expect(controller.check()).rejects.toMatchObject({
      status: 503,
      response: { message: 'Database unavailable' },
    });
  });
});
