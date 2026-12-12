import { ForbiddenException } from '@nestjs/common';
import { SocietyProfileController } from './society-profile.controller';

describe('SocietyProfileController', () => {
  const societyId = '123e4567-e89b-42d3-a456-426614174000';
  const client = { query: jest.fn() };
  const tenantDb = {
    withSociety: jest.fn(async (_id: string, work: (db: any) => Promise<any>) => work(client)),
  };
  const controller = new SocietyProfileController(tenantDb as any);

  beforeEach(() => {
    tenantDb.withSociety.mockClear();
    client.query.mockReset();
  });

  it('allows only a Society Admin to update the profile', async () => {
    await expect(controller.update({
      societyId,
      membership: { userId: 'user-1', role: 'resident', unitId: null },
    } as any, { name: 'Test Society' })).rejects.toBeInstanceOf(ForbiddenException);
    expect(tenantDb.withSociety).not.toHaveBeenCalled();
  });

  it('updates the society name and saves the selected unit label', async () => {
    client.query
      .mockResolvedValueOnce({ rowCount: 1, rows: [{ societyName: 'Updated Society', society_json: {} }] })
      .mockResolvedValueOnce({ rowCount: 1, rows: [] });

    const result = await controller.update({
      societyId,
      membership: { userId: 'admin-1', role: 'society_admin', unitId: null },
    } as any, {
      name: 'Updated Society',
      unitType: 'BUNGALOW',
      unitLabelGu: 'બંગલો',
      unitLabelEn: 'Bungalow',
    });

    expect(tenantDb.withSociety).toHaveBeenCalledWith(societyId, expect.any(Function));
    expect(client.query.mock.calls[0][1]).toEqual([societyId, 'Updated Society']);
    expect(client.query.mock.calls[1][1]).toEqual([societyId, 'BUNGALOW', 'બંગલો', 'Bungalow']);
    expect(result).toEqual({
      societyName: 'Updated Society',
      unitType: 'BUNGALOW',
      unitLabelGu: 'બંગલો',
      unitLabelEn: 'Bungalow',
    });
  });
});
