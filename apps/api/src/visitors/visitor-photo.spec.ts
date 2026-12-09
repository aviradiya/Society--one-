import { BadRequestException, NotFoundException } from '@nestjs/common';
import { VisitorsService } from './visitors.service';
import { PhotoStorageService, PhotoStore, detectImageType } from './photo-storage.service';
import { OTHER_UNIT_ID, ROW_ID, SOCIETY_ID, UNIT_ID, ctx, fakeDb } from '../common/fake-db.spec-helper.spec';

const JPEG = Buffer.concat([Buffer.from([0xff, 0xd8, 0xff, 0xe0]), Buffer.alloc(100)]);
const photo = (buffer = JPEG) => ({ buffer, mimetype: 'image/jpeg', size: buffer.length });

function setup(responders: any[] = []) {
  const fake = fakeDb(responders);
  const store: PhotoStore & { saved: Map<string, Buffer> } = {
    saved: new Map(),
    save: jest.fn(async function (this: any, key: string, data: Buffer) { store.saved.set(key, data); }),
    read: jest.fn(async (key: string) => ({ data: store.saved.get(key) ?? JPEG, contentType: 'image/jpeg' })),
    remove: jest.fn(async (key: string) => { store.saved.delete(key); }),
  };
  const photos = new PhotoStorageService({ get: () => undefined } as any);
  photos.useStore(store);
  return { ...fake, store, service: new VisitorsService(fake.db, undefined, photos) };
}

const entry = { visitorName: 'Ravi', unitId: UNIT_ID, phone: '+919876543210', purpose: 'Plumber', visitorType: 'service' };

describe('visitor photos', () => {
  it('recognises real image bytes only', () => {
    expect(detectImageType(JPEG)).toBe('image/jpeg');
    expect(detectImageType(Buffer.from('%PDF-1.4 not an image'))).toBeNull();
  });

  it('stores the gate photo privately under the society and links it to the visitor', async () => {
    const { service, calls, store } = setup([
      [/SELECT unit_number AS "unitNumber" FROM units/, { rows: [{ unitNumber: 'A-101' }] }],
      [/INSERT INTO visitors/, { rows: [{ visitorId: ROW_ID, approvalStatus: 'pending' }] }],
    ]);
    const result = await service.recordEntry(ctx('guard', null), entry, photo());
    expect(result.photoSaved).toBe(true);
    const [key] = [...store.saved.keys()];
    expect(key).toMatch(new RegExp(`^societies/${SOCIETY_ID}/visitors/[0-9a-f-]{36}\\.jpeg$`));
    const insert = calls.find((c) => c.sql.includes('INSERT INTO visitors'))!;
    expect(insert.params[7]).toBe(key);
    expect(calls.some((c) => c.sql.includes('INSERT INTO file_metadata'))).toBe(true);
  });

  it('rejects a file that is not an image', async () => {
    const { service } = setup();
    await expect(service.recordEntry(ctx('guard', null), entry, photo(Buffer.from('<script>alert(1)</script>'))))
      .rejects.toBeInstanceOf(BadRequestException);
  });

  it('deletes the uploaded photo if saving the visitor fails', async () => {
    const { service, store } = setup([[/SELECT 1 FROM units/, { rows: [] }]]);
    await expect(service.recordEntry(ctx('guard', null), entry, photo())).rejects.toBeInstanceOf(BadRequestException);
    expect(store.remove).toHaveBeenCalled();
    expect(store.saved.size).toBe(0);
  });

  it('shows the photo to the visitor\'s flat', async () => {
    const { service } = setup([[/photo_object_key AS "photoKey"/, { rows: [{ unitId: UNIT_ID, photoKey: 'k' }] }]]);
    const result = await service.photo(ctx('resident'), ROW_ID);
    expect(result.contentType).toBe('image/jpeg');
  });

  it('hides the photo from other flats', async () => {
    const { service } = setup([[/photo_object_key AS "photoKey"/, { rows: [{ unitId: OTHER_UNIT_ID, photoKey: 'k' }] }]]);
    await expect(service.photo(ctx('resident'), ROW_ID)).rejects.toBeInstanceOf(NotFoundException);
  });
});
