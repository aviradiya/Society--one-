import { BadRequestException, Injectable, Logger, ServiceUnavailableException } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { getApp, getApps, initializeApp } from 'firebase-admin/app';
import { getStorage } from 'firebase-admin/storage';

export interface UploadedPhoto {
  buffer: Buffer;
  mimetype: string;
  size: number;
}

export const MAX_PHOTO_BYTES = 3 * 1024 * 1024;

/** Checks the real file bytes, not just the declared type. */
export function detectImageType(buffer: Buffer): 'image/jpeg' | 'image/png' | 'image/webp' | null {
  if (buffer.length >= 3 && buffer[0] === 0xff && buffer[1] === 0xd8 && buffer[2] === 0xff) return 'image/jpeg';
  if (buffer.length >= 8 && buffer.subarray(0, 8).equals(Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]))) return 'image/png';
  if (buffer.length >= 12 && buffer.toString('ascii', 0, 4) === 'RIFF' && buffer.toString('ascii', 8, 12) === 'WEBP') return 'image/webp';
  return null;
}

export function validatePhoto(photo: UploadedPhoto | undefined) {
  if (!photo) return null;
  if (!photo.buffer?.length) throw new BadRequestException('Photo is empty');
  if (photo.size > MAX_PHOTO_BYTES || photo.buffer.length > MAX_PHOTO_BYTES) throw new BadRequestException('Photo must be smaller than 3 MB');
  const type = detectImageType(photo.buffer);
  if (!type) throw new BadRequestException('Photo must be a JPG, PNG or WEBP image');
  return type;
}

export interface PhotoStore {
  save(key: string, data: Buffer, contentType: string): Promise<void>;
  read(key: string): Promise<{ data: Buffer; contentType: string }>;
  remove(key: string): Promise<void>;
}

/**
 * Visitor photos live in a PRIVATE Firebase Storage bucket. The server uses its service
 * account; phones never get direct bucket access. Photos are served only through the API
 * after checking that the viewer belongs to that flat, the gate team, or the office.
 */
@Injectable()
export class PhotoStorageService implements PhotoStore {
  private readonly logger = new Logger(PhotoStorageService.name);
  private override: PhotoStore | null = null;

  constructor(private readonly config: ConfigService) {}

  /** For tests. */
  useStore(store: PhotoStore) {
    this.override = store;
  }

  get enabled() {
    return Boolean(this.override || this.config.get<string>('FIREBASE_STORAGE_BUCKET'));
  }

  private bucket() {
    const bucketName = this.config.get<string>('FIREBASE_STORAGE_BUCKET');
    if (!bucketName) throw new ServiceUnavailableException('Photo storage is not set up');
    const projectId = this.config.get<string>('FIREBASE_PROJECT_ID');
    const app = getApps().length ? getApp() : initializeApp(projectId ? { projectId } : undefined);
    return getStorage(app).bucket(bucketName);
  }

  async save(key: string, data: Buffer, contentType: string) {
    if (this.override) return this.override.save(key, data, contentType);
    await this.bucket().file(key).save(data, { contentType, resumable: false, metadata: { cacheControl: 'private, max-age=0' } });
  }

  async read(key: string) {
    if (this.override) return this.override.read(key);
    const file = this.bucket().file(key);
    const [[data], [meta]] = await Promise.all([file.download(), file.getMetadata()]);
    return { data, contentType: String(meta.contentType ?? 'image/jpeg') };
  }

  async remove(key: string) {
    if (this.override) return this.override.remove(key);
    try {
      await this.bucket().file(key).delete({ ignoreNotFound: true });
    } catch (error) {
      this.logger.warn(`Could not delete orphan photo ${key}: ${error instanceof Error ? error.message : error}`);
    }
  }
}
