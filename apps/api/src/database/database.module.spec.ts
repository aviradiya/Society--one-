import { TenantDatabaseService } from './tenant-database.service';
import { ServiceUnavailableException } from '@nestjs/common';

describe('TenantDatabaseService', () => {
  it('refuses tenant queries when database is not configured', async () => {
    const service = new TenantDatabaseService(null);
    await expect(service.withSociety('00000000-0000-0000-0000-000000000001', async () => 'ok'))
      .rejects.toBeInstanceOf(ServiceUnavailableException);
  });
});
