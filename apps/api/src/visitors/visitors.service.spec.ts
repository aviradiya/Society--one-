import { BadRequestException, ConflictException, ForbiddenException, NotFoundException } from '@nestjs/common';
import { VisitorsService, hashPassCode } from './visitors.service';
import { OTHER_UNIT_ID, ROW_ID, SOCIETY_ID, UNIT_ID, USER_ID, ctx, fakeDb } from '../common/fake-db.spec-helper.spec';

describe('VisitorsService', () => {
  it('only lets gate staff record a walk-in visitor', async () => {
    const { db } = fakeDb();
    await expect(new VisitorsService(db).recordEntry(ctx('resident'), { visitorName: 'Ravi', unitId: UNIT_ID }))
      .rejects.toBeInstanceOf(ForbiddenException);
  });

  it('records a pending visitor for an active flat', async () => {
    const { db, calls } = fakeDb([
      [/SELECT unit_number FROM units/, { rows: [{ unit_number: 'A-101' }] }],
      [/INSERT INTO visitors/, { rows: [{ visitorId: ROW_ID, approvalStatus: 'pending' }] }],
    ]);
    const result = await new VisitorsService(db).recordEntry(ctx('guard', null), { visitorName: 'Ravi', unitId: UNIT_ID, phone: '+91 98765 43210', purpose: 'Plumber' });
    expect(result.approvalStatus).toBe('pending');
    expect(result.photoSaved).toBe(false);
    const insert = calls.find((c) => c.sql.includes('INSERT INTO visitors'))!;
    expect(insert.params.slice(1)).toEqual([SOCIETY_ID, UNIT_ID, 'Ravi', '+919876543210', 'guest', 'Plumber', null, null, USER_ID]);
  });

  it('rejects a badly formatted visitor phone', async () => {
    const { db } = fakeDb();
    await expect(new VisitorsService(db).recordEntry(ctx('guard', null), { visitorName: 'Ravi', unitId: UNIT_ID, phone: '98765' }))
      .rejects.toBeInstanceOf(BadRequestException);
    await expect(new VisitorsService(db).recordEntry(ctx('guard', null), { visitorName: 'Ravi', unitId: UNIT_ID, purpose: 'Delivery' }))
      .rejects.toBeInstanceOf(BadRequestException);
    await expect(new VisitorsService(db).recordEntry(ctx('guard', null), { visitorName: 'Ravi', unitId: UNIT_ID, phone: '+919876543210' }))
      .rejects.toBeInstanceOf(BadRequestException);
  });

  it('does not let a resident decide for another flat', async () => {
    const { db } = fakeDb([[/FROM visitors WHERE/, { rows: [{ unitId: OTHER_UNIT_ID, approvalStatus: 'pending' }] }]]);
    await expect(new VisitorsService(db).decide(ctx('resident'), ROW_ID, { decision: 'approved' }))
      .rejects.toBeInstanceOf(NotFoundException);
  });

  it('does not let a guard approve a visitor', async () => {
    const { db } = fakeDb();
    await expect(new VisitorsService(db).decide(ctx('guard', null), ROW_ID, { decision: 'approved' }))
      .rejects.toBeInstanceOf(ForbiddenException);
  });

  it('refuses to decide twice', async () => {
    const { db } = fakeDb([[/FROM visitors WHERE/, { rows: [{ unitId: UNIT_ID, approvalStatus: 'approved' }] }]]);
    await expect(new VisitorsService(db).decide(ctx('resident'), ROW_ID, { decision: 'rejected' }))
      .rejects.toBeInstanceOf(ConflictException);
  });

  it('lets a resident approve their own flat\'s visitor', async () => {
    const { db } = fakeDb([
      [/FROM visitors WHERE/, { rows: [{ unitId: UNIT_ID, approvalStatus: 'pending' }] }],
      [/UPDATE visitors/, { rows: [{ visitorId: ROW_ID, approvalStatus: 'approved' }] }],
    ]);
    const result = await new VisitorsService(db).decide(ctx('resident'), ROW_ID, { decision: 'approved' });
    expect(result.approvalStatus).toBe('approved');
  });

  it('does not approve a visitor the guard already sent back, or a day-old request', async () => {
    for (const row of [{ gone: true, stale: false }, { gone: false, stale: true }]) {
      const { db, calls } = fakeDb([[/FROM visitors WHERE/, { rows: [{ unitId: UNIT_ID, approvalStatus: 'pending', visitorName: 'Ravi', ...row }] }]]);
      await expect(new VisitorsService(db).decide(ctx('resident'), ROW_ID, { decision: 'approved' })).rejects.toBeInstanceOf(ConflictException);
      expect(calls.some((c) => c.sql.includes('UPDATE visitors'))).toBe(false);
    }
  });

  it('creates a 6-digit pass and stores only its hash', async () => {
    const { db, calls } = fakeDb([
      [/SELECT un.unit_number AS "flatNumber"/, { rows: [{ flatNumber: 'A-101', societyName: 'Demo Society' }] }],
      [/INSERT INTO visitor_passes/, { rows: [{ id: ROW_ID, validDate: '2026-12-11' }] }],
    ]);
    const result = await new VisitorsService(db).createPass(ctx('resident'), { visitorName: 'Asha', purpose: 'guest' });
    expect(result.passCode).toMatch(/^\d{6}$/);
    expect(result.qrPayload).toContain(result.passCode);
    const insert = calls.find((c) => c.sql.includes('INSERT INTO visitor_passes'))!;
    expect(insert.params[3]).toBe(hashPassCode(SOCIETY_ID, result.passCode));
    expect(insert.params).not.toContain(result.passCode);
  });

  it('rejects an invalid pass code at the gate', async () => {
    const { db } = fakeDb();
    await expect(new VisitorsService(db).redeemPass(ctx('guard', null), { passCode: '123456' }))
      .rejects.toBeInstanceOf(NotFoundException);
    await expect(new VisitorsService(db).redeemPass(ctx('guard', null), { passCode: '12ab' }))
      .rejects.toBeInstanceOf(BadRequestException);
  });

  it('turns a valid pass into an approved visitor', async () => {
    const { db } = fakeDb([
      [/FROM visitor_passes/, { rows: [{ id: ROW_ID, unitId: UNIT_ID, visitorName: 'Asha', purpose: 'guest', flatNumber: 'A-101' }] }],
      [/INSERT INTO visitors/, { rows: [{ visitorId: ROW_ID, entryAt: new Date().toISOString() }] }],
    ]);
    const result = await new VisitorsService(db).redeemPass(ctx('guard', null), { passCode: '123456' });
    expect(result.status).toBe('APPROVED');
  });
});

describe('normalizeIndianPhone', () => {
  const { normalizeIndianPhone } = jest.requireActual('./visitors.service');
  it('accepts the ways a guard types an Indian mobile number', () => {
    expect(normalizeIndianPhone('9876543210')).toBe('+919876543210');
    expect(normalizeIndianPhone('98765 43210')).toBe('+919876543210');
    expect(normalizeIndianPhone('919876543210')).toBe('+919876543210');
    expect(normalizeIndianPhone('+91 98765-43210')).toBe('+919876543210');
    expect(normalizeIndianPhone('98765')).toBe('98765');
  });
});
