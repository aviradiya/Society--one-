import { BadRequestException, ForbiddenException, NotFoundException } from '@nestjs/common';
import { NoticesService } from './notices.service';
import { ROW_ID, ctx, fakeDb } from '../common/fake-db.spec-helper.spec';

describe('NoticesService', () => {
  it('only lets the society office post notices', async () => {
    const { db } = fakeDb();
    await expect(new NoticesService(db).create(ctx('resident'), { title: 'Water cut', body: 'Tomorrow 10-2' }))
      .rejects.toBeInstanceOf(ForbiddenException);
    await expect(new NoticesService(db).create(ctx('guard'), { title: 'Water cut', body: 'Tomorrow 10-2' }))
      .rejects.toBeInstanceOf(ForbiddenException);
  });

  it('publishes immediately by default and audits the post', async () => {
    const { db, calls } = fakeDb([[/INSERT INTO notices/, { rows: [{ noticeId: ROW_ID }] }]]);
    await new NoticesService(db).create(ctx('society_admin', null), { title: 'Water cut', body: 'Tomorrow 10-2', priority: 'important' });
    const insert = calls.find((c) => c.sql.includes('INSERT INTO notices'))!;
    expect(insert.params[3]).toBe('important');
    expect(insert.params[4]).toBe(true);
    expect(calls.some((c) => c.sql.includes('INSERT INTO audit_logs'))).toBe(true);
  });

  it('rejects an expiry in the past', async () => {
    const { db } = fakeDb();
    await expect(new NoticesService(db).create(ctx('society_admin', null), { title: 'A', body: 'B', expiresAt: '2000-01-01T00:00:00Z' }))
      .rejects.toBeInstanceOf(BadRequestException);
  });

  it('never shows drafts to residents even if they ask', async () => {
    const { db, calls } = fakeDb();
    await new NoticesService(db).list(ctx('resident'), { includeAll: 'true' });
    expect(calls[0].params[1]).toBe(false);
  });

  it('reports a missing notice on withdraw', async () => {
    const { db } = fakeDb();
    await expect(new NoticesService(db).withdraw(ctx('society_admin', null), ROW_ID)).rejects.toBeInstanceOf(NotFoundException);
  });
});
