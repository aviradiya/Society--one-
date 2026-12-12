import { BadRequestException, ServiceUnavailableException } from '@nestjs/common';
import { parseUnitLabelInput, saveUnitLabel, unitLabelFromRow } from './unit-label';

describe('society unit label', () => {
  it('changes nothing when the body does not mention it', () => {
    expect(parseUnitLabelInput({ name: 'Green Park' })).toBeUndefined();
  });

  it('fills the words of a preset type', () => {
    expect(parseUnitLabelInput({ unitType: 'bungalow' })).toEqual({ unitType: 'BUNGALOW', unitLabelGu: 'બંગલો', unitLabelEn: 'Bungalow' });
    expect(parseUnitLabelInput({ unitType: 'ROW_HOUSE', unitLabelGu: '', unitLabelEn: '' }))
      .toEqual({ unitType: 'ROW_HOUSE', unitLabelGu: 'રો-હાઉસ', unitLabelEn: 'Row-House' });
  });

  it('keeps any custom word the Society Admin types', () => {
    expect(parseUnitLabelInput({ unitType: 'CUSTOM', unitLabelGu: 'વિલા', unitLabelEn: 'Villa' }))
      .toEqual({ unitType: 'CUSTOM', unitLabelGu: 'વિલા', unitLabelEn: 'Villa' });
    expect(parseUnitLabelInput({ unitLabel: '  Tenement  ' })).toEqual({ unitType: 'CUSTOM', unitLabelGu: 'Tenement', unitLabelEn: 'Tenement' });
    // A typed preset word is recognised as that preset.
    expect(parseUnitLabelInput({ unitLabelGu: 'બંગલો' })).toEqual({ unitType: 'BUNGALOW', unitLabelGu: 'બંગલો', unitLabelEn: 'Bungalow' });
  });

  it('refuses bad input', () => {
    expect(() => parseUnitLabelInput({ unitType: 'CASTLE' })).toThrow(BadRequestException);
    expect(() => parseUnitLabelInput({ unitType: 'CUSTOM' })).toThrow(BadRequestException);
    expect(() => parseUnitLabelInput({ unitLabelEn: 'x'.repeat(41) })).toThrow(BadRequestException);
    expect(() => parseUnitLabelInput({ unitLabelEn: 5 })).toThrow(BadRequestException);
  });

  it('reads House / મકાન when nothing is saved (also before migration 022)', () => {
    expect(unitLabelFromRow({ society_json: { name: 'Old society' } })).toEqual({ unitType: 'HOUSE', unitLabelGu: 'મકાન', unitLabelEn: 'House' });
    expect(unitLabelFromRow(undefined)).toEqual({ unitType: 'HOUSE', unitLabelGu: 'મકાન', unitLabelEn: 'House' });
    expect(unitLabelFromRow({ society_json: { unit_type: 'FLAT' } })).toEqual({ unitType: 'FLAT', unitLabelGu: 'ફ્લેટ', unitLabelEn: 'Flat' });
  });

  it('explains a missing database update instead of failing silently', async () => {
    const db = { query: jest.fn().mockRejectedValue(Object.assign(new Error('column does not exist'), { code: '42703' })) };
    await expect(saveUnitLabel(db, 'soc-1', { unitType: 'FLAT', unitLabelGu: 'ફ્લેટ', unitLabelEn: 'Flat' }))
      .rejects.toBeInstanceOf(ServiceUnavailableException);
  });
});
