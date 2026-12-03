import { BadRequestException, ForbiddenException, UnauthorizedException } from '@nestjs/common';
import { SocietyMembershipGuard } from './society-membership.guard';
import { TenantDatabaseService } from '../database/tenant-database.service';

describe('SocietyMembershipGuard', () => {
  const societyId = '123e4567-e89b-42d3-a456-426614174000';
  const makeContext = (uid?: string, requestedSocietyId?: string) => ({
    switchToHttp: () => ({
      getRequest: () => ({
        firebaseUser: uid ? { uid } : undefined,
        header: (name: string) => name.toLowerCase() === 'x-society-id' ? requestedSocietyId : undefined,
      }),
    }),
  }) as any;

  it('rejects requests without a verified Firebase identity', async () => {
    const db = { withSociety: jest.fn() } as unknown as TenantDatabaseService;
    const guard = new SocietyMembershipGuard(db);
    await expect(guard.canActivate(makeContext())).rejects.toBeInstanceOf(UnauthorizedException);
    expect(db.withSociety).not.toHaveBeenCalled();
  });

  it('rejects a missing or malformed society id', async () => {
    const db = { withSociety: jest.fn() } as unknown as TenantDatabaseService;
    const guard = new SocietyMembershipGuard(db);
    await expect(guard.canActivate(makeContext('firebase-uid', 'not-a-uuid')))
      .rejects.toBeInstanceOf(BadRequestException);
    expect(db.withSociety).not.toHaveBeenCalled();
  });

  it('rejects a user without an active membership', async () => {
    const db = { withSociety: jest.fn().mockResolvedValue(undefined) } as unknown as TenantDatabaseService;
    const guard = new SocietyMembershipGuard(db);
    await expect(guard.canActivate(makeContext('firebase-uid', societyId)))
      .rejects.toBeInstanceOf(ForbiddenException);
  });

  it('allows an active membership and attaches the verified tenant context', async () => {
    const membership = { userId: 'user-1', role: 'resident', unitId: 'unit-1' };
    const db = { withSociety: jest.fn().mockResolvedValue(membership) } as unknown as TenantDatabaseService;
    const guard = new SocietyMembershipGuard(db);
    const context = makeContext('firebase-uid', societyId);
    expect(await guard.canActivate(context)).toBe(true);
    const req = context.switchToHttp().getRequest();
    expect(req.societyId).toBe(societyId);
    expect(req.membership).toEqual(membership);
  });
});
