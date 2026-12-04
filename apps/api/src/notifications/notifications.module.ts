import { Body, Controller, Global, Module, Post, Req, UseGuards } from '@nestjs/common';
import { AuthModule } from '../auth/auth.module';
import { DatabaseModule } from '../database/database.module';
import { FirebaseAuthGuard } from '../auth/firebase-auth.guard';
import { TenantRequest } from '../common/tenant-request';
import { DevicesService } from './devices.service';
import { NotificationsService } from './notifications.service';

@Controller('me/devices')
@UseGuards(FirebaseAuthGuard)
export class DevicesController {
  constructor(private readonly devices: DevicesService) {}

  @Post()
  register(@Req() req: TenantRequest, @Body() body: Record<string, unknown>) {
    return this.devices.register(req.firebaseUser!.uid, body ?? {});
  }

  @Post('unregister')
  unregister(@Req() req: TenantRequest, @Body() body: Record<string, unknown>) {
    return this.devices.unregister(req.firebaseUser!.uid, body ?? {});
  }
}

@Global()
@Module({
  imports: [AuthModule, DatabaseModule],
  controllers: [DevicesController],
  providers: [DevicesService, NotificationsService],
  exports: [NotificationsService],
})
export class NotificationsModule {}
