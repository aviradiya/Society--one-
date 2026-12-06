import { BadRequestException, ConflictException, Injectable, NotFoundException, Optional } from '@nestjs/common';
import { NotificationsService } from '../notifications/notifications.service';
import { TenantDatabaseService } from '../database/tenant-database.service';
import { writeAudit } from '../common/audit';
import {
  TenantContext, assertUuid, isManagement, isoDate, oneOf, optionalText, requireRole, requiredText,
} from '../common/tenant-request';

const ADMIN_ONLY = ['society_admin'] as const;

export const BOOKING_SLOTS = ['morning', 'afternoon', 'evening', 'full_day'] as const;
const SLOT_LABELS: Record<string, string> = {
  morning: 'Morning', afternoon: 'Afternoon', evening: 'Evening', full_day: 'Full day',
};

@Injectable()
export class AmenitiesService {
  constructor(
    private readonly tenantDb: TenantDatabaseService,
    @Optional() private readonly notifications?: NotificationsService,
  ) {}

  /** Facilities people can book. The office also sees switched-off ones. */
  async listAmenities(ctx: TenantContext) {
    const office = isManagement(ctx);
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const result = await client.query(
        `SELECT id AS "amenityId", name, description, is_active AS "isActive"
         FROM amenities WHERE society_id = $1 AND ($2::boolean OR is_active = true)
         ORDER BY is_active DESC, name`,
        [ctx.societyId, office],
      );
      return { items: result.rows };
    });
  }

  async createAmenity(ctx: TenantContext, body: Record<string, unknown>) {
    requireRole(ctx, ADMIN_ONLY, 'Only a Society Admin can add amenities');
    const name = requiredText(body.name, 'Name', 80);
    const description = optionalText(body.description, 'Description', 300);
    try {
      return await this.tenantDb.withSociety(ctx.societyId, async (client) => {
        const result = await client.query(
          `INSERT INTO amenities (society_id, name, description, created_by) VALUES ($1,$2,$3,$4)
           RETURNING id AS "amenityId", name, description, is_active AS "isActive"`,
          [ctx.societyId, name, description, ctx.membership.userId],
        );
        await writeAudit(client, ctx.societyId, ctx.membership.userId, 'amenity.created', 'amenity', result.rows[0].amenityId, {});
        return result.rows[0];
      });
    } catch (error: any) {
      if (error?.code === '23505') throw new ConflictException('An amenity with this name already exists');
      throw error;
    }
  }

  async setAmenityActive(ctx: TenantContext, amenityId: string, body: Record<string, unknown>) {
    requireRole(ctx, ADMIN_ONLY, 'Only a Society Admin can change amenities');
    assertUuid(amenityId, 'amenityId');
    if (typeof body.isActive !== 'boolean') throw new BadRequestException('isActive must be true or false');
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const result = await client.query(
        `UPDATE amenities SET is_active = $3 WHERE society_id = $1 AND id = $2 RETURNING id AS "amenityId", is_active AS "isActive"`,
        [ctx.societyId, amenityId, body.isActive],
      );
      if (!result.rowCount) throw new NotFoundException('Amenity not found');
      return result.rows[0];
    });
  }

  /** Bookings for one amenity from today on, so people see which dates/slots are taken. */
  async listBookings(ctx: TenantContext, query: { amenityId?: string }) {
    const amenityId = assertUuid(query.amenityId, 'amenityId');
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const result = await client.query(
        `SELECT b.id AS "bookingId", b.booking_date AS "bookingDate", b.slot, b.note,
                b.unit_id AS "unitId", u.unit_number AS "unitNumber", b.booked_by AS "bookedBy",
                (b.booked_by = $3) AS "mine"
         FROM amenity_bookings b JOIN units u ON u.society_id = b.society_id AND u.id = b.unit_id
         WHERE b.society_id = $1 AND b.amenity_id = $2 AND b.status = 'booked' AND b.booking_date >= current_date
         ORDER BY b.booking_date, b.slot
         LIMIT 500`,
        [ctx.societyId, amenityId, ctx.membership.userId],
      );
      return { items: result.rows };
    });
  }

  async book(ctx: TenantContext, body: Record<string, unknown>) {
    const amenityId = assertUuid(body.amenityId, 'amenityId');
    const date = isoDate(body.bookingDate, 'bookingDate');
    const slot = oneOf(body.slot, BOOKING_SLOTS, 'slot');
    const note = optionalText(body.note, 'Note', 300);
    const unitId = ctx.membership.unitId;
    if (!unitId) throw new BadRequestException('Link your flat first, then book');
    if (date < new Date().toISOString().slice(0, 10)) throw new BadRequestException('Choose today or a later date');

    const booked = await this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const amenity = await client.query(
        `SELECT name, is_active AS "isActive" FROM amenities WHERE society_id = $1 AND id = $2`,
        [ctx.societyId, amenityId],
      );
      if (!amenity.rowCount) throw new NotFoundException('Amenity not found');
      if (!amenity.rows[0].isActive) throw new ConflictException('This amenity is not open for booking');
      // full_day clashes with any slot that day, and any slot clashes with a full_day booking.
      const clash = await client.query(
        `SELECT 1 FROM amenity_bookings
         WHERE society_id = $1 AND amenity_id = $2 AND booking_date = $3 AND status = 'booked'
           AND (slot = $4 OR slot = 'full_day' OR $4 = 'full_day')
         LIMIT 1`,
        [ctx.societyId, amenityId, date, slot],
      );
      if (clash.rowCount) throw new ConflictException('That date and slot is already booked');
      const result = await client.query(
        `INSERT INTO amenity_bookings (society_id, amenity_id, unit_id, booked_by, booking_date, slot, note)
         VALUES ($1,$2,$3,$4,$5,$6,$7)
         RETURNING id AS "bookingId", booking_date AS "bookingDate", slot`,
        [ctx.societyId, amenityId, unitId, ctx.membership.userId, date, slot, note],
      );
      await writeAudit(client, ctx.societyId, ctx.membership.userId, 'amenity.booked', 'amenity_booking', result.rows[0].bookingId, { amenityId, date, slot });
      return { ...result.rows[0], amenityName: amenity.rows[0].name as string };
    });
    // Let the office know a facility was booked.
    void this.notifications?.notify(ctx.societyId, { kind: 'roles', roles: ['society_admin', 'committee_member'] }, {
      title: 'Amenity booked', body: `${booked.amenityName} · ${date} · ${SLOT_LABELS[slot]}`, data: { type: 'amenity' },
    }, ctx.membership.userId);
    return booked;
  }

  async cancel(ctx: TenantContext, bookingId: string) {
    assertUuid(bookingId, 'bookingId');
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      // A resident cancels only their own booking; the office any.
      const result = await client.query(
        `UPDATE amenity_bookings SET status = 'cancelled'
         WHERE society_id = $1 AND id = $2 AND status = 'booked' AND ($3::boolean OR booked_by = $4)
         RETURNING id AS "bookingId"`,
        [ctx.societyId, bookingId, isManagement(ctx), ctx.membership.userId],
      );
      if (!result.rowCount) throw new NotFoundException('Booking not found or already cancelled');
      await writeAudit(client, ctx.societyId, ctx.membership.userId, 'amenity.cancelled', 'amenity_booking', bookingId);
      return { cancelled: true };
    });
  }
}
