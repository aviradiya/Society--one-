import { BadRequestException } from '@nestjs/common';
import { cleanBulkUnits, MAX_BULK_UNITS, SocietyUnitsService } from './society-units.service';
import { TenantDatabaseService } from '../database/tenant-database.service';

describe('cleanBulkUnits', () => {
  it('trims, drops blanks and repeated numbers', () => {
    expect(cleanBulkUnits([{ unitNumber: ' A-101 ' }, { unitNumber: '' }, { unitNumber: 'a-101' }, { unitNumber: 'A-102', floorNumber: 1, areaSqft: '850' }]))
      .toEqual([
        { unitNumber: 'A-101', floorNumber: null, areaSqft: null },
        { unitNumber: 'A-102', floorNumber: 1, areaSqft: 850 },
      ]);
  });

  it('rejects empty, too many, bad floor and bad area', () => {
    expect(() => cleanBulkUnits([])).toThrow(BadRequestException);
    expect(() => cleanBulkUnits('A-101')).toThrow(BadRequestException);
    expect(() => cleanBulkUnits([{ unitNumber: ' ' }])).toThrow(BadRequestException);
    expect(() => cleanBulkUnits(Array.from({ length: MAX_BULK_UNITS + 1 }, (_, i) => ({ unitNumber: `F${i}` })))).toThrow(BadRequestException);
    expect(() => cleanBulkUnits([{ unitNumber: 'A-1', floorNumber: 1.5 }])).toThrow(/A-1/);
    expect(() => cleanBulkUnits([{ unitNumber: 'A-1', areaSqft: -3 }])).toThrow(/A-1/);
  });
});

describe('SocietyUnitsService.createMany', () => {
  it('inserts in one statement and reports flats that already existed', async () => {
    const query = jest.fn().mockResolvedValue({ rows: [{ unitNumber: 'A-102' }] });
    const db = { withSociety: jest.fn((_id: string, work: (c: unknown) => unknown) => work({ query })) } as unknown as TenantDatabaseService;
    const service = new SocietyUnitsService(db);
    const result = await service.createMany('soc-1', [{ unitNumber: 'A-101' }, { unitNumber: 'A-102' }]);
    expect(query).toHaveBeenCalledTimes(1);
    expect(query.mock.calls[0][1]).toEqual(['soc-1', ['A-101', 'A-102'], [null, null], [null, null]]);
    expect(result).toEqual({ created: 1, skippedExisting: ['A-101'] });
  });
});
