import { TenantDatabaseService } from '../database/tenant-database.service';
import { TenantContext } from './tenant-request';

export const SOCIETY_ID = '123e4567-e89b-42d3-a456-426614174000';
export const USER_ID = '223e4567-e89b-42d3-a456-426614174001';
export const OTHER_USER_ID = '323e4567-e89b-42d3-a456-426614174002';
export const UNIT_ID = '423e4567-e89b-42d3-a456-426614174003';
export const OTHER_UNIT_ID = '523e4567-e89b-42d3-a456-426614174004';
export const ROW_ID = '623e4567-e89b-42d3-a456-426614174005';

export function ctx(role: string, unitId: string | null = UNIT_ID, userId = USER_ID): TenantContext {
  return { societyId: SOCIETY_ID, membership: { userId, role, unitId } };
}

type Responder = (sql: string, params: unknown[]) => { rows: any[]; rowCount?: number } | undefined;

/**
 * A fake TenantDatabaseService. Each query is answered by the first responder whose
 * pattern matches the SQL; unmatched queries return an empty result.
 */
export function fakeDb(responders: Array<[RegExp, Responder | { rows: any[]; rowCount?: number }]> = []) {
  const calls: Array<{ sql: string; params: unknown[] }> = [];
  const client = {
    query: jest.fn(async (sql: string, params: unknown[] = []) => {
      calls.push({ sql, params });
      for (const [pattern, responder] of responders) {
        if (pattern.test(sql)) {
          const res = typeof responder === 'function' ? responder(sql, params) : responder;
          if (res) return { rowCount: res.rows.length, ...res };
        }
      }
      return { rows: [], rowCount: 0 };
    }),
  };
  const db = {
    withSociety: jest.fn(async (societyId: string, work: (c: any) => Promise<unknown>) => {
      expect(societyId).toBe(SOCIETY_ID);
      return work(client);
    }),
    withoutTenant: jest.fn(async (work: (c: any) => Promise<unknown>) => work(client)),
  } as unknown as TenantDatabaseService;
  return { db, client, calls };
}

describe('fake db helper', () => {
  it('answers matching queries and records calls', async () => {
    const { db, calls } = fakeDb([[/SELECT 1/, { rows: [{ ok: true }] }]]);
    const result = await db.withSociety(SOCIETY_ID, async (c) => (await c.query('SELECT 1')).rows[0]);
    expect(result).toEqual({ ok: true });
    expect(calls).toHaveLength(1);
  });
});
