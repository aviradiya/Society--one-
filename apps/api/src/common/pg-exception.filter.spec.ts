import { pgErrorToHttp } from './pg-exception.filter';

describe('pgErrorToHttp', () => {
  it('explains a duplicate pending invitation', () => {
    expect(pgErrorToHttp({ code: '23505', constraint: 'uq_society_invitation_active_phone_role' }))
      .toEqual({ status: 409, message: expect.stringContaining('pending invitation') });
  });
  it('explains a phone already linked to another login', () => {
    expect(pgErrorToHttp({ code: '23505', constraint: 'users_phone_e164_key' })?.status).toBe(409);
  });
  it('turns a bad id into 400 instead of 500', () => {
    expect(pgErrorToHttp({ code: '22P02' })?.status).toBe(400);
    expect(pgErrorToHttp({ code: '23514' })?.status).toBe(400);
  });
  it('leaves unknown errors alone (stay 500)', () => {
    expect(pgErrorToHttp(new Error('boom'))).toBeNull();
    expect(pgErrorToHttp({ code: '57P01' })).toBeNull();
  });
});
