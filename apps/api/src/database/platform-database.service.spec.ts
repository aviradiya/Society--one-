import { ServiceUnavailableException } from '@nestjs/common';
import { PlatformDatabaseService } from './platform-database.service';

describe('PlatformDatabaseService', () => {
  it('refuses platform queries when the isolated platform connection is not configured', async () => {
    const service = new PlatformDatabaseService(null);
    await expect(service.withPlatformAccess(async () => 'ok'))
      .rejects.toBeInstanceOf(ServiceUnavailableException);
  });
});
