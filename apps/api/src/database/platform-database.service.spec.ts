import { ServiceUnavailableException } from '@nestjs/common';
import { Pool, PoolClient } from 'pg';
import { PlatformDatabaseService } from './platform-database.service';

describe('PlatformDatabaseService', () => {
  it('refuses platform queries when the isolated platform connection is not configured', async () => {
    const service = new PlatformDatabaseService(null);
    await expect(service.withPlatformAccess(async () => 'ok'))
      .rejects.toBeInstanceOf(ServiceUnavailableException);
  });

  it('commits successful work and releases the client', async () => {
    const query = jest.fn().mockResolvedValue({});
    const release = jest.fn();
    const pool = { connect: jest.fn().mockResolvedValue({ query, release }) };
    const service = new PlatformDatabaseService(pool as unknown as Pool);

    await expect(service.withPlatformAccess(async () => 'created')).resolves.toBe('created');
    expect(query.mock.calls.map(([sql]) => sql)).toEqual(['BEGIN', 'COMMIT']);
    expect(release).toHaveBeenCalledTimes(1);
  });

  it('preserves the original failure if rollback also fails and releases the client', async () => {
    const originalError = new Error('insert failed');
    const rollbackError = new Error('rollback failed');
    const query = jest.fn()
      .mockResolvedValueOnce({})
      .mockRejectedValueOnce(rollbackError);
    const release = jest.fn();
    const pool = { connect: jest.fn().mockResolvedValue({ query, release }) };
    const service = new PlatformDatabaseService(pool as unknown as Pool);

    await expect(service.withPlatformAccess(async () => {
      throw originalError;
    })).rejects.toBe(originalError);
    expect(query.mock.calls.map(([sql]) => sql)).toEqual(['BEGIN', 'ROLLBACK']);
    expect(release).toHaveBeenCalledTimes(1);
    expect(release).toHaveBeenCalledWith(rollbackError);
  });

  it('does not close the shared primary pool during module shutdown', async () => {
    const end = jest.fn().mockResolvedValue(undefined);
    const service = new PlatformDatabaseService({ end } as unknown as Pool);
    await service.onModuleDestroy();
    expect(end).not.toHaveBeenCalled();
  });
});
