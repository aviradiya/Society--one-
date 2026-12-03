import { CanActivate, ExecutionContext, Injectable, UnauthorizedException } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { getApp, getApps, initializeApp } from 'firebase-admin/app';
import { getAuth, DecodedIdToken } from 'firebase-admin/auth';
import { Request } from 'express';

interface AuthenticatedRequest extends Request {
  firebaseUser?: DecodedIdToken;
}

@Injectable()
export class FirebaseAuthGuard implements CanActivate {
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
      request.firebaseUser = await getAuth(app).verifyIdToken(token, true);
      return true;
    } catch {
      throw new UnauthorizedException('Invalid or expired Firebase ID token');
    }
  }
}
