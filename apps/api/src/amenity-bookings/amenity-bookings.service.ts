import { BadRequestException, ConflictException, Injectable, NotFoundException } from '@nestjs/common';
import { TenantDatabaseService } from '../database/tenant-database.service';
import { writeAudit } from '../common/audit';
import { TenantContext, assertUuid, isoDate, requireRole, requiredText } from '../common/tenant-request';

@Injectable()
export class AmenityBookingsService {
  constructor(private readonly db: TenantDatabaseService) {}
  async list(ctx: TenantContext) {
    return this.db.withSociety(ctx.societyId, async client => {
      const result = await client.query(
        `SELECT id AS "bookingId", amenity_name AS "amenityName", booking_date AS "bookingDate",
          purpose, flat_number AS "flatNumber", resident_name AS "residentName", status,
          created_at AS "createdAt"
         FROM amenity_bookings WHERE society_id=$1
         ORDER BY booking_date DESC, created_at DESC LIMIT 200`,
        [ctx.societyId],
      );
      return { items: result.rows };
    });
  }
  async create(ctx: TenantContext, body: Record<string, unknown>) {
    const amenityName = requiredText(body.amenityName, 'Amenity name', 120);
    const bookingDate = isoDate(body.bookingDate, 'bookingDate');
    if (bookingDate < new Date().toISOString().slice(0, 10)) throw new BadRequestException('Booking date cannot be in the past');
    const purpose = requiredText(body.purpose, 'Purpose', 1000);
    const flatNumber = requiredText(body.flatNumber ?? ctx.membership.unitNumber, 'Flat number', 40);
    const residentName = requiredText(body.residentName ?? ctx.membership.name, 'Resident name', 160);
    if (ctx.membership.role === 'guard') throw new BadRequestException('Guards cannot book amenities');
    return this.db.withSociety(ctx.societyId, async client => {
      const result = await client.query(
        `INSERT INTO amenity_bookings(society_id,amenity_name,booking_date,purpose,flat_number,resident_name,created_by)
         VALUES($1,$2,$3,$4,$5,$6,$7)
         RETURNING id AS "bookingId",amenity_name AS "amenityName",booking_date AS "bookingDate",
           purpose,flat_number AS "flatNumber",resident_name AS "residentName",status,created_at AS "createdAt"`,
        [ctx.societyId, amenityName, bookingDate, purpose, flatNumber, residentName, ctx.membership.userId],
      );
      await writeAudit(client, ctx.societyId, ctx.membership.userId, 'amenity_booking.created', 'amenity_booking', result.rows[0].bookingId, { amenityName, bookingDate });
      return result.rows[0];
    });
  }
  async review(ctx: TenantContext, id: string, status: 'APPROVED' | 'REJECTED') {
    requireRole(ctx, ['society_admin'], 'Only the Society Admin can review amenity bookings');
    assertUuid(id, 'bookingId');
    return this.db.withSociety(ctx.societyId, async client => {
      try {
        const result = await client.query(
          `UPDATE amenity_bookings SET status=$3, reviewed_by=$4, reviewed_at=now()
           WHERE society_id=$1 AND id=$2 AND status='PENDING'
           RETURNING id AS "bookingId",amenity_name AS "amenityName",booking_date AS "bookingDate",
             purpose,flat_number AS "flatNumber",resident_name AS "residentName",status`,
          [ctx.societyId, id, status, ctx.membership.userId],
        );
        if (!result.rowCount) {
          const exists = await client.query('SELECT id,status FROM amenity_bookings WHERE society_id=$1 AND id=$2', [ctx.societyId, id]);
          if (!exists.rowCount) throw new NotFoundException('Booking not found');
          throw new BadRequestException('Only pending bookings can be reviewed');
        }
        await writeAudit(client, ctx.societyId, ctx.membership.userId, `amenity_booking.${status.toLowerCase()}`, 'amenity_booking', id);
        return result.rows[0];
      } catch (error) {
        if ((error as { code?: string }).code === '23505') throw new ConflictException('This amenity is already approved for that date');
        throw error;
      }
    });
  }
}
