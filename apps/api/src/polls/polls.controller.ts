import { Body, Controller, Get, Param, Patch, Post, Req, UseGuards } from '@nestjs/common';
import { FirebaseAuthGuard } from '../auth/firebase-auth.guard';
import { SocietyMembershipGuard } from '../auth/society-membership.guard';
import { TenantRequest,tenantContext } from '../common/tenant-request';
import { PollsService } from './polls.service';
@Controller('society/polls')
@UseGuards(FirebaseAuthGuard,SocietyMembershipGuard)
export class PollsController {
 constructor(private readonly polls:PollsService){}
 @Get() list(@Req() req:TenantRequest){return this.polls.list(tenantContext(req));}
 @Post() create(@Req() req:TenantRequest,@Body() body:Record<string,unknown>){return this.polls.create(tenantContext(req),body??{});}
 @Post(':pollId/vote') vote(@Req() req:TenantRequest,@Param('pollId') id:string,@Body() body:Record<string,unknown>){return this.polls.vote(tenantContext(req),id,body??{});}
 @Patch(':pollId/cancel') cancel(@Req() req:TenantRequest,@Param('pollId') id:string){return this.polls.cancel(tenantContext(req),id);}
}