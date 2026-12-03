import { Inject, Injectable, NotFoundException, ServiceUnavailableException } from '@nestjs/common';
import { Pool, PoolClient } from 'pg';
import { PG_POOL } from './database.constants';

@Injectable()
export class TenantDatabaseService {
  constructor(@Inject(PG_POOL) private readonly pool: Pool | null) {}

  async withInvitationToken<T>(tokenHash: string, work: (client: PoolClient, societyId: string) => Promise<T>): Promise<T> {\n    if (!this.pool) throw new ServiceUnavailableException('Database is not configured');\n    const client = await this.pool.connect();\n    try {\n      await client.query('BEGIN');\n      // This unscoped lookup returns only the tenant UUID for an unguessable token hash.\n      const lookup = await client.query('SELECT society_id FROM society_invitations WHERE token_hash = $1', [tokenHash]);\n      const societyId = lookup.rows[0]?.society_id as string | undefined;\n      if (!societyId) throw new NotFoundException('Invitation is invalid');\n      await client.query(\"SELECT set_config('app.current_society_id', $1, true)\", [societyId]);\n      const result = await work(client, societyId);\n      await client.query('COMMIT');\n      return result;\n    } catch (error) {\n      await client.query('ROLLBACK');\n      throw error;\n    } finally {\n      client.release();\n    }\n  }\n\n  async withSociety<T>(societyId: string, work: (client: PoolClient) => Promise<T>): Promise<T> {
    if (!this.pool) throw new ServiceUnavailableException('Database is not configured');
    const client = await this.pool.connect();
    try {
      await client.query('BEGIN');
      await client.query("SELECT set_config('app.current_society_id', $1, true)", [societyId]);
      const result = await work(client);
      await client.query('COMMIT');
      return result;
    } catch (error) {
      await client.query('ROLLBACK');
      throw error;
    } finally {
      client.release();
    }
  }
}
