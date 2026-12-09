import { BadRequestException } from '@nestjs/common';
import { PlatformSocietiesController } from './platform-societies.controller';

describe('PlatformSocietiesController input validation', () => {
  const platformDb = { withPlatformAccess: jest.fn() };
  const tenantDb = { withoutTenant: jest.fn(), withSociety: jest.fn() };
  const controller = new PlatformSocietiesController(platformDb as any, tenantDb as any);
  const platformRequest = { firebaseUser: { uid: 'platform-uid' } } as any;

  beforeEach(() => platformDb.withPlatformAccess.mockReset());

  it('rejects a non-object create body', async () => {
    await expect(controller.create(platformRequest, null as any)).rejects.toBeInstanceOf(BadRequestException);
    expect(platformDb.withPlatformAccess).not.toHaveBeenCalled();
  });

  it('requires the initial Society Admin phone and flat number', async () => {
    await expect(controller.create(platformRequest, { companyName: 'Company', societyName: 'Society' } as any)).rejects.toBeInstanceOf(BadRequestException);
    expect(platformDb.withPlatformAccess).not.toHaveBeenCalled();
  });

  it('rejects non-text names', async () => {
    await expect(controller.create(platformRequest, { companyName: 123, societyName: 'Test' } as any))
      .rejects.toBeInstanceOf(BadRequestException);
    expect(platformDb.withPlatformAccess).not.toHaveBeenCalled();
  });

  it('rejects overlong address values', async () => {
    await expect(controller.create(platformRequest, {
      companyName: 'Company', societyName: 'Society', address: 'x'.repeat(501),
    })).rejects.toBeInstanceOf(BadRequestException);
    expect(platformDb.withPlatformAccess).not.toHaveBeenCalled();
  });

  it('rejects non-boolean isDemo values', async () => {
    await expect(controller.create(platformRequest, {
      companyName: 'Company', societyName: 'Society', isDemo: 'true',
    } as any)).rejects.toBeInstanceOf(BadRequestException);
    expect(platformDb.withPlatformAccess).not.toHaveBeenCalled();
  });

  it('rejects invalid society ids before database access', async () => {
    await expect(controller.update('not-a-uuid', {})).rejects.toBeInstanceOf(BadRequestException);
    expect(platformDb.withPlatformAccess).not.toHaveBeenCalled();
  });

  it('rejects unsupported society statuses', async () => {
    await expect(controller.update('123e4567-e89b-42d3-a456-426614174000', {
      status: 'deleted' as any,
    })).rejects.toBeInstanceOf(BadRequestException);
    expect(platformDb.withPlatformAccess).not.toHaveBeenCalled();
  });

  it('rejects overlong city values', async () => {
    await expect(controller.update('123e4567-e89b-42d3-a456-426614174000', {
      city: 'x'.repeat(101),
    })).rejects.toBeInstanceOf(BadRequestException);
    expect(platformDb.withPlatformAccess).not.toHaveBeenCalled();
  });

  it('rejects overlong search queries', async () => {
    await expect(controller.list('x'.repeat(121))).rejects.toBeInstanceOf(BadRequestException);
    expect(platformDb.withPlatformAccess).not.toHaveBeenCalled();
  });
});
