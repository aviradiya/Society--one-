import { UnauthorizedException } from '@nestjs/common';
import { MySocietiesController } from './my-societies.controller';
import { TenantDatabaseService } from '../database/tenant-database.service';

describe('MySocietiesController', () => {
  const A = '123e4567-e89b-42d3-a456-426614174000';
  const B = '223e4567-e89b-42d3-a456-426614174000';

  const makeDb = (query: jest.Mock) => ({
    withoutTenant: jest.fn(async (work: any) => work({ query })),
  }) as unknown as TenantDatabaseService;

  it('needs a Firebase login', async () => {
    const controller = new MySocietiesController(makeDb(jest.fn()));
    await expect(controller.list({} as any)).rejects.toBeInstanceOf(UnauthorizedException);
  });

  it('returns nothing for someone who has no account yet', async () => {
    const query = jest.fn().mockResolvedValue({ rows: [] });
    const controller = new MySocietiesController(makeDb(query));
    await expect(controller.list({ firebaseUser: { uid: 'u1' } } as any)).resolves.toEqual({ items: [] });
  });

  it('lists only the societies the person is an active member of, one society at a time', async () => {
    const query = jest.fn(async (sql: string, params?: any[]) => {
      if (sql.includes('FROM users')) return { rows: [{ id: 'user-1' }] };
      if (sql.includes('FROM societies')) return { rows: [{ id: A, name: 'Alpha', city: 'Surat', society_json: { unit_type: 'BUNGALOW' } }, { id: B, name: 'Beta', city: null }] };
      if (sql.includes('set_config')) return { rows: [] };
      if (sql.includes('FROM memberships')) return { rows: params?.[1] === A ? [{ role: 'society_admin' }] : [] };
      return { rows: [] };
    });
    const controller = new MySocietiesController(makeDb(query));
    const result = await controller.list({ firebaseUser: { uid: 'u1', phone_number: '+919876543210' } } as any);

    expect(result).toEqual({ items: [{
      societyId: A, societyName: 'Alpha', city: 'Surat', role: 'society_admin',
      unitType: 'BUNGALOW', unitLabelGu: 'બંગલો', unitLabelEn: 'Bungalow',
    }] });
    // The tenant is selected before each membership lookup.
    const calls = query.mock.calls.map((c) => c[0] as string);
    calls.forEach((sql, i) => {
      if (sql.includes('FROM memberships')) expect(calls[i - 1]).toContain('set_config');
    });
    // A pre-registered phone is claimed first.
    expect(calls[0]).toContain('UPDATE users SET firebase_uid');
  });
});
