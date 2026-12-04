import { CanActivate, ExecutionContext, Injectable, Logger, UnauthorizedException } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { getApp, getApps, initializeApp } from 'firebase-admin/app';
import { getAuth, DecodedIdToken } from 'firebase-admin/auth';
import { Request } from 'express';

interface AuthenticatedRequest extends Request {
  firebaseUser?: DecodedIdToken;
}

@Injectable()
export class FirebaseAuthGuard implements CanActivate {
  private readonly logger = new Logger(FirebaseAuthGuard.name);

  constructor(private readonly config: ConfigService) {}

  async canActivate(context: ExecutionContext): Promise<boolean> {
    const request = context.switchToHttp().getRequest<AuthenticatedRequest>();
    const header = request.headers.authorization;
    if (!header?.startsWith('Bearer ')) throw new UnauthorizedException('Missing bearer token');

    const token = header.slice(7).trim();
    if (!token) throw new UnauthorizedException('Missing bearer token');

    try {
      const projectId = this.config.get<string>('FIREBASE_PROJECT_ID');
      if (!projectId) throw new Error('FIREBASE_PROJECT_ID is not configured');
      const app = getApps().length ? getApp() : initializeApp({ projectId });
      // Signature, expiry, audience and issuer are always checked (needs only the project ID).
      // Checking for revoked sessions calls the Firebase Admin API and needs a service account,
      // so it is only enabled when FIREBASE_CHECK_REVOKED=true and credentials are configured.
      const checkRevoked = this.config.get<string>('FIREBASE_CHECK_REVOKED') === 'true';
      request.firebaseUser = await getAuth(app).verifyIdToken(token, checkRevoked);
      return true;
    } catch (error: any) {
      // Log the reason (never the token) so failures can be diagnosed from the host's logs.
      this.logger.warn(`Firebase token rejected: ${error?.code ?? ''} ${error?.message ?? error}`.slice(0, 300));
      throw new UnauthorizedException('Invalid or expired Firebase ID token');
    }
  }
}
