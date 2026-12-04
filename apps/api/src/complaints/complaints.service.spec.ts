import { BadRequestException, ForbiddenException, NotFoundException } from '@nestjs/common';
import { ComplaintsService, canChangeStatus } from './complaints.service';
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
});
