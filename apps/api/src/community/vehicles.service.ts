import { BadRequestException, ConflictException, Injectable, NotFoundException } from '@nestjs/common';
import { TenantDatabaseService } from '../database/tenant-database.service';
import { writeAudit } from '../common/audit';
import { TenantContext, assertUuid, isManagement, oneOf, optionalText, requiredText } from '../common/tenant-request';

export const VEHICLE_TYPES = ['car', 'bike', 'other'] as const;

const COLUMNS = `v.id AS "vehicleId", v.unit_id AS "unitId", u.unit_number AS "unitNumber",
  v.vehicle_type AS "vehicleType", v.number, v.parking_slot AS "parkingSlot", v.created_at AS "createdAt"`;

@Injectable()
export class VehiclesService {
  constructor(private readonly tenantDb: TenantDatabaseService) {}

  /** The office sees every vehicle; a resident sees only their own flat's. */
  async list(ctx: TenantContext, query: { search?: string }) {
    const office = isManagement(ctx);
    const search = (query.search ?? '').trim();
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const result = await client.query(
        `SELECT ${COLUMNS}
         FROM vehicles v JOIN units u ON u.society_id = v.society_id AND u.id = v.unit_id
         WHERE v.society_id = $1
           AND ($2::boolean OR v.unit_id = $3)
           AND ($4 = '' OR upper(v.number) LIKE '%' || upper($4) || '%' OR u.unit_number ILIKE '%' || $4 || '%')
         ORDER BY u.unit_number, v.vehicle_type
         LIMIT 500`,
        [ctx.societyId, office, ctx.membership.unitId, search],
      );
      return { items: result.rows };
    });
  }

  async add(ctx: TenantContext, body: Record<string, unknown>) {
    const vehicleType = oneOf(body.vehicleType, VEHICLE_TYPES, 'vehicleType');
    const number = requiredText(body.number, 'Vehicle number', 20).toUpperCase().replace(/\s+/g, ' ');
    const parkingSlot = optionalText(body.parkingSlot, 'Parking slot', 30);
    // The office can add for any flat; a resident only for their own.
    const unitId = isManagement(ctx) ? assertUuid(body.unitId, 'unitId') : ctx.membership.unitId;
    if (!unitId) throw new BadRequestException('Link your flat first, then add a vehicle');
    try {
      return await this.tenantDb.withSociety(ctx.societyId, async (client) => {
        if (isManagement(ctx)) {
          const unit = await client.query(`SELECT 1 FROM units WHERE society_id = $1 AND id = $2 AND status = 'active'`, [ctx.societyId, unitId]);
          if (!unit.rowCount) throw new BadRequestException('Flat not found');
        }
        const result = await client.query(
          `INSERT INTO vehicles (society_id, unit_id, vehicle_type, number, parking_slot, created_by)
           VALUES ($1,$2,$3,$4,$5,$6)
           RETURNING id AS "vehicleId", vehicle_type AS "vehicleType", number, parking_slot AS "parkingSlot"`,
          [ctx.societyId, unitId, vehicleType, number, parkingSlot, ctx.membership.userId],
        );
        await writeAudit(client, ctx.societyId, ctx.membership.userId, 'vehicle.added', 'vehicle', result.rows[0].vehicleId, { number });
        return result.rows[0];
      });
    } catch (error: any) {
      if (error?.code === '23505') throw new ConflictException('This vehicle number is already added');
      throw error;
    }
  }

  async remove(ctx: TenantContext, vehicleId: string) {
    assertUuid(vehicleId, 'vehicleId');
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      // A resident can only remove their own flat's vehicle; the office any.
      const result = await client.query(
        `DELETE FROM vehicles WHERE society_id = $1 AND id = $2 AND ($3::boolean OR unit_id = $4)
         RETURNING id AS "vehicleId"`,
        [ctx.societyId, vehicleId, isManagement(ctx), ctx.membership.unitId],
      );
      if (!result.rowCount) throw new NotFoundException('Vehicle not found');
      await writeAudit(client, ctx.societyId, ctx.membership.userId, 'vehicle.removed', 'vehicle', vehicleId);
      return { removed: true };
    });
  }
}
