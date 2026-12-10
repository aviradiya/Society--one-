import { BadRequestException, ConflictException, ForbiddenException, Injectable, NotFoundException } from '@nestjs/common';
import { TenantDatabaseService } from '../database/tenant-database.service';

type Context = { societyId: string; membership: { userId: string; role: string; unitId: string | null } };

@Injectable()
export class VehiclesService {
  constructor(private readonly tenantDb: TenantDatabaseService) {}

  async list(ctx: Context, search?: string) {
    const term = search?.trim().slice(0, 80) || null;
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const result = await client.query(
        `SELECT v.id AS "id", v.vehicle_number AS "vehicleNumber", v.vehicle_type AS "vehicleType",
                v.owner_name AS "ownerName", v.phone_number AS "phoneNumber",
                u.unit_number AS "flatNumber", v.unit_id AS "unitId", v.created_at AS "createdAt"
         FROM vehicles v
         JOIN units u ON u.id = v.unit_id AND u.society_id = v.society_id
         WHERE v.society_id = $1
           AND ($2::text IS NULL OR v.vehicle_number ILIKE '%' || $2 || '%'
                OR u.unit_number ILIKE '%' || $2 || '%' OR v.owner_name ILIKE '%' || $2 || '%')
         ORDER BY u.unit_number ASC, v.vehicle_number ASC
         LIMIT 500`,
        [ctx.societyId, term],
      );
      return { items: result.rows };
    });
  }

  async create(ctx: Context, input: Record<string, unknown>) {
    const vehicleNumber = String(input.vehicleNumber ?? '').toUpperCase().replace(/[^A-Z0-9]/g, '');
    const vehicleType = String(input.vehicleType ?? '').toUpperCase();
    const ownerName = String(input.ownerName ?? '').trim();
    const phoneNumber = String(input.phoneNumber ?? '').trim();
    const unitId = ctx.membership.role === 'society_admin' ? String(input.unitId ?? '') : (ctx.membership.unitId ?? '');
    // Accept both current registrations (e.g. GJ05AB1234) and legacy Gujarat-style numbers without a letter series (e.g. GJ058565).
    if (!/^[A-Z]{2}[0-9]{1,2}(?:[A-Z]{1,3})?[0-9]{1,4}$/.test(vehicleNumber)) {
      throw new BadRequestException('Enter a valid vehicle registration number');
    }
    if (!['CAR', 'BIKE', 'EV'].includes(vehicleType)) throw new BadRequestException('Vehicle type must be CAR, BIKE or EV');
    if (!ownerName || ownerName.length > 160) throw new BadRequestException('Owner name is required');
    if (!/^\+?[0-9]{10,15}$/.test(phoneNumber.replace(/[\s-]/g, ''))) throw new BadRequestException('Enter a valid phone number');
    if (!unitId) throw new BadRequestException('A flat must be selected before adding a vehicle');
    if (!['resident', 'society_admin'].includes(ctx.membership.role)) throw new ForbiddenException('Only residents and Society Admin can add vehicles');

    try {
      return await this.tenantDb.withSociety(ctx.societyId, async (client) => {
        const unit = await client.query(
          "SELECT id, unit_number AS \"flatNumber\" FROM units WHERE society_id=$1 AND id=$2 AND status='active'",
          [ctx.societyId, unitId],
        );
        if (!unit.rowCount) throw new BadRequestException('Selected flat is not active in this society');
        if (ctx.membership.role !== 'society_admin' && unitId !== ctx.membership.unitId) {
          throw new ForbiddenException('Residents can add vehicles only for their own flat');
        }
        const result = await client.query(
          `INSERT INTO vehicles (society_id, unit_id, vehicle_number, vehicle_type, owner_name, phone_number, created_by)
           VALUES ($1,$2,$3,$4,$5,$6,$7)
           RETURNING id, vehicle_number AS "vehicleNumber", vehicle_type AS "vehicleType",
                     owner_name AS "ownerName", phone_number AS "phoneNumber",
                     unit_id AS "unitId", created_at AS "createdAt"`,
          [ctx.societyId, unitId, vehicleNumber, vehicleType, ownerName, phoneNumber.replace(/[\s-]/g, ''), ctx.membership.userId],
        );
        return { ...result.rows[0], flatNumber: unit.rows[0].flatNumber };
      });
    } catch (error: any) {
      if (error?.code === '23505') throw new ConflictException('This vehicle number is already registered in this society');
      throw error;
    }
  }

  async remove(ctx: Context, id: string) {
    if (!/^[0-9a-f-]{36}$/i.test(id)) throw new BadRequestException('Invalid vehicle ID');
    if (!['resident', 'society_admin'].includes(ctx.membership.role)) throw new ForbiddenException('You cannot delete vehicles');
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const result = await client.query(
        `DELETE FROM vehicles
         WHERE society_id=$1 AND id=$2 AND ($3::text='society_admin' OR unit_id=$4::uuid)
         RETURNING id`,
        [ctx.societyId, id, ctx.membership.role, ctx.membership.unitId],
      );
      if (!result.rowCount) {
        const exists = await client.query('SELECT id FROM vehicles WHERE society_id=$1 AND id=$2', [ctx.societyId, id]);
        if (!exists.rowCount) throw new NotFoundException('Vehicle not found');
        throw new ForbiddenException('Residents can delete only vehicles belonging to their own flat');
      }
      return { success: true, id };
    });
  }
}
