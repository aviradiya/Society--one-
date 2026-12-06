import { BadRequestException, ConflictException } from '@nestjs/common';
import { SocietyUnitsService } from './society-units.service';
import { ROW_ID, SOCIETY_ID, USER_ID, fakeDb } from '../common/fake-db.spec-helper.spec';

describe('SocietyUnitsService.setMemberStatus', () => {
  const OTHER_USER = '323e4567-e89b-42d3-a456-426614174000';

  it('removes a member who left, and records it', async () => {
    const { db, calls } = fakeDb([
      [/FROM memberships m JOIN roles r ON r.id = m.role_id\s+WHERE m.society_id = \$1 AND m.id/, { rows: [{ id: ROW_ID, userId: OTHER_USER, status: 'active', role: 'guard' }] }],
      [/UPDATE memberships SET status/, { rows: [{ membershipId: ROW_ID, status: 'inactive' }] }],
    ]);
    await expect(new SocietyUnitsService(db).setMemberStatus(SOCIETY_ID, USER_ID, ROW_ID, 'inactive'))
      .resolves.toEqual({ membershipId: ROW_ID, status: 'inactive' });
    expect(calls.some((c) => c.sql.includes('audit'))).toBe(true);
  });

  it('does not let the admin remove themselves', async () => {
    const { db } = fakeDb([[/WHERE m.society_id = \$1 AND m.id/, { rows: [{ id: ROW_ID, userId: USER_ID, status: 'active', role: 'society_admin' }] }]]);
    await expect(new SocietyUnitsService(db).setMemberStatus(SOCIETY_ID, USER_ID, ROW_ID, 'inactive'))
      .rejects.toBeInstanceOf(BadRequestException);
  });

  it('keeps at least one Society Admin', async () => {
    const { db } = fakeDb([
      [/WHERE m.society_id = \$1 AND m.id/, { rows: [{ id: ROW_ID, userId: OTHER_USER, status: 'active', role: 'society_admin' }] }],
      [/count\(\*\)::int AS n/, { rows: [{ n: 1 }] }],
    ]);
    await expect(new SocietyUnitsService(db).setMemberStatus(SOCIETY_ID, USER_ID, ROW_ID, 'inactive'))
      .rejects.toBeInstanceOf(ConflictException);
  });
});
