import { describe, expect, it } from 'vitest';
import { parseEnv } from '../src/config/env.js';
import { AppError, formatErrorEnvelope } from '../src/lib/errors.js';
import { extractBearerToken } from '../src/plugins/auth.js';
import { computeAnalyticsSummary } from '../src/routes/focus.js';
import { isSafePublicHttpUrl } from '../src/routes/research.js';
import { assertOwnedStoragePath, buildUserStoragePath } from '../src/routes/storage.js';
import { hasConflict, sanitizeSyncPayload } from '../src/routes/sync.js';

describe('env validation', () => {
  it('parses valid environment variables', () => {
    const env = parseEnv({
      SUPABASE_URL: 'https://abc.supabase.co',
      SUPABASE_ANON_KEY: 'anon-key',
    });
    expect(env.PORT).toBe(3000);
    expect(env.SEARCH_PROVIDER).toBe('disabled');
  });

  it('throws on invalid SUPABASE_URL', () => {
    expect(() =>
      parseEnv({
        SUPABASE_URL: 'not-a-url',
        SUPABASE_ANON_KEY: 'anon-key',
      }),
    ).toThrow('Invalid environment configuration');
  });
});

describe('auth & error helpers', () => {
  it('extracts valid bearer token and rejects malformed headers', () => {
    expect(extractBearerToken('Bearer my-jwt')).toBe('my-jwt');
    expect(() => extractBearerToken(undefined)).toThrow(AppError);
    expect(() => extractBearerToken('Basic abc')).toThrow(AppError);
  });

  it('formats error envelope consistently', () => {
    const env = formatErrorEnvelope('NOT_FOUND', 'Task not found', 'req-1');
    expect(env).toEqual({
      error: {
        code: 'NOT_FOUND',
        message: 'Task not found',
        requestId: 'req-1',
      },
    });
  });
});

describe('sync helpers', () => {
  it('detects conflict when server updated_at is newer than baseUpdatedAt', () => {
    expect(hasConflict('2026-12-22T10:05:00.000Z', '2026-12-22T10:00:00.000Z')).toBe(true);
    expect(hasConflict('2026-12-22T10:00:00.000Z', '2026-12-22T10:00:00.000Z')).toBe(false);
    expect(hasConflict('2026-12-22T10:00:00.000Z', null)).toBe(false);
  });

  it('strips client-supplied user_id and timestamps from sync payloads', () => {
    const sanitized = sanitizeSyncPayload(
      {
        user_id: 'attacker-id',
        created_at: '2020-01-01T00:00:00Z',
        updated_at: '2020-01-01T00:00:00Z',
        title: 'Write tests',
      },
      'real-user-id',
      'entity-1',
      'task',
    );
    expect(sanitized.user_id).toBe('real-user-id');
    expect(sanitized.id).toBe('entity-1');
    expect(sanitized.created_at).toBeUndefined();
    expect(sanitized.updated_at).toBeUndefined();
  });
});

describe('security & analytics helpers', () => {
  it('rejects private/SSRF URLs and allows public HTTPS URLs', () => {
    expect(isSafePublicHttpUrl('https://developer.mozilla.org/en-US/')).toBe(true);
    expect(isSafePublicHttpUrl('http://127.0.0.1:8080/admin')).toBe(false);
    expect(isSafePublicHttpUrl('http://169.254.169.254/latest/meta-data')).toBe(false);
    expect(isSafePublicHttpUrl('file:///C:/Windows/System32')).toBe(false);
  });

  it('enforces user ownership on storage paths', () => {
    const path = buildUserStoragePath('user-1', 'attachments', 'notes.txt');
    expect(path).toBe('user-1/attachments/notes.txt');
    expect(() => assertOwnedStoragePath('user-1', path)).not.toThrow();
    expect(() => assertOwnedStoragePath('user-1', 'user-2/attachments/notes.txt')).toThrow(AppError);
    expect(() => assertOwnedStoragePath('user-1', 'user-1/../user-2/secret.txt')).toThrow(AppError);
  });

  it('computes analytics summary accurately', () => {
    const summary = computeAnalyticsSummary(
      '2026-12-01',
      '2026-12-07',
      [{ completed_at: '2026-12-02T10:00:00Z' }, { completed_at: null }],
      [
        { actual_seconds: 1500, status: 'completed' },
        { actual_seconds: 300, status: 'cancelled' },
      ],
      [{ completed: true }, { completed: false }, { completed: true }],
    );
    expect(summary).toEqual({
      from: '2026-12-01',
      to: '2026-12-07',
      tasksCompleted: 1,
      focusMinutes: 25,
      focusSessionsCompleted: 1,
      habitCompletions: 2,
    });
  });
});
