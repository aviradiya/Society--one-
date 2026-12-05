import { ArgumentsHost, Catch, ExceptionFilter, HttpException, HttpStatus, Logger } from '@nestjs/common';

/** Friendly messages for known unique constraints, so people see why instead of "Internal server error". */
const CONSTRAINT_MESSAGES: Record<string, string> = {
  uq_society_invitation_active_phone_role: 'A pending invitation already exists for this phone number and role. Cancel it first, then invite again.',
  users_phone_e164_key: 'This mobile number is already linked to another login. Please contact the society office.',
  units_society_id_unit_number_key: 'This flat number already exists.',
};

/**
 * Database errors that are the caller's fault (duplicate, bad id, missing related record, invalid value)
 * become 4xx answers with a clear message instead of a 500. Anything else stays a 500 and is logged.
 */
export function pgErrorToHttp(error: unknown): { status: number; message: string } | null {
  if (typeof error !== 'object' || error === null) return null;
  const { code, constraint } = error as { code?: unknown; constraint?: unknown };
  if (typeof code !== 'string') return null;
  switch (code) {
    case '23505':
      return { status: HttpStatus.CONFLICT, message: (typeof constraint === 'string' && CONSTRAINT_MESSAGES[constraint]) || 'This already exists.' };
    case '22P02':
      return { status: HttpStatus.BAD_REQUEST, message: 'Invalid id or value.' };
    case '23503':
      return { status: HttpStatus.BAD_REQUEST, message: 'A linked record (flat, member or bill) was not found.' };
    case '23514':
    case '23502':
    case '22001':
      return { status: HttpStatus.BAD_REQUEST, message: 'Some details are missing or not allowed.' };
    default:
      return null;
  }
}

@Catch()
export class PgExceptionFilter implements ExceptionFilter {
  private readonly logger = new Logger('Errors');

  catch(exception: unknown, host: ArgumentsHost) {
    const res = host.switchToHttp().getResponse();
    if (exception instanceof HttpException) {
      res.status(exception.getStatus()).json(exception.getResponse());
      return;
    }
    const mapped = pgErrorToHttp(exception);
    if (mapped) {
      res.status(mapped.status).json({ statusCode: mapped.status, message: mapped.message });
      return;
    }
    this.logger.error(exception instanceof Error ? exception.stack ?? exception.message : String(exception));
    res.status(HttpStatus.INTERNAL_SERVER_ERROR).json({ statusCode: 500, message: 'Internal server error' });
  }
}
