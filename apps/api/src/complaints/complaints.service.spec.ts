import { BadRequestException, ForbiddenException, NotFoundException } from '@nestjs/common';
import { ANONYMOUS_LABEL, ANONYMOUS_MONTHLY_LIMIT, ComplaintsService, canChangeStatus, maskComment, maskComplaint } from './complaints.service';
import { OTHER_UNIT_ID, OTHER_USER_ID, ROW_ID, SOCIETY_ID, UNIT_ID, USER_ID, ctx, fakeDb } from '../common/fake-db.spec-helper.spec';

describe('ComplaintsService', () => {
  it('files a resident complaint against their own flat even if another flat is requested', async () => {
    const { db, calls } = fakeDb([
      [/SELECT 1 FROM units/, { rows: [{ '?column?': 1 }] }],
      [/INSERT INTO complaints/, { rows: [{ complaintId: ROW_ID, status: 'open' }] }],
    ]);
    const service = new ComplaintsService(db);
    await service.create(ctx('resident'), { title: 'Lift stuck', description: 'B wing lift', category: 'Lift', unitId: OTHER_UNIT_ID });
    const insert = calls.find((c) => c.sql.includes('INSERT INTO complaints'))!;
    expect(insert.params[0]).toBe(SOCIETY_ID);
    expect(insert.params[1]).toBe(UNIT_ID);
    expect(insert.params[6]).toBe(USER_ID);
    expect(calls.some((c) => c.sql.includes('INSERT INTO audit_logs'))).toBe(true);
  });

  it('rejects a complaint without a title', async () => {
    const { db } = fakeDb();
    await expect(new ComplaintsService(db).create(ctx('resident'), { description: 'x', category: 'y' }))
      .rejects.toBeInstanceOf(BadRequestException);
  });

  it('hides another flat\'s complaint from a resident', async () => {
    const { db } = fakeDb([[/FROM complaints c/, { rows: [{ complaintId: ROW_ID, status: 'open', createdBy: OTHER_USER_ID, unitId: OTHER_UNIT_ID }] }]]);
    await expect(new ComplaintsService(db).get(ctx('resident'), ROW_ID)).rejects.toBeInstanceOf(NotFoundException);
  });

  it('lets the society office see any complaint', async () => {
    const { db } = fakeDb([[/FROM complaints c/, { rows: [{ complaintId: ROW_ID, status: 'open', createdBy: OTHER_USER_ID, unitId: OTHER_UNIT_ID }] }]]);
    const result = await new ComplaintsService(db).get(ctx('society_admin', null), ROW_ID);
    expect(result.complaintId).toBe(ROW_ID);
    expect(result.comments).toEqual([]);
  });

  it('does not let a resident assign complaints', async () => {
    const { db } = fakeDb();
    await expect(new ComplaintsService(db).updateStatus(ctx('resident'), ROW_ID, { status: 'assigned', assignedTo: OTHER_USER_ID }))
      .rejects.toBeInstanceOf(ForbiddenException);
  });

  it('rejects a resident moving their own open complaint to resolved', async () => {
    const { db } = fakeDb([[/FROM complaints c/, { rows: [{ complaintId: ROW_ID, status: 'open', createdBy: USER_ID, unitId: UNIT_ID }] }]]);
    await expect(new ComplaintsService(db).updateStatus(ctx('resident'), ROW_ID, { status: 'resolved' }))
      .rejects.toBeInstanceOf(ForbiddenException);
  });
});

