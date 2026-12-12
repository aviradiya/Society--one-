import { BadRequestException, ConflictException, NotFoundException } from '@nestjs/common';
import { SocietyUnitsService } from './society-units.service';
import { ROW_ID, SOCIETY_ID, fakeDb } from '../common/fake-db.spec-helper.spec';

describe('SocietyUnitsService.rename', () => {
  it('changes the number of an existing flat / bungalow', async () => {
    const { db, calls } = fakeDb([[/UPDATE units SET unit_number/, { rows: [{ unitId: ROW_ID, unitNumber: '1', status: 'active' }], rowCount: 1 }]]);
    await expect(new SocietyUnitsService(db).rename(SOCIETY_ID, ROW_ID, '  1 ')).resolves.toEqual({ unitId: ROW_ID, unitNumber: '1', status: 'active' });
    expect(calls.find((c) => c.sql.includes('UPDATE units'))!.params).toEqual([SOCIETY_ID, ROW_ID, '1']);
  });

  it('refuses an empty or too long number', async () => {
    const { db } = fakeDb();
    await expect(new SocietyUnitsService(db).rename(SOCIETY_ID, ROW_ID, ' ')).rejects.toBeInstanceOf(BadRequestException);
    await expect(new SocietyUnitsService(db).rename(SOCIETY_ID, ROW_ID, 'x'.repeat(41))).rejects.toBeInstanceOf(BadRequestException);
  });

  it('explains a number that is already used', async () => {
    const { db } = fakeDb([[/UPDATE units SET unit_number/, () => { throw Object.assign(new Error('duplicate'), { code: '23505' }); }]]);
    await expect(new SocietyUnitsService(db).rename(SOCIETY_ID, ROW_ID, 'A-102')).rejects.toBeInstanceOf(ConflictException);
  });

  it('says so when the flat does not exist', async () => {
    const { db } = fakeDb([[/UPDATE units SET unit_number/, { rows: [], rowCount: 0 }]]);
    await expect(new SocietyUnitsService(db).rename(SOCIETY_ID, ROW_ID, '1')).rejects.toBeInstanceOf(NotFoundException);
  });
});
