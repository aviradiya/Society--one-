import { Pool, PoolClient } from 'pg';
import { TenantDatabaseService } from './tenant-database.service';

describe('TenantDatabaseService transaction isolation', () => {
  const societyId = '00000000-0000-4000-8000-000000000001';
  let query: jest.Mock;
  let release: jest.Mock;
  let connect: jest.Mock;
  let service: TenantDatabaseService;

  beforeEach(() => {
    query = jest.fn().mockResolvedValue({ rows: [] });
    release = jest.fn();
    const client = { query, release } as unknown as PoolClient;
    connect = jest.fn().mockResolvedValue(client);
    service = new TenantDatabaseService({ connect } as unknown as Pool);
  });

  it('sets tenant context transaction-locally before tenant work and commits', async () => {
    const work = jest.fn().mockResolvedValue('done');

    await expect(service.withSociety(societyId, work)).resolves.toBe('done');

    expect(query.mock.calls).toEqual([
      ['BEGIN'],
      [\"SELECT set_config('app.current_society_id', $1, true)\", [societyId]],
      ['COMMIT'],
    ]);
    expect(work).toHaveBeenCalledTimes(1);
    expect(release).toHaveBeenCalledTimes(1);
  });

  it('rolls back and releases the pooled connection when tenant work fails', async () => {
    const failure = new Error('query failed');
    const work = jest.fn().mockRejectedValue(failure);

    await expect(service.withSociety(societyId, work)).rejects.toBe(failure);

    expect(query).toHaveBeenNthCalledWith(1, 'BEGIN');
    expect(query).toHaveBeenNthCalledWith(2, \"SELECT set_config('app.current_society_id', $1, true)\", [societyId]);
    expect(query).toHaveBeenNthCalledWith(3, 'ROLLBACK');
    expect(release).toHaveBeenCalledTimes(1);
  });

  it('does not set tenant context in a global-table transaction', async () => {
    await expect(service.withoutTenant(async () => 'global')).resolves.toBe('global');

    expect(query.mock.calls).toEqual([['BEGIN'], ['COMMIT']]);
    expect(release).toHaveBeenCalledTimes(1);
  });

  it('resolves invitation tenant before setting transaction-local context', async () => {
    query.mockResolvedValueOnce({ rows: [{ society_id: societyId }] });
    const work = jest.fn().mockResolvedValue('accepted');

    await expect(service.withInvitationToken('hashed-token', work)).resolves.toBe('accepted');

    expect(query.mock.calls).toEqual([
      ['BEGIN'],
      ['SELECT society_id FROM society_invitations WHERE token_hash = $1', ['hashed-token']],
      [\"SELECT set_config('app.current_society_id', $1, true)\", [societyId]],
      ['COMMIT'],
    ]);
    expect(work).toHaveBeenCalledWith(expect.anything(), societyId);
    expect(release).toHaveBeenCalledTimes(1);
  });
});
