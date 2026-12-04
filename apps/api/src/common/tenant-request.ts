import { BadRequestException, ForbiddenException } from '@nestjs/common';
import { Request } from 'express';
import { DecodedIdToken } from 'firebase-admin/auth';

export type RoleCode = 'company_admin' | 'society_admin' | 'committee_member' | 'resident' | 'guard';

export interface Membership {
  userId: string;
  role: string;
  unitId: string | null;
}

/** Request after FirebaseAuthGuard + SocietyMembershipGuard have both passed. */
export interface TenantRequest extends Request {
  firebaseUser?: DecodedIdToken;
  societyId?: string;
  membership?: Membership;
}

export interface TenantContext {
  societyId: string;
  membership: Membership;
}

export const MANAGEMENT_ROLES: readonly RoleCode[] = ['society_admin', 'committee_member'];

/** Reads the verified tenant context set by SocietyMembershipGuard. Never trusts client input. */
export function tenantContext(req: TenantRequest): TenantContext {
  if (!req.societyId || !req.membership) throw new ForbiddenException('Society membership is required');
  return { societyId: req.societyId, membership: req.membership };
}

export function requireRole(ctx: TenantContext, roles: readonly string[], message = 'You do not have permission for this action') {
  if (!roles.includes(ctx.membership.role)) throw new ForbiddenException(message);
}

export function isManagement(ctx: TenantContext) {
  return MANAGEMENT_ROLES.includes(ctx.membership.role as RoleCode);
}

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

export function assertUuid(value: unknown, field: string): string {
  if (typeof value !== 'string' || !UUID_RE.test(value)) throw new BadRequestException(`${field} must be a valid ID`);
  return value;
}

export function optionalUuid(value: unknown, field: string): string | null {
  if (value === undefined || value === null || value === '') return null;
  return assertUuid(value, field);
}

export function requiredText(value: unknown, field: string, max: number): string {
  if (typeof value !== 'string' || !value.trim()) throw new BadRequestException(`${field} is required`);
  const text = value.trim();
  if (text.length > max) throw new BadRequestException(`${field} must be at most ${max} characters`);
  return text;
}

export function optionalText(value: unknown, field: string, max: number): string | null {
  if (value === undefined || value === null) return null;
  if (typeof value !== 'string') throw new BadRequestException(`${field} must be text`);
  const text = value.trim();
  if (!text) return null;
  if (text.length > max) throw new BadRequestException(`${field} must be at most ${max} characters`);
  return text;
}

export function oneOf<T extends string>(value: unknown, allowed: readonly T[], field: string, fallback?: T): T {
  if ((value === undefined || value === null || value === '') && fallback !== undefined) return fallback;
  if (typeof value !== 'string' || !allowed.includes(value as T)) {
    throw new BadRequestException(`${field} must be one of: ${allowed.join(', ')}`);
  }
  return value as T;
}

/** Money is always integer paise. */
export function positivePaise(value: unknown, field: string): number {
  if (typeof value !== 'number' || !Number.isSafeInteger(value) || value <= 0) {
    throw new BadRequestException(`${field} must be a whole number of paise greater than zero`);
  }
  return value;
}

export function nonNegativePaise(value: unknown, field: string): number {
  if (typeof value !== 'number' || !Number.isSafeInteger(value) || value < 0) {
    throw new BadRequestException(`${field} must be a whole number of paise (zero or more)`);
  }
  return value;
}

const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;

export function isoDate(value: unknown, field: string): string {
  if (typeof value !== 'string' || !DATE_RE.test(value) || Number.isNaN(Date.parse(`${value}T00:00:00Z`))) {
    throw new BadRequestException(`${field} must be a date in YYYY-MM-DD format`);
  }
  const roundTrip = new Date(`${value}T00:00:00Z`).toISOString().slice(0, 10);
  if (roundTrip !== value) throw new BadRequestException(`${field} is not a real calendar date`);
  return value;
}

export function optionalIsoDate(value: unknown, field: string): string | null {
  if (value === undefined || value === null || value === '') return null;
  return isoDate(value, field);
}

export function optionalTimestamp(value: unknown, field: string): Date | null {
  if (value === undefined || value === null || value === '') return null;
  if (typeof value !== 'string' || Number.isNaN(Date.parse(value))) throw new BadRequestException(`${field} must be a date and time`);
  return new Date(value);
}

export function pagination(page?: string, pageSize?: string, defaultSize = 25) {
  const p = Number(page ?? 1);
  const s = Number(pageSize ?? defaultSize);
  const safePage = Number.isInteger(p) && p > 0 ? Math.min(p, 100000) : 1;
  const safeSize = Number.isInteger(s) && s > 0 ? Math.min(s, 100) : defaultSize;
  return { page: safePage, pageSize: safeSize, offset: (safePage - 1) * safeSize };
}
