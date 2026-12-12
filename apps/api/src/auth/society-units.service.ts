import { BadRequestException, ConflictException, Injectable, NotFoundException } from '@nestjs/common';
import { TenantDatabaseService } from '../database/tenant-database.service';
import { writeAudit } from '../common/audit';

export interface BulkUnitInput { unitNumber?: unknown; floorNumber?: unknown; areaSqft?: unknown }
export interface CleanUnit { unitNumber: string; floorNumber: number | null; areaSqft: number | null }

export const MAX_BULK_UNITS = 500;

/**
 * Validates a bulk flat list: trims numbers, drops blanks and repeats (case-insensitive),
 * and rejects bad floor/area values with the offending flat number in the message.
 */
export function cleanBulkUnits(input: unknown): CleanUnit[] {
  if (!Array.isArray(input) || input.length === 0) throw new BadRequestException('Send at least one flat');
  if (input.length > MAX_BULK_UNITS) throw new BadRequestException(`At most ${MAX_BULK_UNITS} flats at a time`);
  const seen = new Set<string>();
  const out: CleanUnit[] = [];
  for (const raw of input as BulkUnitInput[]) {
    const unitNumber = typeof raw?.unitNumber === 'string' ? raw.unitNumber.trim() : '';
    if (!unitNumber) continue;
    if (unitNumber.length > 40) throw new BadRequestException(`Flat number too long: ${unitNumber.slice(0, 20)}…`);
    const key = unitNumber.toUpperCase();
    if (seen.has(key)) continue;
    seen.add(key);
    const floor = raw.floorNumber === undefined || raw.floorNumber === null || raw.floorNumber === '' ? null : Number(raw.floorNumber);
    if (floor !== null && (!Number.isInteger(floor) || floor < -5 || floor > 200)) throw new BadRequestException(`Floor is not valid for ${unitNumber}`);
    const area = raw.areaSqft === undefined || raw.areaSqft === null || raw.areaSqft === '' ? null : Number(raw.areaSqft);
    if (area !== null && (!Number.isFinite(area) || area <= 0 || area > 100000)) throw new BadRequestException(`Area is not valid for ${unitNumber}`);
    out.push({ unitNumber, floorNumber: floor, areaSqft: area });
  }
  if (!out.length) throw new BadRequestException('No flat numbers found');
  return out;
}

@Injectable()
export class SocietyUnitsService {
  constructor(private readonly tenantDb: TenantDatabaseService) {}

  /** Flat numbers only (no names), for any member — e.g. choosing the flat in a neighbour complaint. */
  async directory(societyId: string) {
    return this.tenantDb.withSociety(societyId, async (client) => {
      const result = await client.query(
        `SELECT u.id AS "unitId", u.unit_number AS "unitNumber" FROM units u
         LEFT JOIN blocks b ON b.id = u.block_id AND b.society_id = u.society_id
         WHERE u.society_id = $1 AND u.status = 'active'
         ORDER BY b.sort_order NULLS FIRST, b.name NULLS FIRST, u.unit_number LIMIT 2000`,
        [societyId],
      );
      return { items: result.rows };
    });
  }

  async list(societyId: string, page = 1, pageSize = 50, search?: string) {
    const safePage = Number.isInteger(page) && page > 0 ? Math.min(page, 100000) : 1;
    const safeSize = Number.isInteger(pageSize) && pageSize > 0 ? Math.min(pageSize, 100) : 50;
    const term = search?.trim() ? `%${search.trim().slice(0, 80)}%` : null;
    return this.tenantDb.withSociety(societyId, async (client) => {
      const result = await client.query(
        `SELECT u.id AS "unitId", u.unit_number AS "unitNumber", u.floor_number AS "floorNumber",
                u.area_sqft AS "areaSqft", u.status, b.id AS "blockId", b.name AS "blockName",
                count(m.id) FILTER (WHERE m.status = 'active')::int AS "activeMembers"
         FROM units u LEFT JOIN blocks b ON b.id = u.block_id AND b.society_id = u.society_id
         LEFT JOIN memberships m ON m.unit_id = u.id AND m.society_id = u.society_id
         WHERE u.society_id = $1 AND ($2::text IS NULL OR u.unit_number ILIKE $2 OR b.name ILIKE $2)
         GROUP BY u.id, b.id, b.name
         ORDER BY b.sort_order NULLS FIRST, b.name NULLS FIRST, u.unit_number
         LIMIT $3 OFFSET $4`,
        [societyId, term, safeSize, (safePage - 1) * safeSize],
      );
      return { items: result.rows, page: safePage, pageSize: safeSize };
    });
  }

  async create(societyId: string, input: { unitNumber: string; blockId?: string | null; floorNumber?: number | null; areaSqft?: number | null }) {
    const unitNumber = input.unitNumber?.trim();
    if (!unitNumber || unitNumber.length > 40) throw new BadRequestException('Flat number is required (maximum 40 characters)');
    if (input.floorNumber !== undefined && input.floorNumber !== null && !Number.isInteger(input.floorNumber)) {
      throw new BadRequestException('Floor number must be a whole number');
    }
    if (input.areaSqft !== undefined && input.areaSqft !== null && (!Number.isFinite(input.areaSqft) || input.areaSqft <= 0)) {
      throw new BadRequestException('Area must be greater than zero');
    }
    try {
      return await this.tenantDb.withSociety(societyId, async (client) => {
        if (input.blockId) {
          const block = await client.query('SELECT id FROM blocks WHERE id = $1 AND society_id = $2', [input.blockId, societyId]);
          if (!block.rowCount) throw new BadRequestException('Selected block does not belong to this society');
        }
        const result = await client.query(
          `INSERT INTO units (society_id, block_id, unit_number, floor_number, area_sqft)
           VALUES ($1,$2,$3,$4,$5)
           RETURNING id AS "unitId", unit_number AS "unitNumber", block_id AS "blockId",
                     floor_number AS "floorNumber", area_sqft AS "areaSqft", status`,
          [societyId, input.blockId ?? null, unitNumber, input.floorNumber ?? null, input.areaSqft ?? null],
        );
        return result.rows[0];
      });
    } catch (error: any) {
      if (error?.code === '23505') throw new ConflictException('This flat number already exists');
      throw error;
    }
  }

