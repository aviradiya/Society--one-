import { BadRequestException, ForbiddenException, UnauthorizedException } from '@nestjs/common';
import { SocietyMembershipGuard } from './society-membership.guard';
import { TenantDatabaseService } from '../database/tenant-database.service';

describe('SocietyMembershipGuard', () => {
  const societyId = '123e4567-e89b-42d3-a456-426614174000';
  const makeContext = (uid?: string, requestedSocietyId?: string) => {
    const request: any = {
      firebaseUser: uid ? { uid } : undefined,
      header: (name: string) => name.toLowerCase() === 'x-society-id' ? requestedSocietyId : undefined,
    };
    return {
      request,
      context: { switchToHttp: () => ({ getRequest: () => request }) } as any,
    };
  };

  it('rejects requests without a verified Firebase identity', async () => {
    const db = { withSociety: jest.fn() } as unknown as TenantDatabaseService;
    const guard = new SocietyMembershipGuard(db);
    const { context } = makeContext();
    await expect(guard.canActivate(context)).rejects.toBeInstanceOf(UnauthorizedException);
    expect(db.withSociety).not.toHaveBeenCalled();
  });

  it('rejects a missing or malformed society id', async () => {
    const db = { withSociety: jest.fn() } as unknown as TenantDatabaseService;
    const guard = new SocietyMembershipGuard(db);
    const { context } = makeContext('firebase-uid', 'not-a-uuid');
    await expect(guard.canActivate(context)).rejects.toBeInstanceOf(BadRequestException);
    expect(db.withSociety).not.toHaveBeenCalled();
  });

  it('rejects a user without an active membership', async () => {
    const db = { withSociety: jest.fn().mockResolvedValue(undefined) } as unknown as TenantDatabaseService;
    const guard = new SocietyMembershipGuard(db);
    const { context } = makeContext('firebase-uid', societyId);
    await expect(guard.canActivate(context)).rejects.toBeInstanceOf(ForbiddenException);
  });

  it('allows an active membership and attaches the verified tenant context', async () => {
    const membership = { userId: 'user-1', role: 'resident', unitId: 'unit-1' };
    const db = { withSociety: jest.fn().mockResolvedValue(membership) } as unknown as TenantDatabaseService;
    const guard = new SocietyMembershipGuard(db);
    const { context, request } = makeContext('firebase-uid', societyId);
    expect(await guard.canActivate(context)).toBe(true);
    expect(request.societyId).toBe(societyId);
    expect(request.membership).toEqual(membership);
  });

  it('links a pre-registered phone to the Firebase user on first login', async () => {
    const membership = { userId: 'user-1', role: 'society_admin', unitId: null };
    const query = jest.fn().mockResolvedValue({ rowCount: 1, rows: [] });
    const db = {
      withSociety: jest.fn().mockResolvedValue(membership),
      withoutTenant: jest.fn(async (work: any) => work({ query })),
    } as unknown as TenantDatabaseService;
    const guard = new SocietyMembershipGuard(db);
    const { context, request } = makeContext('firebase-uid', societyId);
    request.firebaseUser.phone_number = '+919999900001';
    expect(await guard.canActivate(context)).toBe(true);
    expect(query.mock.calls[0][0]).toContain("LIKE 'pending:%'");
    expect(query.mock.calls[0][1]).toEqual(['firebase-uid', '+919999900001']);
  });
});