describe('canChangeStatus', () => {
  const own = { status: 'resolved', createdBy: USER_ID };
  it('allows the creator to close or reopen a resolved complaint', () => {
    expect(canChangeStatus(ctx('resident'), own, 'closed')).toBe(true);
    expect(canChangeStatus(ctx('resident'), own, 'reopened')).toBe(true);
  });
  it('blocks other residents', () => {
    expect(canChangeStatus(ctx('resident', UNIT_ID, OTHER_USER_ID), own, 'closed')).toBe(false);
  });
  it('lets management change status but not to the same status', () => {
    expect(canChangeStatus(ctx('committee_member'), { status: 'open', createdBy: OTHER_USER_ID }, 'in_progress')).toBe(true);
    expect(canChangeStatus(ctx('committee_member'), { status: 'open', createdBy: OTHER_USER_ID }, 'open' as any)).toBe(false);
  });

  describe('anonymous complaints', () => {
    it('stores no flat and marks the complaint anonymous', async () => {
      const { db, calls } = fakeDb([[/INSERT INTO complaints/, { rows: [{ complaintId: ROW_ID, status: 'open', isAnonymous: true }] }]]);
      await new ComplaintsService(db).create(ctx('resident'), { title: 'Noise at night', description: 'Loud music after 11', category: 'Other', isAnonymous: true });
      const insert = calls.find((c) => c.sql.includes('INSERT INTO complaints'))!;
      expect(insert.params[1]).toBeNull();
      expect(insert.params[6]).toBe(USER_ID);
      expect(insert.params[7]).toBe(true);
      expect(calls.some((c) => c.sql.includes('SELECT 1 FROM units'))).toBe(false);
    });

    it('refuses anonymous complaints when the society turned them off', async () => {
      const { db, calls } = fakeDb([[/allow_anonymous_complaints/, { rows: [{ allow: false }] }]]);
      await expect(new ComplaintsService(db).create(ctx('resident'), { title: 'T', description: 'D', category: 'C', isAnonymous: true }))
        .rejects.toBeInstanceOf(ForbiddenException);
      expect(calls.some((c) => c.sql.includes('INSERT INTO complaints'))).toBe(false);
    });

    it('limits anonymous complaints per person per month', async () => {
      const { db, calls } = fakeDb([
        [/allow_anonymous_complaints/, { rows: [{ allow: true }] }],
        [/count\(\*\)::int AS n FROM complaints/, { rows: [{ n: ANONYMOUS_MONTHLY_LIMIT }] }],
      ]);
      await expect(new ComplaintsService(db).create(ctx('resident'), { title: 'T', description: 'D', category: 'C', isAnonymous: true }))
        .rejects.toMatchObject({ status: 429 });
      expect(calls.some((c) => c.sql.includes('INSERT INTO complaints'))).toBe(false);
    });

    it('does not check the limit for complaints filed with a name', async () => {
      const { db, calls } = fakeDb([
        [/SELECT 1 FROM units/, { rows: [{ '?column?': 1 }] }],
        [/INSERT INTO complaints/, { rows: [{ complaintId: ROW_ID, status: 'open' }] }],
      ]);
      await new ComplaintsService(db).create(ctx('resident'), { title: 'T', description: 'D', category: 'C' });
      expect(calls.some((c) => c.sql.includes('allow_anonymous_complaints'))).toBe(false);
    });

    it('only a Society Admin can turn anonymous complaints off', async () => {
      const { db } = fakeDb();
      await expect(new ComplaintsService(db).setSettings(ctx('committee_member', null), { allowAnonymous: false }))
        .rejects.toBeInstanceOf(ForbiddenException);
      const admin = fakeDb();
      await expect(new ComplaintsService(admin.db).setSettings(ctx('society_admin', null), { allowAnonymous: false }))
        .resolves.toMatchObject({ allowAnonymous: false });
      expect(admin.calls.some((c) => c.sql.includes('UPDATE societies SET allow_anonymous_complaints'))).toBe(true);
    });

    it('rejects a non-boolean anonymous flag', async () => {
      const { db } = fakeDb();
      await expect(new ComplaintsService(db).create(ctx('resident'), { title: 'T', description: 'D', category: 'C', isAnonymous: 'yes' }))
        .rejects.toBeInstanceOf(BadRequestException);
    });

    it('hides the complainant from the society office, including in comments', async () => {
      const row = { complaintId: ROW_ID, status: 'open', createdBy: OTHER_USER_ID, createdByName: 'Ramesh', unitId: null, unitNumber: null, isAnonymous: true };
      const { db } = fakeDb([
        [/FROM complaint_comments/, { rows: [
          { commentId: 'c1', authorId: OTHER_USER_ID, authorName: 'Ramesh', body: 'Still loud' },
          { commentId: 'c2', authorId: USER_ID, authorName: 'Secretary', body: 'Will check' },
        ] }],
        [/FROM complaints c/, { rows: [row] }],
      ]);
      const result = await new ComplaintsService(db).get(ctx('society_admin', null), ROW_ID);
      expect(result.createdBy).toBeNull();
      expect((result as Record<string, unknown>).createdByName).toBe(ANONYMOUS_LABEL);
      expect(JSON.stringify(result)).not.toContain('Ramesh');
      expect(JSON.stringify(result)).not.toContain(OTHER_USER_ID);
      expect(result.comments[1].authorName).toBe('Secretary');
    });

    it('shows the complainant their own anonymous complaint normally', () => {
      const row = { createdBy: USER_ID, createdByName: 'Me', isAnonymous: true };
      expect(maskComplaint(row, USER_ID)).toMatchObject({ createdBy: USER_ID, createdByName: 'Me', mine: true });
      expect(maskComment({ authorId: USER_ID, authorName: 'Me' }, row, USER_ID)).toEqual({ authorId: USER_ID, authorName: 'Me' });
    });

    it('leaves normal complaints unchanged', () => {
      expect(maskComplaint({ createdBy: OTHER_USER_ID, createdByName: 'Ramesh', isAnonymous: false }, USER_ID))
        .toMatchObject({ createdBy: OTHER_USER_ID, createdByName: 'Ramesh', mine: false });
    });
  });
});
