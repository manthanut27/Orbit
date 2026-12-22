import { createClient, type SupabaseClient } from '@supabase/supabase-js';
import type { Env } from '../config/env.js';

export interface SupabaseFactory {
  /** Public anon client used to verify user JWTs via auth.getUser(token). */
  anonClient: SupabaseClient;
  /** Creates a user-scoped client forwarding the verified Bearer JWT so PostgreSQL RLS applies. */
  createUserClient(accessToken: string): SupabaseClient;
}

export function createSupabaseFactory(env: Env): SupabaseFactory {
  const anonClient = createClient(env.SUPABASE_URL, env.SUPABASE_ANON_KEY, {
    auth: {
      persistSession: false,
      autoRefreshToken: false,
      detectSessionInUrl: false,
    },
  });

  return {
    anonClient,
    createUserClient(accessToken: string): SupabaseClient {
      return createClient(env.SUPABASE_URL, env.SUPABASE_ANON_KEY, {
        global: {
          headers: {
            Authorization: `Bearer ${accessToken}`,
          },
        },
        auth: {
          persistSession: false,
          autoRefreshToken: false,
          detectSessionInUrl: false,
        },
      });
    },
  };
}
