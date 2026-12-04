import { Body, Controller, Get, Param, Patch, Post, Query, Req, Res, UploadedFile, UseGuards, UseInterceptors } from '@nestjs/common';
import { FileInterceptor } from '@nestjs/platform-express';
import { Response } from 'express';
import { MAX_PHOTO_BYTES, UploadedPhoto } from './photo-storage.service';
import { FirebaseAuthGuard } from '../auth/firebase-auth.guard';
import { SocietyMembershipGuard } from '../auth/society-membership.guard';
import { TenantRequest, tenantContext } from '../common/tenant-request';
import { VisitorsService } from './visitors.service';

@Controller('society/visitors')
@UseGuards(FirebaseAuthGuard, SocietyMembershipGuard)
export class VisitorsController {
  constructor(private readonly visitors: VisitorsService) {}

  @Get()
  list(
    @Req() req: TenantRequest,
    @Query('status') status?: string, @Query('date') date?: string, @Query('inside') inside?: string,
    @Query('page') page?: string, @Query('pageSize') pageSize?: string,
  ) {
    return this.visitors.list(tenantContext(req), { status, date, inside, page, pageSize });
  }

  /** Accepts JSON, or multipart form data with a `photo` file taken at the gate. */
  @Post()
  @UseInterceptors(FileInterceptor('photo', { limits: { fileSize: MAX_PHOTO_BYTES, files: 1 } }))
  record(@Req() req: TenantRequest, @Body() body: Record<string, unknown>, @UploadedFile() photo?: UploadedPhoto) {
    return this.visitors.recordEntry(tenantContext(req), body ?? {}, photo);
  }

  @Get(':visitorId')
  one(@Req() req: TenantRequest, @Param('visitorId') visitorId: string) {
    return this.visitors.get(tenantContext(req), visitorId);
  }

  @Get(':visitorId/photo')
  async photo(@Req() req: TenantRequest, @Param('visitorId') visitorId: string, @Res() res: Response) {
    const { data, contentType } = await this.visitors.photo(tenantContext(req), visitorId);
    res.setHeader('Content-Type', contentType);
    // Visitor photos are sensitive personal data; never retain them in browser or proxy caches.
    res.setHeader('Cache-Control', 'private, no-store, max-age=0');
    res.setHeader('X-Content-Type-Options', 'nosniff');
    res.send(data);
  }

  @Patch(':visitorId/decision')
  decide(@Req() req: TenantRequest, @Param('visitorId') visitorId: string, @Body() body: Record<string, unknown>) {
    return this.visitors.decide(tenantContext(req), visitorId, body ?? {});
  }

  @Patch(':visitorId/exit')
  exit(@Req() req: TenantRequest, @Param('visitorId') visitorId: string) {
    return this.visitors.markExit(tenantContext(req), visitorId);
  }

  @Post('passes')
  createPass(@Req() req: TenantRequest, @Body() body: Record<string, unknown>) {
    return this.visitors.createPass(tenantContext(req), body ?? {});
  }

  @Post('passes/redeem')
  redeemPass(@Req() req: TenantRequest, @Body() body: Record<string, unknown>) {
    return this.visitors.redeemPass(tenantContext(req), body ?? {});
  }
}
