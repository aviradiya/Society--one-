import { ExecutionContext, UnauthorizedException } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { FirebaseAuthGuard } from './firebase-auth.guard';

describe('FirebaseAuthGuard', () => {
  const config = { get: jest.fn().mockReturnValue('demo-project-id') } as unknown as ConfigService;
  const guard = new FirebaseAuthGuard(config);
  const context = (authorization?: string) => ({
    switchToHttp: () => ({ getRequest: () => ({ headers: authorization ? { authorization } : {} }) }),
  }) as unknown as ExecutionContext;

  it('rejects requests without a bearer token', async () => {
    await expect(guard.canActivate(context())).rejects.toBeInstanceOf(UnauthorizedException);
  });

  it('rejects an empty bearer token', async () => {
    await expect(guard.canActivate(context('Bearer   '))).rejects.toBeInstanceOf(UnauthorizedException);
  });
});
