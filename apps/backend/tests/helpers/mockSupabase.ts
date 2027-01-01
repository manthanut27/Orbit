import { randomUUID } from 'node:crypto';
import type { SupabaseClient } from '@supabase/supabase-js';
import type { Env } from '../../src/config/env.js';
import type { SupabaseFactory } from '../../src/lib/supabase.js';

export const TEST_ENV: Env = {
  NODE_ENV: 'test',
  PORT: 3000,
  HOST: '127.0.0.1',
  LOG_LEVEL: 'silent',
  CORS_ORIGINS: 'http://localhost:3000',
  SUPABASE_URL: 'https://example.supabase.co',
  SUPABASE_ANON_KEY: 'test-anon-key',
  SUPABASE_SERVICE_ROLE_KEY: '',
  SUPABASE_STORAGE_BUCKET: 'user-files',
  WALLPAPER_STORAGE_BUCKET: 'orbit-wallpapers',
  SEARCH_PROVIDER: 'disabled',
  SEARCH_API_KEY: '',
  SEARCH_TIMEOUT_MS: 5000,
  SEARCH_MAX_RESULTS: 8,
};

type Row = Record<string, unknown>;

export class InMemorySupabaseStore {
  public tables: Record<string, Row[]> = {
    profiles: [],
    user_settings: [],
    tasks: [],
    notes: [],
    reminders: [],
    habits: [],
    habit_entries: [],
    focus_sessions: [],
    dashboard_layouts: [],
    widget_catalog: [
      {
        key: 'system_stats',
        display_name: 'System Stats',
        category: 'system',
        supported_modes: ['top_edge', 'overlay', 'fullscreen'],
        schema_version: 1,
        is_enabled: true,
        sort_order: 90,
        created_at: '2026-12-23T00:00:00.000Z',
        updated_at: '2026-12-23T00:00:00.000Z',
      },
      {
        key: 'agentic_ai_status',
        display_name: 'Agentic AI Status',
        category: 'ai',
        supported_modes: ['top_edge', 'overlay', 'fullscreen'],
        schema_version: 1,
        is_enabled: true,
        sort_order: 120,
        created_at: '2026-12-23T00:00:00.000Z',
        updated_at: '2026-12-23T00:00:00.000Z',
      },
      {
        key: 'tasks',
        display_name: 'Tasks',
        category: 'productivity',
        supported_modes: ['overlay', 'fullscreen'],
        schema_version: 1,
        is_enabled: true,
        sort_order: 10,
        created_at: '2026-12-23T00:00:00.000Z',
        updated_at: '2026-12-23T00:00:00.000Z',
      },
    ],
    voice_macros: [],
    wallpapers: [],
    agentic_workflows: [],
    ide_integration_preferences: [],
    window_snap_presets: [],
    quick_launch_profiles: [],
    hotkey_profiles: [],
    ambient_audio_presets: [],
    shortcuts: [],
    bookmarks: [],
    sync_idempotency: [],
  };

  public users: Record<string, { id: string; email: string }> = {
    'token-user-a': { id: '11111111-1111-4111-8111-111111111111', email: 'a@example.com' },
    'token-user-b': { id: '22222222-2222-4222-8222-222222222222', email: 'b@example.com' },
  };
}

class MockQueryBuilder {
  private filters: Array<(row: Row) => boolean> = [];
  private orFilter: ((row: Row) => boolean) | null = null;
  private orderBy: { col: string; ascending: boolean } | null = null;
  private limitCount: number | null = null;
  private op: 'select' | 'insert' | 'update' | 'upsert' = 'select';
  private payload: Row | null = null;
  private onConflictCols: string[] = [];

  constructor(
    private readonly store: InMemorySupabaseStore,
    private readonly table: string,
    private readonly currentUserId: string | null,
  ) {}

  private isOwned(row: Row): boolean {
    if (!this.currentUserId) return false;
    if (this.table === 'widget_catalog') return true;
    if (this.table === 'profiles') return row.id === this.currentUserId;
    return row.user_id === this.currentUserId;
  }

  select(_cols = '*') {
    return this;
  }

  insert(data: Row) {
    this.op = 'insert';
    this.payload = data;
    return this;
  }

  update(data: Row) {
    this.op = 'update';
    this.payload = data;
    return this;
  }

  upsert(data: Row, opts?: { onConflict?: string }) {
    this.op = 'upsert';
    this.payload = data;
    this.onConflictCols = opts?.onConflict ? opts.onConflict.split(',').map((s) => s.trim()) : ['id'];
    return this;
  }

  eq(col: string, val: unknown) {
    this.filters.push((r) => r[col] === val);
    return this;
  }

  neq(col: string, val: unknown) {
    this.filters.push((r) => r[col] !== val);
    return this;
  }

  is(col: string, val: unknown) {
    this.filters.push((r) => (r[col] ?? null) === val);
    return this;
  }

  gt(col: string, val: string) {
    this.filters.push((r) => String(r[col] ?? '') > val);
    return this;
  }

  gte(col: string, val: string) {
    this.filters.push((r) => String(r[col] ?? '') >= val);
    return this;
  }

  lt(col: string, val: string) {
    this.filters.push((r) => String(r[col] ?? '') < val);
    return this;
  }

  lte(col: string, val: string) {
    this.filters.push((r) => String(r[col] ?? '') <= val);
    return this;
  }

