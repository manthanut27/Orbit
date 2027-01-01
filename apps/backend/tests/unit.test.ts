import { describe, expect, it } from 'vitest';
import { parseEnv } from '../src/config/env.js';
import { AppError, formatErrorEnvelope, redactSensitiveDetails } from '../src/lib/errors.js';
import {
  isReservedOsShortcut,
  isSafeQuickLaunchTarget,
  targetIdeSchema,
  triggerIdeScopeSchema,
  updateWallpaperSchema,
  WALLPAPER_MAX_BYTES,
  wallpaperUploadUrlRequestSchema,
} from '../src/schemas/orbitFeatures.js';
import { extractBearerToken } from '../src/plugins/auth.js';
import { computeAnalyticsSummary } from '../src/routes/focus.js';
import { sanitizePostgrestSearchTerm } from '../src/routes/notes.js';
import { isSafePublicHttpUrl } from '../src/routes/research.js';
import { assertOwnedStoragePath, buildUserStoragePath } from '../src/routes/storage.js';
import { hasConflict, sanitizeSyncPayload, validateSyncPayload } from '../src/routes/sync.js';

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

  it('redacts secrets, tokens, audio, transcripts, and clipboard details from error envelopes', () => {
    const redacted = redactSensitiveDetails({
      field: 'title',
      geminiApiKey: 'AIza-secret',
      authorization: 'Bearer abc',
      audio: 'base64-bytes',
      transcript: 'private speech',
      clipboard: 'copied password',
      nested: { token: 'refresh-123', safe: 'ok' },
    });
    expect(redacted).toEqual({
      field: 'title',
      geminiApiKey: '[REDACTED]',
      authorization: '[REDACTED]',
      audio: '[REDACTED]',
      transcript: '[REDACTED]',
      clipboard: '[REDACTED]',
      nested: { token: '[REDACTED]', safe: 'ok' },
    });
  });
});

describe('orbit feature validation helpers', () => {
  it('rejects unsafe quick-launch targets and allows safe ones', () => {
    expect(isSafeQuickLaunchTarget('url', 'https://example.com')).toBe(true);
    expect(isSafeQuickLaunchTarget('url', 'javascript:alert(1)')).toBe(false);
    expect(isSafeQuickLaunchTarget('app', 'C:\\Program Files\\App\\app.exe')).toBe(true);
    expect(isSafeQuickLaunchTarget('app', 'powershell -command whoami')).toBe(false);
    expect(isSafeQuickLaunchTarget('folder', 'C:\\Users\\demo\\..\\secret')).toBe(false);
  });

  it('rejects reserved OS shortcuts', () => {
    expect(isReservedOsShortcut('Ctrl+Alt+Delete')).toBe(true);
    expect(isReservedOsShortcut('Win+L')).toBe(true);
    expect(isReservedOsShortcut('Ctrl+Shift+O')).toBe(false);
  });

  it('supports canonical IDE enums including claude_code, claude_desktop, and chatgpt_desktop', () => {
    for (const ide of ['antigravity', 'claude_code', 'claude_desktop', 'chatgpt_desktop', 'other']) {
      expect(targetIdeSchema.safeParse(ide).success).toBe(true);
    }
    expect(targetIdeSchema.safeParse('unknown_ide').success).toBe(false);

    for (const scope of [
      'antigravity',
      'claude_code',
      'claude_desktop',
      'chatgpt_desktop',
      'any_supported',
    ]) {
      expect(triggerIdeScopeSchema.safeParse(scope).success).toBe(true);
    }
    expect(triggerIdeScopeSchema.safeParse('other').success).toBe(false);
  });

  it('enforces cloud consent refinement on updateWallpaperSchema', () => {
    expect(
      updateWallpaperSchema.safeParse({
        storage_path: 'user-1/wp.mp4',
        source_kind: 'local_only',
      }).success,
    ).toBe(false);

    expect(
      updateWallpaperSchema.safeParse({
        storage_path: 'user-1/wp.mp4',
        source_kind: 'cloud_synced',
        storage_consent_at: null,
      }).success,
    ).toBe(false);

    expect(
      updateWallpaperSchema.safeParse({
        storage_path: 'user-1/wp.mp4',
        source_kind: 'cloud_synced',
        storage_consent_at: '2026-12-24T12:00:00.000Z',
      }).success,
    ).toBe(true);

    expect(updateWallpaperSchema.safeParse({ pause_on_battery: false }).success).toBe(true);
    expect(
      updateWallpaperSchema.safeParse({ storage_path: null, source_kind: 'local_only' }).success,
    ).toBe(true);
  });

  it('validates wallpaper upload consent, MIME, and max byte size', () => {
    expect(
      wallpaperUploadUrlRequestSchema.safeParse({
        fileName: 'loop.mp4',
        mimeType: 'video/mp4',
        fileSizeBytes: 1024,
        consent: true,
      }).success,
    ).toBe(true);

    expect(
      wallpaperUploadUrlRequestSchema.safeParse({
        fileName: 'loop.mp4',
        mimeType: 'video/mp4',
        fileSizeBytes: 1024,
        consent: false,
      }).success,
    ).toBe(false);

    expect(
      wallpaperUploadUrlRequestSchema.safeParse({
        fileName: 'malware.exe',
        mimeType: 'application/x-msdownload',
        fileSizeBytes: 1024,
        consent: true,
      }).success,
    ).toBe(false);

    expect(
      wallpaperUploadUrlRequestSchema.safeParse({
        fileName: 'huge.mp4',
        mimeType: 'video/mp4',
        fileSizeBytes: WALLPAPER_MAX_BYTES + 1,
        consent: true,
      }).success,
    ).toBe(false);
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

  it('validates sync payloads against entity safety schemas', () => {
    expect(
      validateSyncPayload('bookmark', {
        id: '1',
        user_id: 'user-1',
        url: 'javascript:alert(1)',
      }),
    ).toMatch(/http or https/i);

    expect(
      validateSyncPayload('quick_launch_profile', {
        id: '1',
        user_id: 'user-1',
        items: [{ type: 'app', label: 'Shell', target: 'powershell -command whoami' }],
      }),
    ).toMatch(/Unsafe or invalid/i);

    expect(
      validateSyncPayload('hotkey_profile', {
        id: '1',
        user_id: 'user-1',
        bindings: { lock: 'Win+L' },
      }),
    ).toMatch(/Reserved Windows OS shortcuts/i);

    expect(
      validateSyncPayload('window_snap_preset', {
        id: '1',
        user_id: 'user-1',
        zones: [{ id: 'bad', monitorIndex: 0, x: 1.5, y: 0, width: 0.5, height: 1 }],
      }),
    ).toBeTruthy();

    expect(
      validateSyncPayload('voice_macro', {
        id: '1',
        user_id: 'user-1',
        target_ide: 'invalid_ide',
      }),
    ).toBeTruthy();
  });

  it('sanitizes PostgREST .or() filter metacharacters in notes search', () => {
    expect(sanitizePostgrestSearchTerm('100%_done,title.eq.(secret)\\')).toBe(
      '100\\%\\_done title eq secret \\\\',
    );
    expect(sanitizePostgrestSearchTerm(' , . ( ) ')).toBe('');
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
