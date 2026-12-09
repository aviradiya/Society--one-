import { BadRequestException, ConflictException, Injectable, NotFoundException } from '@nestjs/common';
import { TenantDatabaseService } from '../database/tenant-database.service';
import { writeAudit } from '../common/audit';
import { MANAGEMENT_ROLES, TenantContext, assertUuid, requireRole, requiredText } from '../common/tenant-request';
@Injectable()
export class PollsService {
 constructor(private readonly db: TenantDatabaseService) {}
 async list(ctx: TenantContext) {
  return this.db.withSociety(ctx.societyId, async client => {
   const q=await client.query(`SELECT p.id AS "pollId",p.title,p.description,p.starts_at AS "startsAt",p.ends_at AS "endsAt",p.status,p.created_at AS "createdAt",
    (p.starts_at<=now() AND p.ends_at>now() AND p.status='open') AS "isOpen",
    EXISTS(SELECT 1 FROM society_poll_votes v WHERE v.poll_id=p.id AND v.unit_id=$2) AS "hasVoted",
    (SELECT v.option_id FROM society_poll_votes v WHERE v.poll_id=p.id AND v.unit_id=$2) AS "myOptionId"
    FROM society_polls p WHERE p.society_id=$1 ORDER BY p.created_at DESC LIMIT 100`,
    [ctx.societyId,ctx.membership.unitId ?? '00000000-0000-0000-0000-000000000000']);
   const items=[];
   for(const p of q.rows){
    const ended=p.status==='cancelled'||new Date(p.endsAt).getTime()<=Date.now();
    const o=await client.query(`SELECT o.id AS "optionId",o.label,o.position,
      CASE WHEN $2::boolean THEN (SELECT count(*)::int FROM society_poll_votes v WHERE v.poll_id=o.poll_id AND v.option_id=o.id) ELSE NULL END AS votes
      FROM society_poll_options o WHERE o.poll_id=$1 ORDER BY o.position,o.id`,[p.pollId,ended]);
    items.push({...p,options:o.rows,canVote:!!ctx.membership.unitId&&p.isOpen&&!p.hasVoted,resultsVisible:ended});
   }
   return {items};
  });
 }
 async create(ctx:TenantContext,body:Record<string,unknown>){
  requireRole(ctx,MANAGEMENT_ROLES,'Only the society office can create polls');
  const title=requiredText(body.title,'Title',180), description=typeof body.description==='string'?body.description.trim().slice(0,2000):'';
  if(!Array.isArray(body.options)||body.options.length<2||body.options.length>8)throw new BadRequestException('Add between 2 and 8 options');
  const options=body.options.map(v=>requiredText(v,'Option',180));
  if(new Set(options.map(v=>v.toLowerCase())).size!==options.length)throw new BadRequestException('Options must be different');
  const start=body.startsAt?new Date(String(body.startsAt)):new Date(),end=new Date(String(body.endsAt??''));
  if(!Number.isFinite(start.getTime())||!Number.isFinite(end.getTime())||end<=start)throw new BadRequestException('Choose a valid end date and time');
  return this.db.withSociety(ctx.societyId,async client=>{
   const r=await client.query(`INSERT INTO society_polls(society_id,title,description,starts_at,ends_at,created_by) VALUES($1,$2,$3,$4,$5,$6)
    RETURNING id AS "pollId",title,description,starts_at AS "startsAt",ends_at AS "endsAt",status`,[ctx.societyId,title,description,start,end,ctx.membership.userId]);
   const p=r.rows[0];
   for(let i=0;i<options.length;i++)await client.query('INSERT INTO society_poll_options(poll_id,society_id,label,position) VALUES($1,$2,$3,$4)',[p.pollId,ctx.societyId,options[i],i]);
   await writeAudit(client,ctx.societyId,ctx.membership.userId,'poll.created','poll',p.pollId,{optionCount:options.length});return p;
  });
 }
 async vote(ctx:TenantContext,id:string,body:Record<string,unknown>){
  assertUuid(id,'pollId');if(!ctx.membership.unitId)throw new BadRequestException('Only a flat member can vote');
  const option=String(body.optionId??'');assertUuid(option,'optionId');
  return this.db.withSociety(ctx.societyId,async client=>{
   const p=await client.query("SELECT id FROM society_polls WHERE society_id=$1 AND id=$2 AND status='open' AND starts_at<=now() AND ends_at>now() FOR UPDATE",[ctx.societyId,id]);
   if(!p.rowCount)throw new NotFoundException('Poll is not open');
   const o=await client.query('SELECT id FROM society_poll_options WHERE society_id=$1 AND poll_id=$2 AND id=$3',[ctx.societyId,id,option]);
   if(!o.rowCount)throw new BadRequestException('Choose a valid option');
   try{await client.query('INSERT INTO society_poll_votes(poll_id,option_id,society_id,unit_id,voter_id) VALUES($1,$2,$3,$4,$5)',[id,option,ctx.societyId,ctx.membership.unitId,ctx.membership.userId]);}
   catch(e){if((e as {code?:string}).code==='23505')throw new ConflictException('This flat has already voted');throw e;}
   await writeAudit(client,ctx.societyId,ctx.membership.userId,'poll.voted','poll',id,{optionId:option});return {success:true};
  });
 }
 async cancel(ctx:TenantContext,id:string){
  requireRole(ctx,MANAGEMENT_ROLES,'Only the society office can close polls');assertUuid(id,'pollId');
  return this.db.withSociety(ctx.societyId,async client=>{
   const r=await client.query("UPDATE society_polls SET status='cancelled',updated_at=now() WHERE society_id=$1 AND id=$2 AND status='open' RETURNING id",[ctx.societyId,id]);
   if(!r.rowCount)throw new NotFoundException('Poll not found');await writeAudit(client,ctx.societyId,ctx.membership.userId,'poll.cancelled','poll',id);return {success:true};
  });
 }
}