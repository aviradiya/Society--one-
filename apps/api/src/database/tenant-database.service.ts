import { Inject, Injectable, NotFoundException, ServiceUnavailableException } from '@nestjs/common';
import { Pool, PoolClient } from 'pg';
import { PG_POOL } from './database.constants';

@Injectable()
export class TenantDatabaseService {
  constructor(@Inject(PG_POOL) private readonly pool: Pool | null) {}

  async withInvitationToken<T>(tokenHash: string, work: (client: PoolClient, societyId: string) => Promise<T>): Promise<T> {
    if (!this.pool) throw new ServiceUnavailableException('Database is not configured');
    const client = await this.pool.connect();
    try {
      await client.query('BEGIN');
      // The only unscoped lookup returns a tenant UUID for a high-entropy token hash.
      const lookup = await client.query('SELECT society_id FROM society_invitations WHERE token_hash = $1', [tokenHash]);
      const societyId = lookup.rows[0]?.society_id as string | undefined;
      if (!societyId) throw new NotFoundException('Invitation is invalid');
      await client.query("SELECT set_config('app.current_society_id', $1, true)", [societyId]);
      const result = await work(client, societyId);
      await client.query('COMMIT');
      return result;
    } catch (error) {
      await client.query('ROLLBACK');
      throw error;
    } finally {
      client.release();
    }
  }

  /**
   * A transaction with NO tenant set. Only for global tables (users, user_devices).
   * Society tables protected by RLS return nothing here, by design.
   */
  async withoutTenant<T>(work: (client: PoolClient) => Promise<T>): Promise<T> {
    if (!this.pool) throw new ServiceUnavailableException('Database is not configured');
    const client = await this.pool.connect();
    try {
      await client.query('BEGIN');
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

  async withSociety<T>(societyId: string, work: (client: PoolClient) => Promise<T>): Promise<T> {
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
