import { ForbiddenException } from '@nestjs/common';
import { NotificationsService, PushSender } from './notifications.service';
import { DevicesService } from './devices.service';
import { VisitorsService } from '../visitors/visitors.service';
import { ROW_ID, SOCIETY_ID, UNIT_ID, USER_ID, ctx, fakeDb } from '../common/fake-db.spec-helper.spec';

const config = (enabled: boolean) => ({ get: (k: string) => (k === 'PUSH_NOTIFICATIONS_ENABLED' && enabled ? 'true' : undefined) }) as any;

describe('NotificationsService', () => {
  it('does nothing when push is switched off', async () => {
    const { db } = fakeDb();
    expect(await new NotificationsService(db, config(false)).notify(SOCIETY_ID, { kind: 'society' }, { title: 't', body: 'b' })).toBe(0);
    expect(db.withSociety).not.toHaveBeenCalled();
  });

  it('sends to the flat\'s devices and removes dead tokens', async () => {
    const { db, calls } = fakeDb([[/FROM memberships m/, { rows: [{ token: 'good' }, { token: 'dead' }] }]]);
    const service = new NotificationsService(db, config(false));
    const sender: PushSender = { send: jest.fn(async () => ({ invalidTokens: ['dead'] })) };
    service.useSender(sender);
    const sent = await service.notify(SOCIETY_ID, { kind: 'unit', unitId: UNIT_ID }, { title: 't', body: 'b' }, USER_ID);
    expect(sent).toBe(1);
    expect(calls[0].params).toEqual([SOCIETY_ID, UNIT_ID, null, null, USER_ID, null]);
    const del = calls.find((c) => c.sql.startsWith('DELETE FROM user_devices'))!;
    expect(del.params).toEqual([['dead']]);
  });

  it('never throws when sending fails', async () => {
    const { db } = fakeDb([[/FROM memberships m/, { rows: [{ token: 'x' }] }]]);
    const service = new NotificationsService(db, config(false));
    service.useSender({ send: async () => { throw new Error('FCM down'); } });
    await expect(service.notify(SOCIETY_ID, { kind: 'society' }, { title: 't', body: 'b' })).resolves.toBe(0);
  });

  it('notifies the flat when the guard records a visitor', async () => {
    const { db } = fakeDb([
      [/SELECT unit_number AS "unitNumber" FROM units/, { rows: [{ unitNumber: 'A-101' }] }],
      [/INSERT INTO visitors/, { rows: [{ visitorId: ROW_ID, approvalStatus: 'pending' }] }],
    ]);
    const notifications = { notify: jest.fn(async () => 1) } as unknown as NotificationsService;
    await new VisitorsService(db, notifications).recordEntry(ctx('guard', null), { visitorName: 'Ravi', unitId: UNIT_ID, phone: '+919876543210', purpose: 'Courier' });
    expect(notifications.notify).toHaveBeenCalledWith(SOCIETY_ID, { kind: 'unit', unitId: UNIT_ID }, expect.objectContaining({
      title: 'Visitor at the Gate',
      body: 'Ravi (Courier) is waiting at the gate for Flat A-101.',
    }));
  });
});

describe('DevicesService', () => {
  it('requires the user to have joined a society first', async () => {
    const { db } = fakeDb();
    await expect(new DevicesService(db).register('uid', { platform: 'android', fcmToken: 'x'.repeat(40) }))
      .rejects.toBeInstanceOf(ForbiddenException);
  });

  it('upserts the token for the signed-in user', async () => {
    const { db, calls } = fakeDb([[/FROM users WHERE firebase_uid/, { rows: [{ id: USER_ID }] }]]);
    await new DevicesService(db).register('uid', { platform: 'android', fcmToken: 'x'.repeat(40) });
    const insert = calls.find((c) => c.sql.includes('INSERT INTO user_devices'))!;
    expect(insert.params).toEqual([USER_ID, 'android', 'x'.repeat(40)]);
  });
});

describe('androidConfig', () => {
  const { androidConfig } = jest.requireActual('./notifications.service');
  it('rings on the visitor channel for visitor messages', () => {
    expect(androidConfig({ title: 't', body: 'b', data: { type: 'visitor', id: 'x' } }).notification)
      .toMatchObject({ channelId: 'visitor_alerts', sound: 'default' });
    expect(androidConfig({ title: 't', body: 'b', data: { type: 'invoice' } }).notification.channelId).toBeUndefined();
  });
});
