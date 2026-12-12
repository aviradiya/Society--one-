import { BadRequestException, ServiceUnavailableException } from '@nestjs/common';

/**
 * What a society calls its homes: Flat, Bungalow, House, Row-House, or any word the
 * Society Admin types (CUSTOM). Stored on societies.unit_type / unit_label_gu / unit_label_en
 * (migration 022). Empty means the app default, "House" / "મકાન".
 */
export const UNIT_TYPES = ['FLAT', 'BUNGALOW', 'HOUSE', 'ROW_HOUSE', 'CUSTOM'] as const;
export type UnitType = (typeof UNIT_TYPES)[number];

export const UNIT_TYPE_PRESETS: Record<Exclude<UnitType, 'CUSTOM'>, { gu: string; en: string }> = {
  FLAT: { gu: 'ફ્લેટ', en: 'Flat' },
  BUNGALOW: { gu: 'બંગલો', en: 'Bungalow' },
  HOUSE: { gu: 'મકાન', en: 'House' },
  ROW_HOUSE: { gu: 'રો-હાઉસ', en: 'Row-House' },
};

export const DEFAULT_UNIT_LABEL = { unitType: 'HOUSE' as UnitType, unitLabelGu: 'મકાન', unitLabelEn: 'House' };

export interface UnitLabel {
  unitType: UnitType;
  unitLabelGu: string;
  unitLabelEn: string;
}

const MAX_LABEL = 40;

function cleanLabel(value: unknown, field: string): string | null | undefined {
  if (value === undefined) return undefined;
  if (value === null) return null;
  if (typeof value !== 'string') throw new BadRequestException(`${field} must be text`);
  const trimmed = value.replace(/\s+/g, ' ').trim();
  if (trimmed.length > MAX_LABEL) throw new BadRequestException(`${field} must be at most ${MAX_LABEL} characters`);
  if (/[<>{}\\]/.test(trimmed)) throw new BadRequestException(`${field} contains characters that are not allowed`);
  return trimmed || null;
}

function presetFor(gu: string | null, en: string | null): UnitType | null {
  for (const [type, preset] of Object.entries(UNIT_TYPE_PRESETS)) {
    if ((gu && gu === preset.gu) || (en && en.toLowerCase() === preset.en.toLowerCase())) return type as UnitType;
  }
  return null;
}

/**
 * Reads unitType / unitLabelGu / unitLabelEn from a request body.
 * Returns undefined when the body does not mention the unit label at all (nothing to change).
 * Blank labels for a preset type are filled from the preset; a custom word fills the other language.
 */
export function parseUnitLabelInput(body: Record<string, unknown> | undefined | null): UnitLabel | undefined {
  if (!body) return undefined;
  const { unitType: rawType, unitLabelGu: rawGu, unitLabelEn: rawEn, unitLabel: rawSingle } = body as Record<string, unknown>;
  if (rawType === undefined && rawGu === undefined && rawEn === undefined && rawSingle === undefined) return undefined;

  let gu = cleanLabel(rawGu, 'unitLabelGu') ?? null;
  let en = cleanLabel(rawEn, 'unitLabelEn') ?? null;
  const single = cleanLabel(rawSingle, 'unitLabel') ?? null;
  if (single) {
    // One word typed for both languages: Gujarati script goes to gu, anything else to en.
    if (/[઀-૿]/.test(single)) gu = gu ?? single; else en = en ?? single;
  }

  let type: UnitType | null = null;
  if (rawType !== undefined && rawType !== null && rawType !== '') {
    if (typeof rawType !== 'string' || !UNIT_TYPES.includes(rawType.toUpperCase() as UnitType)) {
      throw new BadRequestException('unitType must be one of ' + UNIT_TYPES.join(', '));
    }
    type = rawType.toUpperCase() as UnitType;
  }

  if (type && type !== 'CUSTOM') {
    const preset = UNIT_TYPE_PRESETS[type];
    return { unitType: type, unitLabelGu: gu ?? preset.gu, unitLabelEn: en ?? preset.en };
  }
  if (!gu && !en) {
    if (type === 'CUSTOM') throw new BadRequestException('Type the unit label for a custom unit type');
    return { ...DEFAULT_UNIT_LABEL };
  }
  const matched = presetFor(gu, en);
  if (matched && type !== 'CUSTOM') {
    const preset = UNIT_TYPE_PRESETS[matched as Exclude<UnitType, 'CUSTOM'>];
    return {
      unitType: matched,
      unitLabelGu: gu ?? preset.gu,
      unitLabelEn: en && en.toLowerCase() !== preset.en.toLowerCase() ? en : preset.en,
    };
  }
  return { unitType: 'CUSTOM', unitLabelGu: gu ?? en!, unitLabelEn: en ?? gu! };
}

/** Unit label from a societies row read with `to_jsonb(s) AS society_json` (works before migration 022 too). */
export function unitLabelFromRow(row: Record<string, unknown> | undefined | null): UnitLabel {
  const json = (row?.society_json ?? row ?? {}) as Record<string, unknown>;
  const rawType = typeof json.unit_type === 'string' ? json.unit_type.toUpperCase() : null;
  const gu = typeof json.unit_label_gu === 'string' && json.unit_label_gu.trim() ? json.unit_label_gu.trim() : null;
  const en = typeof json.unit_label_en === 'string' && json.unit_label_en.trim() ? json.unit_label_en.trim() : null;
  const type = rawType && UNIT_TYPES.includes(rawType as UnitType) ? (rawType as UnitType) : null;
  if (type && type !== 'CUSTOM') {
    const preset = UNIT_TYPE_PRESETS[type];
    return { unitType: type, unitLabelGu: gu ?? preset.gu, unitLabelEn: en ?? preset.en };
  }
  if (gu || en) return { unitType: 'CUSTOM', unitLabelGu: gu ?? en!, unitLabelEn: en ?? gu! };
  return { ...DEFAULT_UNIT_LABEL };
}

interface Queryable { query: (sql: string, params?: unknown[]) => Promise<{ rowCount?: number | null; rows: any[] }> }

/** Saves the unit label on one society. A clear message (not a crash) if migration 022 is not applied yet. */
export async function saveUnitLabel(db: Queryable, societyId: string, label: UnitLabel): Promise<UnitLabel> {
  try {
    await db.query(
      'UPDATE societies SET unit_type=$2, unit_label_gu=$3, unit_label_en=$4 WHERE id=$1',
      [societyId, label.unitType, label.unitLabelGu, label.unitLabelEn],
    );
    return label;
  } catch (error) {
    if ((error as { code?: string })?.code === '42703') {
      throw new ServiceUnavailableException('The unit type setting needs a database update (migration 022). Please try again later.');
    }
    throw error;
  }
}