  or(expr: string) {
    const match = expr.match(/%(.+?)%/);
    const term = match?.[1]?.toLowerCase() ?? '';
    this.orFilter = (r) =>
      String(r.title ?? '').toLowerCase().includes(term) ||
      String(r.body ?? '').toLowerCase().includes(term);
    return this;
  }

  order(col: string, opts?: { ascending?: boolean }) {
    this.orderBy = { col, ascending: opts?.ascending ?? true };
    return this;
  }

  limit(n: number) {
    this.limitCount = n;
    return this;
  }

  private execute(): { data: Row[]; error: null } | { data: null; error: { code: string; message: string } } {
    const rows = this.store.tables[this.table] ?? [];
    const now = new Date().toISOString();

    if (this.op === 'insert' && this.payload) {
      if (this.table === 'widget_catalog') {
        return { data: null, error: { code: '42501', message: 'widget_catalog is read-only' } };
      }
      const ownerField = this.table === 'profiles' ? 'id' : 'user_id';
      if (this.payload[ownerField] !== this.currentUserId) {
        return { data: null, error: { code: '42501', message: 'RLS violation' } };
      }
      const newRow: Row = {
        id: this.payload.id ?? randomUUID(),
        created_at: now,
        updated_at: now,
        deleted_at: null,
        ...this.payload,
      };
      rows.push(newRow);
      this.store.tables[this.table] = rows;
      return { data: [newRow], error: null };
    }

    if (this.op === 'upsert' && this.payload) {
      if (this.table === 'widget_catalog') {
        return { data: null, error: { code: '42501', message: 'widget_catalog is read-only' } };
      }
      const ownerField = this.table === 'profiles' ? 'id' : 'user_id';
      if (this.payload[ownerField] !== this.currentUserId) {
        return { data: null, error: { code: '42501', message: 'RLS violation' } };
      }
      const idx = rows.findIndex((r) =>
        this.onConflictCols.every((c) => r[c] === this.payload![c]),
      );
      if (idx >= 0) {
        const updated: Row = {
          ...rows[idx],
          ...this.payload,
          updated_at: now,
        };
        rows[idx] = updated;
        return { data: [updated], error: null };
      }
      const newRow: Row = {
        id: this.payload.id ?? randomUUID(),
        created_at: now,
        updated_at: now,
        deleted_at: null,
        ...this.payload,
      };
      rows.push(newRow);
      this.store.tables[this.table] = rows;
      return { data: [newRow], error: null };
    }

    if (this.op === 'update' && this.payload) {
      const matched: Row[] = [];
      for (let i = 0; i < rows.length; i++) {
        const r = rows[i]!;
        if (!this.isOwned(r)) continue;
        if (!this.filters.every((fn) => fn(r))) continue;
        const updated = { ...r, ...this.payload, updated_at: now };
        rows[i] = updated;
        matched.push(updated);
      }
      return { data: matched, error: null };
    }

    // SELECT with RLS enforcement
    let result = rows.filter((r) => this.isOwned(r));
    result = result.filter((r) => this.filters.every((fn) => fn(r)));
    if (this.orFilter) result = result.filter(this.orFilter);
    if (this.orderBy) {
      const { col, ascending } = this.orderBy;
      result = [...result].sort((a, b) => {
        const va = String(a[col] ?? '');
        const vb = String(b[col] ?? '');
        return ascending ? va.localeCompare(vb) : vb.localeCompare(va);
      });
    }
    if (this.limitCount !== null) {
      result = result.slice(0, this.limitCount);
    }
    return { data: result, error: null };
  }

  async single() {
    const res = this.execute();
    if (res.error) return { data: null, error: res.error };
    if (!res.data[0]) {
      return { data: null, error: { code: 'PGRST116', message: 'Not found' } };
    }
    return { data: res.data[0], error: null };
  }

  async maybeSingle() {
    const res = this.execute();
    if (res.error) return { data: null, error: res.error };
    return { data: res.data[0] ?? null, error: null };
  }

  then<TResult1 = unknown, TResult2 = never>(
    onfulfilled?: ((value: { data: Row[] | null; error: { code: string; message: string } | null }) => TResult1 | PromiseLike<TResult1>) | null,
    onrejected?: ((reason: unknown) => TResult2 | PromiseLike<TResult2>) | null,
  ) {
    return Promise.resolve(this.execute()).then(onfulfilled, onrejected);
  }
}

export function createMockSupabaseFactory(store: InMemorySupabaseStore): SupabaseFactory {
  const anonClient = {
    auth: {
      async getUser(token: string) {
        const user = store.users[token];
        if (!user) {
          return { data: { user: null }, error: { message: 'Invalid token' } };
        }
        return { data: { user }, error: null };
      },
    },
  } as unknown as SupabaseClient;

  return {
    anonClient,
    createUserClient(accessToken: string): SupabaseClient {
      const userId = store.users[accessToken]?.id ?? null;
      return {
        from(table: string) {
          return new MockQueryBuilder(store, table, userId);
        },
        storage: {
          from(bucket: string) {
            return {
              async createSignedUploadUrl(path: string) {
                return {
                  data: {
                    path,
                    token: 'mock-upload-token',
                    signedUrl: `https://example.supabase.co/storage/v1/upload/sign/${bucket}/${path}`,
                  },
                  error: null,
                };
              },
              async createSignedUrl(path: string, expiresIn: number) {
                return {
                  data: {
                    signedUrl: `https://example.supabase.co/storage/v1/object/sign/${bucket}/${path}?expiresIn=${expiresIn}`,
                  },
                  error: null,
                };
              },
            };
          },
        },
      } as unknown as SupabaseClient;
    },
  };
}
