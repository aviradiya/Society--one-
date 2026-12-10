import { ExecutionContext, ForbiddenException, UnauthorizedException } from '@nestjs/common';
import { PlatformAdminGuard } from './platform-admin.guard';

describe('PlatformAdminGuard', () => {
  const query = jest.fn();
  const client = { query };
  const platformDb = {
    withPlatformAccess: jest.fn((work: (db: typeof client) => Promise<unknown>) => work(client)),
  };
  const guard = new PlatformAdminGuard(platformDb as any);

  function context(uid?: string): ExecutionContext {
    const request = uid ? { firebaseUser: { uid } } : { firebaseUser: undefined };
    return {
      switchToHttp: () => ({ getRequest: () => request }),
    } as unknown as ExecutionContext;
  }

  beforeEach(() => {
    query.mockReset();
    platformDb.withPlatformAccess.mockClear();
  });

  it('allows an active platform administrator UID', async () => {
    query.mockResolvedValue({ rowCount: 1 });
    await expect(guard.canActivate(context('firebase-admin-uid'))).resolves.toBe(true);
    expect(query).toHaveBeenCalledWith(
      "SELECT 1 FROM platform_admins WHERE firebase_uid = $1 AND status = 'active' LIMIT 1",
      ['firebase-admin-uid'],
    );
  });

  it('rejects a UID that is not an active platform administrator', async () => {
    query.mockResolvedValue({ rowCount: 0 });
    await expect(guard.canActivate(context('ordinary-user-uid'))).rejects.toBeInstanceOf(ForbiddenException);
  });

  it('rejects requests without a verified Firebase UID before querying the database', async () => {
    await expect(guard.canActivate(context())).rejects.toBeInstanceOf(UnauthorizedException);
    expect(platformDb.withPlatformAccess).not.toHaveBeenCalled();
    expect(query).not.toHaveBeenCalled();
  });
});
