import { BadRequestException, ConflictException, ForbiddenException, NotFoundException } from '@nestjs/common';
import { VehiclesService } from './vehicles.service';
import { AmenitiesService } from './amenities.service';
import { OTHER_UNIT_ID, ROW_ID, UNIT_ID, ctx, fakeDb } from '../common/fake-db.spec-helper.spec';

const AMENITY_ID = '723e4567-e89b-42d3-a456-426614174000';

describe('VehiclesService', () => {
  it('adds a vehicle for the resident\'s own flat', async () => {
    const { db, calls } = fakeDb([[/INSERT INTO vehicles/, { rows: [{ vehicleId: ROW_ID, vehicleType: 'car', number: 'GJ01AB1234', parkingSlot: 'P-12' }] }]]);
    const result = await new VehiclesService(db).add(ctx('resident'), { vehicleType: 'car', number: 'gj01ab1234', parkingSlot: 'P-12' });
    expect(result).toMatchObject({ number: 'GJ01AB1234' });
    expect(calls.find((c) => c.sql.includes('INSERT INTO vehicles'))!.params[1]).toBe(UNIT_ID);
  });

  it('refuses a vehicle when the resident has no flat', async () => {
    const { db } = fakeDb();
    await expect(new VehiclesService(db).add(ctx('resident', null), { vehicleType: 'bike', number: 'X' }))
      .rejects.toBeInstanceOf(BadRequestException);
  });

  it('reports a duplicate number clearly', async () => {
    const { db } = fakeDb([[/INSERT INTO vehicles/, () => { throw { code: '23505' }; }]]);
    await expect(new VehiclesService(db).add(ctx('resident'), { vehicleType: 'car', number: 'GJ01AB1234' }))
      .rejects.toBeInstanceOf(ConflictException);
  });
});

describe('AmenitiesService.book', () => {
  const tomorrow = new Date(Date.now() + 86400000).toISOString().slice(0, 10);

  it('books a free slot', async () => {
    const { db, calls } = fakeDb([
      [/FROM amenities WHERE/, { rows: [{ name: 'Clubhouse', isActive: true }] }],
      [/amenity_id = \$2 AND booking_date/, { rows: [] }],
      [/INSERT INTO amenity_bookings/, { rows: [{ bookingId: ROW_ID, bookingDate: tomorrow, slot: 'morning' }] }],
    ]);
    const result = await new AmenitiesService(db).book(ctx('resident'), { amenityId: AMENITY_ID, bookingDate: tomorrow, slot: 'morning' });
    expect(result).toMatchObject({ slot: 'morning' });
    expect(calls.some((c) => c.sql.includes('INSERT INTO amenity_bookings'))).toBe(true);
  });

  it('refuses a slot that clashes with an existing booking', async () => {
    const { db, calls } = fakeDb([
      [/FROM amenities WHERE/, { rows: [{ name: 'Clubhouse', isActive: true }] }],
      [/amenity_id = \$2 AND booking_date/, { rows: [{ '?column?': 1 }] }],
    ]);
    await expect(new AmenitiesService(db).book(ctx('resident'), { amenityId: AMENITY_ID, bookingDate: tomorrow, slot: 'full_day' }))
      .rejects.toBeInstanceOf(ConflictException);
    expect(calls.some((c) => c.sql.includes('INSERT INTO amenity_bookings'))).toBe(false);
  });

  it('refuses a past date', async () => {
    const { db } = fakeDb();
    await expect(new AmenitiesService(db).book(ctx('resident'), { amenityId: AMENITY_ID, bookingDate: '2020-01-01', slot: 'morning' }))
      .rejects.toBeInstanceOf(BadRequestException);
  });

  it('needs a flat', async () => {
    const { db } = fakeDb();
    await expect(new AmenitiesService(db).book(ctx('resident', null), { amenityId: AMENITY_ID, bookingDate: tomorrow, slot: 'morning' }))
      .rejects.toBeInstanceOf(BadRequestException);
  });
});

describe('AmenitiesService admin guard', () => {
  it('lets only a Society Admin add an amenity', async () => {
    const { db } = fakeDb();
    await expect(new AmenitiesService(db).createAmenity(ctx('committee_member', null), { name: 'Hall' }))
      .rejects.toBeInstanceOf(ForbiddenException);
  });
});

describe('RemindersService', () => {
  const { RemindersService } = jest.requireActual('./reminders.service');

  it('keeps reminders to the office', async () => {
    const { db } = fakeDb();
    await expect(new RemindersService(db).list(ctx('resident'))).rejects.toBeInstanceOf(ForbiddenException);
  });

  it('rejects a silly repeat interval', async () => {
    const { db } = fakeDb();
    await expect(new RemindersService(db).create(ctx('society_admin', null), { title: 'Lift service', intervalDays: 0, nextDue: '2027-01-01' }))
      .rejects.toBeInstanceOf(BadRequestException);
  });

  it('rolls the next due date forward by the interval when marked done', async () => {
    const { db, calls } = fakeDb([[/UPDATE maintenance_reminders\s+SET last_done/, { rows: [{ reminderId: ROW_ID, nextDue: '2027-04-01', lastDone: '2027-01-01' }] }]]);
    await new RemindersService(db).markDone(ctx('committee_member', null), ROW_ID);
    expect(calls.find((c) => c.sql.includes('SET last_done'))!.sql).toContain('current_date + interval_days');
  });
});

describe('PollsService', () => {
  const { PollsService } = jest.requireActual('./polls.service');
  const POLL = '823e4567-e89b-42d3-a456-426614174000';
  const OPT = '923e4567-e89b-42d3-a456-426614174000';

  it('needs at least two options', async () => {
    const { db } = fakeDb();
    await expect(new PollsService(db).create(ctx('society_admin', null), { question: 'Repaint?', options: ['Yes'] }))
      .rejects.toBeInstanceOf(BadRequestException);
  });

  it('stops a flat voting twice', async () => {
    const { db } = fakeDb([
      [/FROM polls WHERE/, { rows: [{ isClosed: false }] }],
      [/FROM poll_options WHERE/, { rows: [{ '?column?': 1 }] }],
      [/INSERT INTO poll_votes/, () => { throw { code: '23505' }; }],
    ]);
    await expect(new PollsService(db).vote(ctx('resident'), POLL, { optionId: OPT })).rejects.toBeInstanceOf(ConflictException);
  });

  it('refuses a vote on a closed poll', async () => {
    const { db } = fakeDb([[/FROM polls WHERE/, { rows: [{ isClosed: true }] }]]);
    await expect(new PollsService(db).vote(ctx('resident'), POLL, { optionId: OPT })).rejects.toBeInstanceOf(ConflictException);
  });
});
