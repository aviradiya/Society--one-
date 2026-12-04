import { TenantDatabaseService } from './tenant-database.service';
import { ServiceUnavailableException } from '@nestjs/common';

describe('TenantDatabaseService', () => {
  it('refuses tenant queries when database is not configured', async () => {
    const service = new TenantDatabaseService(null);
    await expect(service.withSociety('00000000-0000-0000-0000-000000000001', async () => 'ok'))
      .rejects.toBeInstanceOf(ServiceUnavailableException);
  });
});

import { withPassword } from './database.module';

describe('withPassword', () => {
  const base = 'postgresql://society_app@db.example.com/neondb?sslmode=require';
  it('adds the password from DB_PASSWORD', () => {
    expect(withPassword(base, 'abc-DEF_123')).toBe('postgresql://society_app:abc-DEF_123@db.example.com/neondb?sslmode=require');
  });
  it('keeps a password already in the URL', () => {
    const full = 'postgresql://society_app:keep@db.example.com/neondb';
    expect(withPassword(full, 'other')).toBe(full);
  });
  it('leaves the URL alone without a password', () => {
    expect(withPassword(base, '  ')).toBe(base);
    expect(withPassword(undefined, 'x')).toBeUndefined();
  });
});