  /** Adds many flats in one go. Flats that already exist are skipped, not changed. */
  async createMany(societyId: string, input: unknown) {
    const units = cleanBulkUnits(input);
    return this.tenantDb.withSociety(societyId, async (client) => {
      const result = await client.query(
        `INSERT INTO units (society_id, unit_number, floor_number, area_sqft)
         SELECT $1, x.unit_number, x.floor_number, x.area_sqft
         FROM unnest($2::text[], $3::int[], $4::numeric[]) AS x(unit_number, floor_number, area_sqft)
         ON CONFLICT (society_id, unit_number) DO NOTHING
         RETURNING unit_number AS "unitNumber"`,
        [societyId, units.map((u) => u.unitNumber), units.map((u) => u.floorNumber), units.map((u) => u.areaSqft)],
      );
      const created = new Set(result.rows.map((r: { unitNumber: string }) => r.unitNumber));
      return {
        created: created.size,
        skippedExisting: units.filter((u) => !created.has(u.unitNumber)).map((u) => u.unitNumber),
      };
    });
  }

  /** New number for an existing flat. Everything linked by unit id (members, bills, visitors) follows it. */
  async rename(societyId: string, unitId: string, newNumber: string) {
    const unitNumber = newNumber.trim();
    if (!unitNumber || unitNumber.length > 40) throw new BadRequestException('Flat number is required (maximum 40 characters)');
    try {
      return await this.tenantDb.withSociety(societyId, async (client) => {
        const result = await client.query(
          `UPDATE units SET unit_number=$3 WHERE society_id=$1 AND id=$2
           RETURNING id AS "unitId", unit_number AS "unitNumber", status`,
          [societyId, unitId, unitNumber],
        );
        if (!result.rowCount) throw new NotFoundException('Flat not found');
        return result.rows[0];
      });
    } catch (error: any) {
      if (error?.code === '23505') throw new ConflictException('This flat number already exists');
      throw error;
    }
  }

  async setStatus(societyId: string, unitId: string, status: 'active' | 'inactive') {
    return this.tenantDb.withSociety(societyId, async (client) => {
      if (status === 'inactive') {
        const used = await client.query(
          `SELECT 1 FROM memberships WHERE society_id=$1 AND unit_id=$2 AND status='active' LIMIT 1`,
          [societyId, unitId],
        );
        if (used.rowCount) throw new ConflictException('This flat has active members. Move them to another flat first.');
      }
      const result = await client.query(
        `UPDATE units SET status=$3 WHERE society_id=$1 AND id=$2
         RETURNING id AS "unitId", unit_number AS "unitNumber", status`,
        [societyId, unitId, status],
      );
      if (!result.rowCount) throw new NotFoundException('Flat not found');
      return result.rows[0];
    });
  }

  /**
   * Removes someone who left (tenant moved out, guard quit) — or brings them back. They lose access
   * at once: every request checks for an active membership. The row stays for history.
   */
  async setMemberStatus(societyId: string, actorUserId: string, membershipId: string, status: 'active' | 'inactive') {
    return this.tenantDb.withSociety(societyId, async (client) => {
      const found = await client.query(
        `SELECT m.id, m.user_id AS "userId", m.status, r.code AS role
         FROM memberships m JOIN roles r ON r.id = m.role_id
         WHERE m.society_id = $1 AND m.id = $2 FOR UPDATE OF m`,
        [societyId, membershipId],
      );
      const member = found.rows[0];
      if (!member) throw new NotFoundException('Member not found in this society');
      if (status === 'inactive') {
        if (member.userId === actorUserId) throw new BadRequestException('You cannot remove yourself');
        if (member.role === 'society_admin') {
          const admins = await client.query(
            `SELECT count(*)::int AS n FROM memberships m JOIN roles r ON r.id = m.role_id
             WHERE m.society_id = $1 AND m.status = 'active' AND r.code = 'society_admin'`,
            [societyId],
          );
          if (admins.rows[0].n <= 1) throw new ConflictException('The society must keep at least one Society Admin');
        }
      }
      const result = await client.query(
        `UPDATE memberships SET status = $3 WHERE society_id = $1 AND id = $2
         RETURNING id AS "membershipId", status`,
        [societyId, membershipId, status],
      );
      await writeAudit(client, societyId, actorUserId, status === 'inactive' ? 'member.removed' : 'member.restored', 'membership', membershipId, { role: member.role });
      return result.rows[0];
    });
  }

  async assignMember(societyId: string, membershipId: string, unitId: string | null) {
    return this.tenantDb.withSociety(societyId, async (client) => {
      if (unitId) {
        const unit = await client.query('SELECT id FROM units WHERE society_id=$1 AND id=$2 AND status=\'active\'', [societyId, unitId]);
        if (!unit.rowCount) throw new BadRequestException('Flat is not active in this society');
      }
      const result = await client.query(
        `UPDATE memberships SET unit_id=$3 WHERE society_id=$1 AND id=$2
         RETURNING id AS "membershipId", unit_id AS "unitId"`,
        [societyId, membershipId, unitId],
      );
      if (!result.rowCount) throw new NotFoundException('Member not found in this society');
      return result.rows[0];
    });
  }
}
