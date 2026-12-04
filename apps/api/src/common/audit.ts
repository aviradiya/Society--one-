import { PoolClient } from 'pg';

/** Writes an audit row inside the caller's tenant-scoped transaction. */
export async function writeAudit(
  client: PoolClient,
  societyId: string,
  actorUserId: string | null,
  action: string,
  entityType: string,
  entityId: string | null,
  metadata: Record<string, unknown> = {},
) {
  await client.query(
    `INSERT INTO audit_logs (society_id, actor_user_id, action, entity_type, entity_id, metadata)
     VALUES ($1,$2,$3,$4,$5,$6::jsonb)`,
    [societyId, actorUserId, action, entityType, entityId, JSON.stringify(metadata)],
  );
}
