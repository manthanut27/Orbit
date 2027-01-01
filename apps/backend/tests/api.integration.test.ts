import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import type { FastifyInstance } from 'fastify';
import { buildApp } from '../src/app.js';
import {
  createMockSupabaseFactory,
  InMemorySupabaseStore,
  TEST_ENV,
} from './helpers/mockSupabase.js';

describe('Orbit Backend Integration Tests', () => {
  let app: FastifyInstance;
  let store: InMemorySupabaseStore;

  beforeEach(async () => {
    store = new InMemorySupabaseStore();
    app = await buildApp({
      env: TEST_ENV,
      supabaseFactory: createMockSupabaseFactory(store),
      searchProvider: {
        async search(query, maxResults) {
          return [
            {
              title: `Result for ${query}`,
              url: 'https://example.com/article',
              snippet: 'Verified snippet',
              domain: 'example.com',
              publishedAt: null,
            },
          ].slice(0, maxResults);
        },
      },
    });
  });

  afterEach(async () => {
    await app.close();
  });

  it('GET /health returns ok and OpenAPI docs are served', async () => {
    const healthRes = await app.inject({ method: 'GET', url: '/health' });
    expect(healthRes.statusCode).toBe(200);
    expect(healthRes.json().status).toBe('ok');

    const docsRes = await app.inject({ method: 'GET', url: '/documentation/json' });
    expect(docsRes.statusCode).toBe(200);
    expect(docsRes.json().openapi).toBeDefined();
  });

  it('rejects unauthenticated and invalid-token requests with 401', async () => {
    const noAuth = await app.inject({ method: 'GET', url: '/v1/tasks' });
    expect(noAuth.statusCode).toBe(401);
    expect(noAuth.json().error.code).toBe('UNAUTHORIZED');

    const badAuth = await app.inject({
      method: 'GET',
      url: '/v1/tasks',
      headers: { authorization: 'Bearer invalid-token' },
    });
    expect(badAuth.statusCode).toBe(401);
  });

  it('enforces user isolation (RLS) across User A and User B', async () => {
    const createRes = await app.inject({
      method: 'POST',
      url: '/v1/tasks',
      headers: { authorization: 'Bearer token-user-a' },
      payload: { title: 'User A private task', priority: 'high' },
    });
    expect(createRes.statusCode).toBe(201);
    const taskId = createRes.json().item.id as string;

    // User B cannot see User A's task
    const listB = await app.inject({
      method: 'GET',
      url: '/v1/tasks',
      headers: { authorization: 'Bearer token-user-b' },
    });
    expect(listB.statusCode).toBe(200);
    expect(listB.json().items).toHaveLength(0);

    // User B cannot update or delete User A's task
    const patchB = await app.inject({
      method: 'PATCH',
      url: `/v1/tasks/${taskId}`,
      headers: { authorization: 'Bearer token-user-b' },
      payload: { title: 'Hacked' },
    });
    expect(patchB.statusCode).toBe(404);

    const deleteB = await app.inject({
      method: 'DELETE',
      url: `/v1/tasks/${taskId}`,
      headers: { authorization: 'Bearer token-user-b' },
    });
    expect(deleteB.statusCode).toBe(404);
  });

  it('supports CRUD for notes, reminders, habits, focus sessions, layouts, shortcuts, and bookmarks', async () => {
    const auth = { authorization: 'Bearer token-user-a' };

    const noteRes = await app.inject({
      method: 'POST',
      url: '/v1/notes',
      headers: auth,
      payload: { title: 'Architecture', body: 'Fastify + Supabase', tags: ['work'] },
    });
    expect(noteRes.statusCode).toBe(201);

    const habitRes = await app.inject({
      method: 'POST',
      url: '/v1/habits',
      headers: auth,
      payload: { title: 'Deep Work' },
    });
    expect(habitRes.statusCode).toBe(201);
    const habitId = habitRes.json().item.id as string;

    const entryRes = await app.inject({
      method: 'PUT',
      url: `/v1/habits/${habitId}/entries/2026-12-22`,
      headers: auth,
      payload: { completed: true },
    });
    expect(entryRes.statusCode).toBe(200);

    const focusRes = await app.inject({
      method: 'POST',
      url: '/v1/focus/sessions',
      headers: auth,
      payload: {
        session_type: 'pomodoro',
        planned_seconds: 1500,
        actual_seconds: 1500,
        started_at: '2026-12-22T09:00:00.000Z',
        ended_at: '2026-12-22T09:25:00.000Z',
        status: 'completed',
      },
    });
    expect(focusRes.statusCode).toBe(201);

    const analyticsRes = await app.inject({
      method: 'GET',
      url: '/v1/analytics/summary?from=2026-12-01&to=2026-12-31',
      headers: auth,
    });
    expect(analyticsRes.statusCode).toBe(200);
    expect(analyticsRes.json().focusMinutes).toBe(25);
    expect(analyticsRes.json().habitCompletions).toBe(1);

    const layoutRes = await app.inject({
      method: 'POST',
      url: '/v1/layouts',
      headers: auth,
      payload: {
        name: 'Default',
        is_default: true,
        layout: {
          widgets: [
            {
              instanceId: 'w-1',
              widgetType: 'tasks',
              x: 0,
              y: 0,
              width: 320,
              height: 400,
            },
          ],
        },
      },
    });
    expect(layoutRes.statusCode).toBe(201);

    const bookmarkRes = await app.inject({
      method: 'POST',
      url: '/v1/bookmarks',
      headers: auth,
      payload: { title: 'Docs', url: 'https://fastify.dev' },
    });
    expect(bookmarkRes.statusCode).toBe(201);
  });

  it('handles sync push idempotency, conflict detection, and incremental pull with tombstones', async () => {
    const auth = { authorization: 'Bearer token-user-a' };
    const mutationId = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
    const taskId = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';

    // First push
    const push1 = await app.inject({
      method: 'POST',
      url: '/v1/sync/push',
      headers: auth,
      payload: {
        mutations: [
          {
            mutationId,
            entityType: 'task',
            entityId: taskId,
            operation: 'upsert',
            payload: { title: 'Offline Task', priority: 'high', status: 'todo' },
          },
        ],
      },
    });
    expect(push1.statusCode).toBe(200);
    expect(push1.json().results[0].status).toBe('applied');
    expect(push1.json().results[0].idempotentReplay).toBe(false);

    // Replay same mutationId -> idempotentReplay: true, no duplicate
    const push2 = await app.inject({
      method: 'POST',
      url: '/v1/sync/push',
      headers: auth,
      payload: {
        mutations: [
          {
            mutationId,
            entityType: 'task',
            entityId: taskId,
            operation: 'upsert',
            payload: { title: 'Offline Task', priority: 'high', status: 'todo' },
          },
        ],
      },
    });
    expect(push2.statusCode).toBe(200);
    expect(push2.json().results[0].idempotentReplay).toBe(true);
    expect(store.tables.tasks).toHaveLength(1);

    // Stale baseUpdatedAt -> conflict
    const pushConflict = await app.inject({
      method: 'POST',
      url: '/v1/sync/push',
      headers: auth,
      payload: {
        mutations: [
          {
            mutationId: 'cccccccc-cccc-4ccc-8ccc-cccccccccccc',
            entityType: 'task',
            entityId: taskId,
            operation: 'upsert',
            baseUpdatedAt: '2020-01-01T00:00:00.000Z',
            payload: { title: 'Stale Edit' },
          },
        ],
      },
    });
    expect(pushConflict.statusCode).toBe(200);
    expect(pushConflict.json().results[0].status).toBe('conflict');

    // Pull returns the task
    const pull = await app.inject({
      method: 'GET',
      url: '/v1/sync/pull?since=1970-01-01T00:00:00.000Z',
      headers: auth,
    });
    expect(pull.statusCode).toBe(200);
    expect(pull.json().changes.tasks).toHaveLength(1);
  });

  it('returns research results and enforces storage ownership', async () => {
    const auth = { authorization: 'Bearer token-user-a' };

    const searchRes = await app.inject({
      method: 'POST',
      url: '/v1/research/search',
      headers: auth,
      payload: { query: 'fastify zod', maxResults: 3 },
    });
    expect(searchRes.statusCode).toBe(200);
    expect(searchRes.json().results).toHaveLength(1);

    const uploadRes = await app.inject({
      method: 'POST',
      url: '/v1/storage/upload-url',
      headers: auth,
      payload: { category: 'attachments', fileName: 'report.pdf' },
    });
    expect(uploadRes.statusCode).toBe(200);
    expect(uploadRes.json().path).toContain('11111111-1111-4111-8111-111111111111/attachments/report.pdf');

    const forbiddenDownload = await app.inject({
      method: 'POST',
      url: '/v1/storage/download-url',
      headers: auth,
      payload: { path: '22222222-2222-4222-8222-222222222222/attachments/secret.pdf' },
    });
    expect(forbiddenDownload.statusCode).toBe(403);
  });

  it('serves read-only widget catalog and filters layouts by mode', async () => {
    const auth = { authorization: 'Bearer token-user-a' };

    const unauthCatalog = await app.inject({ method: 'GET', url: '/v1/widgets/catalog' });
    expect(unauthCatalog.statusCode).toBe(401);

    const catalogRes = await app.inject({
      method: 'GET',
      url: '/v1/widgets/catalog?mode=fullscreen',
      headers: auth,
    });
    expect(catalogRes.statusCode).toBe(200);
    expect(catalogRes.json().items.length).toBeGreaterThanOrEqual(2);

    // Client writes to widget catalog must not exist
    const postCatalog = await app.inject({
      method: 'POST',
      url: '/v1/widgets/catalog',
      headers: auth,
      payload: { key: 'bad_widget' },
    });
    expect(postCatalog.statusCode).toBe(404);

    // Create overlay & fullscreen layouts and filter by mode
    const overlayCreate = await app.inject({
      method: 'POST',
      url: '/v1/layouts',
      headers: auth,
      payload: { name: 'Overlay', mode: 'overlay', is_default: true, layout: { widgets: [] } },
    });
    const overlayId = overlayCreate.json().item.id as string;

    const fsCreate = await app.inject({
      method: 'POST',
      url: '/v1/layouts',
      headers: auth,
      payload: { name: 'Focus WS', mode: 'fullscreen', is_default: false, layout: { widgets: [] } },
    });
    const fsId = fsCreate.json().item.id as string;

    // Setting fullscreen layout default via PATCH must NOT clear overlay default
    const patchFs = await app.inject({
      method: 'PATCH',
      url: `/v1/layouts/${fsId}`,
      headers: auth,
      payload: { is_default: true },
    });
    expect(patchFs.statusCode).toBe(200);
    expect(patchFs.json().item.is_default).toBe(true);

    const overlayList = await app.inject({
      method: 'GET',
      url: '/v1/layouts?mode=overlay',
      headers: auth,
    });
    expect(overlayList.json().items.find((l: { id: string }) => l.id === overlayId).is_default).toBe(true);

    const fsOnly = await app.inject({
      method: 'GET',
      url: '/v1/layouts?mode=fullscreen',
      headers: auth,
    });
    expect(fsOnly.statusCode).toBe(200);
    expect(fsOnly.json().items).toHaveLength(1);
    expect(fsOnly.json().items[0].name).toBe('Focus WS');
  });

  it('supports CRUD, RLS isolation, and safety validation for Phase 2 Orbit routes', async () => {
    const authA = { authorization: 'Bearer token-user-a' };
    const authB = { authorization: 'Bearer token-user-b' };

    // Voice macros: requires_confirmation: false must fail validation
    const badMacro = await app.inject({
      method: 'POST',
      url: '/v1/voice-macros',
      headers: authA,
      payload: {
        name: 'Unsafe',
        trigger_phrase: 'run now',
        action_category: 'allowlisted_tool',
        requires_confirmation: false,
      },
    });
    expect(badMacro.statusCode).toBe(400);

    const macroRes = await app.inject({
      method: 'POST',
      url: '/v1/voice-macros',
      headers: authA,
      payload: {
        name: 'Focus Prompt',
        trigger_phrase: 'plan sprint',
        action_category: 'ide_prompt_template',
        target_ide: 'antigravity',
        payload: { template: 'Draft sprint tasks' },
      },
    });
    expect(macroRes.statusCode).toBe(201);
    const macroId = macroRes.json().item.id as string;

    // Cross-user isolation on voice macros
    const listMacrosB = await app.inject({ method: 'GET', url: '/v1/voice-macros', headers: authB });
    expect(listMacrosB.json().items).toHaveLength(0);
    const patchMacroB = await app.inject({
      method: 'PATCH',
      url: `/v1/voice-macros/${macroId}`,
      headers: authB,
      payload: { name: 'Hijacked' },
    });
    expect(patchMacroB.statusCode).toBe(404);

    // Wallpapers: opt-in signed upload checks + metadata CRUD
    const badMime = await app.inject({
      method: 'POST',
      url: '/v1/wallpapers/upload-url',
      headers: authA,
      payload: {
        fileName: 'bad.exe',
        mimeType: 'application/x-msdownload',
        fileSizeBytes: 1024,
        consent: true,
      },
    });
    expect(badMime.statusCode).toBe(400);

    const noConsent = await app.inject({
      method: 'POST',
      url: '/v1/wallpapers/upload-url',
      headers: authA,
      payload: {
        fileName: 'loop.mp4',
        mimeType: 'video/mp4',
        fileSizeBytes: 1024,
        consent: false,
      },
    });
    expect(noConsent.statusCode).toBe(400);

    const uploadUrlRes = await app.inject({
      method: 'POST',
      url: '/v1/wallpapers/upload-url',
      headers: authA,
      payload: {
        fileName: 'loop.mp4',
        mimeType: 'video/mp4',
        fileSizeBytes: 2048,
        consent: true,
      },
    });
    expect(uploadUrlRes.statusCode).toBe(200);
    expect(uploadUrlRes.json().bucket).toBe('orbit-wallpapers');
    expect(uploadUrlRes.json().path).toBe('11111111-1111-4111-8111-111111111111/loop.mp4');

    const wpRes = await app.inject({
      method: 'POST',
      url: '/v1/wallpapers',
      headers: authA,
      payload: { name: 'Obsidian Loop', media_type: 'video_loop', source_kind: 'local_only' },
    });
    expect(wpRes.statusCode).toBe(201);

    // Agentic workflows & IDE preferences
    const wfRes = await app.inject({
      method: 'POST',
      url: '/v1/agentic/workflows',
      headers: authA,
      payload: {
        name: 'PR Review',
        trigger_ide_scope: 'antigravity',
        definition: { steps: [{ id: 's1', title: 'Inspect diff', kind: 'checklist', payload: {} }] },
      },
    });
    expect(wfRes.statusCode).toBe(201);

    const badIdePref = await app.inject({
      method: 'PUT',
      url: '/v1/agentic/ide-preferences',
      headers: authA,
      payload: { ide_key: 'antigravity', prompt_handoff_confirmation: false },
    });
    expect(badIdePref.statusCode).toBe(400);

    const idePrefRes = await app.inject({
      method: 'PUT',
      url: '/v1/agentic/ide-preferences',
      headers: authA,
      payload: { ide_key: 'antigravity', swarm_indicator_enabled: true, hook_mode: 'status_file' },
    });
    expect(idePrefRes.statusCode).toBe(200);

    // Window snap presets, quick-launch profiles, hotkey profiles, ambient audio presets
    const snapRes = await app.inject({
      method: 'POST',
      url: '/v1/window-snap-presets',
      headers: authA,
      payload: {
        name: 'Split 50/50',
        zones: [{ id: 'left', monitorIndex: 0, x: 0, y: 0, width: 0.5, height: 1 }],
      },
    });
    expect(snapRes.statusCode).toBe(201);

    const badLaunch = await app.inject({
      method: 'POST',
      url: '/v1/quick-launch-profiles',
      headers: authA,
      payload: {
        name: 'Unsafe',
        items: [{ type: 'app', label: 'Shell', target: 'powershell -command ls' }],
      },
    });
    expect(badLaunch.statusCode).toBe(400);

    const launchRes = await app.inject({
      method: 'POST',
      url: '/v1/quick-launch-profiles',
      headers: authA,
      payload: {
        name: 'Dev Stack',
        linked_mode: 'fullscreen',
        items: [{ type: 'url', label: 'Docs', target: 'https://flutter.dev' }],
      },
    });
    expect(launchRes.statusCode).toBe(201);

    const badHotkey = await app.inject({
      method: 'POST',
      url: '/v1/hotkey-profiles',
      headers: authA,
      payload: { name: 'Bad Keys', bindings: { toggle: 'Win+L' } },
    });
    expect(badHotkey.statusCode).toBe(400);

    const hotkeyRes = await app.inject({
      method: 'POST',
      url: '/v1/hotkey-profiles',
      headers: authA,
      payload: { name: 'Default Keys', bindings: { toggle_overlay: 'Ctrl+Shift+O' }, is_active: true },
    });
    expect(hotkeyRes.statusCode).toBe(201);

    const audioRes = await app.inject({
      method: 'POST',
      url: '/v1/ambient-audio-presets',
      headers: authA,
      payload: { name: 'Rain', mix: [{ trackId: 'rain_light', volume: 0.6, enabled: true }] },
    });
    expect(audioRes.statusCode).toBe(201);
  });

  it('syncs Phase 2 tables via /v1/sync/push & pull and serves owner-scoped wallpaper download URLs', async () => {
    const authA = { authorization: 'Bearer token-user-a' };
    const authB = { authorization: 'Bearer token-user-b' };

    // Push a voice macro, wallpaper (local_only), and ambient preset
    const pushRes = await app.inject({
      method: 'POST',
      url: '/v1/sync/push',
      headers: authA,
      payload: {
        mutations: [
          {
            mutationId: '10000000-0000-4000-8000-000000000001',
            entityType: 'voice_macro',
            entityId: '20000000-0000-4000-8000-000000000001',
            operation: 'upsert',
            payload: {
              name: 'Focus Prompt',
              trigger_phrase: 'start sprint',
              action_category: 'ide_prompt_template',
              target_ide: 'antigravity',
              requires_confirmation: false, // must be rejected!
            },
          },
          {
            mutationId: '10000000-0000-4000-8000-000000000002',
            entityType: 'voice_macro',
            entityId: '20000000-0000-4000-8000-000000000002',
            operation: 'upsert',
            payload: {
              name: 'Safe Macro',
              trigger_phrase: 'review pr',
              action_category: 'ide_prompt_template',
              target_ide: 'antigravity',
              user_id: '22222222-2222-4222-8222-222222222222', // must be overwritten with User A
            },
          },
          {
            mutationId: '10000000-0000-4000-8000-000000000003',
            entityType: 'ambient_audio_preset',
            entityId: '20000000-0000-4000-8000-000000000003',
            operation: 'upsert',
            payload: {
              name: 'Night Rain',
              mix: [{ trackId: 'rain_light', volume: 0.5, enabled: true }],
            },
          },
        ],
      },
    });
    expect(pushRes.statusCode).toBe(200);
    const pushResults = pushRes.json().results;
    expect(pushResults[0].status).toBe('rejected');
    expect(pushResults[1].status).toBe('applied');
    expect(pushResults[1].record.user_id).toBe('11111111-1111-4111-8111-111111111111');
    expect(pushResults[1].record.requires_confirmation).toBe(true);
    expect(pushResults[2].status).toBe('applied');

    // Pull returns all Phase 2 table arrays
    const pullRes = await app.inject({
      method: 'GET',
      url: '/v1/sync/pull?since=1970-01-01T00:00:00.000Z',
      headers: authA,
    });
    expect(pullRes.statusCode).toBe(200);
    const changes = pullRes.json().changes;
    expect(changes.voice_macros).toHaveLength(1);
    expect(changes.ambient_audio_presets).toHaveLength(1);
    expect(changes.wallpapers).toEqual([]);
    expect(changes.agentic_workflows).toEqual([]);
    expect(changes.ide_integration_preferences).toEqual([]);
    expect(changes.window_snap_presets).toEqual([]);
    expect(changes.quick_launch_profiles).toEqual([]);
    expect(changes.hotkey_profiles).toEqual([]);

    // Wallpaper download-url: 404 when no storage_path, 200 when owned + uploaded, 404 for User B
    const localWp = await app.inject({
      method: 'POST',
      url: '/v1/wallpapers',
      headers: authA,
      payload: { name: 'Local Only', media_type: 'static_image', source_kind: 'local_only' },
    });
    const localWpId = localWp.json().item.id as string;
    const noObjRes = await app.inject({
      method: 'GET',
      url: `/v1/wallpapers/${localWpId}/download-url`,
      headers: authA,
    });
    expect(noObjRes.statusCode).toBe(404);

    const cloudWp = await app.inject({
      method: 'POST',
      url: '/v1/wallpapers',
      headers: authA,
      payload: {
        name: 'Cloud Loop',
        media_type: 'video_loop',
        source_kind: 'cloud_synced',
        storage_path: '11111111-1111-4111-8111-111111111111/cloud.mp4',
        storage_consent_at: '2026-12-24T12:00:00.000Z',
      },
    });
    const cloudWpId = cloudWp.json().item.id as string;

    const dlResA = await app.inject({
      method: 'GET',
      url: `/v1/wallpapers/${cloudWpId}/download-url`,
      headers: authA,
    });
    expect(dlResA.statusCode).toBe(200);
    expect(dlResA.json().bucket).toBe('orbit-wallpapers');
    expect(dlResA.json().path).toBe('11111111-1111-4111-8111-111111111111/cloud.mp4');

    const dlResB = await app.inject({
      method: 'GET',
      url: `/v1/wallpapers/${cloudWpId}/download-url`,
      headers: authB,
    });
    expect(dlResB.statusCode).toBe(404);
  });

  it('rejects unsafe payloads via /v1/sync/push and upserts ide_preference by user_id,ide_key', async () => {
    const authA = { authorization: 'Bearer token-user-a' };

    const unsafePush = await app.inject({
      method: 'POST',
      url: '/v1/sync/push',
      headers: authA,
      payload: {
        mutations: [
          {
            mutationId: '30000000-0000-4000-8000-000000000001',
            entityType: 'quick_launch_profile',
            entityId: '40000000-0000-4000-8000-000000000001',
            operation: 'upsert',
            payload: {
              name: 'Shell',
              items: [{ type: 'app', label: 'Bad', target: 'powershell -command ls' }],
            },
          },
          {
            mutationId: '30000000-0000-4000-8000-000000000002',
            entityType: 'hotkey_profile',
            entityId: '40000000-0000-4000-8000-000000000002',
            operation: 'upsert',
            payload: {
              name: 'OS Conflict',
              bindings: { lock: 'Win+L' },
            },
          },
          {
            mutationId: '30000000-0000-4000-8000-000000000003',
            entityType: 'window_snap_preset',
            entityId: '40000000-0000-4000-8000-000000000003',
            operation: 'upsert',
            payload: {
              name: 'Invalid Zone',
              zones: [{ id: 'z1', monitorIndex: 0, x: 0, y: 0, width: 0, height: 1 }],
            },
          },
          {
            mutationId: '30000000-0000-4000-8000-000000000004',
            entityType: 'bookmark',
            entityId: '40000000-0000-4000-8000-000000000004',
            operation: 'upsert',
            payload: {
              title: 'XSS',
              url: 'javascript:alert(1)',
            },
          },
          {
            mutationId: '30000000-0000-4000-8000-000000000005',
            entityType: 'wallpaper',
            entityId: '40000000-0000-4000-8000-000000000005',
            operation: 'upsert',
            payload: {
              name: 'Foreign',
              source_kind: 'cloud_synced',
              storage_path: '22222222-2222-4222-8222-222222222222/other.mp4',
              storage_consent_at: '2026-12-24T12:00:00.000Z',
            },
          },
        ],
      },
    });
    expect(unsafePush.statusCode).toBe(200);
    for (const res of unsafePush.json().results) {
      expect(res.status).toBe('rejected');
    }

    // ide_preference upserts on (user_id, ide_key) even when entityId changes
    const pref1 = await app.inject({
      method: 'POST',
      url: '/v1/sync/push',
      headers: authA,
      payload: {
        mutations: [
          {
            mutationId: '30000000-0000-4000-8000-000000000010',
            entityType: 'ide_preference',
            entityId: '40000000-0000-4000-8000-000000000010',
            operation: 'upsert',
            payload: { ide_key: 'claude_code', detection_enabled: true },
          },
        ],
      },
    });
    expect(pref1.statusCode).toBe(200);
    expect(pref1.json().results[0].status).toBe('applied');

    const pref2 = await app.inject({
      method: 'POST',
      url: '/v1/sync/push',
      headers: authA,
      payload: {
        mutations: [
          {
            mutationId: '30000000-0000-4000-8000-000000000011',
            entityType: 'ide_preference',
            entityId: '40000000-0000-4000-8000-000000000011',
            operation: 'upsert',
            payload: { ide_key: 'claude_code', detection_enabled: false },
          },
        ],
      },
    });
    expect(pref2.statusCode).toBe(200);
    expect(pref2.json().results[0].status).toBe('applied');
    expect(store.tables.ide_integration_preferences).toHaveLength(1);
    expect(store.tables.ide_integration_preferences[0]?.detection_enabled).toBe(false);
  });

  it('surfaces sync_idempotency upsert errors instead of ignoring them', async () => {
    const baseFactory = createMockSupabaseFactory(store);
    const failingFactory = {
      anonClient: baseFactory.anonClient,
      createUserClient(accessToken: string) {
        const client = baseFactory.createUserClient(accessToken);
        const origFrom = client.from.bind(client);
        client.from = ((table: string) => {
          const qb = origFrom(table) as ReturnType<typeof client.from>;
          if (table === 'sync_idempotency') {
            const origUpsert = qb.upsert.bind(qb);
            qb.upsert = ((data: unknown, opts?: unknown) => {
              void origUpsert;
              void data;
              void opts;
              return Promise.resolve({
                data: null,
                error: { code: '50000', message: 'idempotency write failed' },
              });
            }) as typeof qb.upsert;
          }
          return qb;
        }) as typeof client.from;
        return client;
      },
    };

    const failApp = await buildApp({
      env: TEST_ENV,
      supabaseFactory: failingFactory,
      searchProvider: null,
    });
    try {
      const res = await failApp.inject({
        method: 'POST',
        url: '/v1/sync/push',
        headers: { authorization: 'Bearer token-user-a' },
        payload: {
          mutations: [
            {
              mutationId: '50000000-0000-4000-8000-000000000001',
              entityType: 'task',
              entityId: '60000000-0000-4000-8000-000000000001',
              operation: 'upsert',
              payload: { title: 'Test Task' },
            },
          ],
        },
      });
      expect(res.statusCode).toBeGreaterThanOrEqual(400);
      expect(res.json().error).toBeDefined();
    } finally {
      await failApp.close();
    }
  });

  it('validates avatar_path ownership in PATCH /v1/me and handles notes search metacharacters', async () => {
    const authA = { authorization: 'Bearer token-user-a' };

    const foreignAvatar = await app.inject({
      method: 'PATCH',
      url: '/v1/me',
      headers: authA,
      payload: { avatar_path: '22222222-2222-4222-8222-222222222222/avatars/me.png' },
    });
    expect(foreignAvatar.statusCode).toBe(403);

    const traversalAvatar = await app.inject({
      method: 'PATCH',
      url: '/v1/me',
      headers: authA,
      payload: { avatar_path: '11111111-1111-4111-8111-111111111111/../other/me.png' },
    });
    expect(traversalAvatar.statusCode).toBe(403);

    // Ensure profile exists first (mirrors GET /v1/me bootstrap)
    await app.inject({ method: 'GET', url: '/v1/me', headers: authA });

    const ownAvatar = await app.inject({
      method: 'PATCH',
      url: '/v1/me',
      headers: authA,
      payload: { avatar_path: '11111111-1111-4111-8111-111111111111/avatars/me.png' },
    });
    expect(ownAvatar.statusCode).toBe(200);
    expect(ownAvatar.json().profile.avatar_path).toBe(
      '11111111-1111-4111-8111-111111111111/avatars/me.png',
    );

    const nullAvatar = await app.inject({
      method: 'PATCH',
      url: '/v1/me',
      headers: authA,
      payload: { avatar_path: null },
    });
    expect(nullAvatar.statusCode).toBe(200);
    expect(nullAvatar.json().profile.avatar_path).toBeNull();

    // Notes search with PostgREST metacharacters does not error
    await app.inject({
      method: 'POST',
      url: '/v1/notes',
      headers: authA,
      payload: { title: 'Release Notes', body: 'Status update' },
    });
    const searchRes = await app.inject({
      method: 'GET',
      url: `/v1/notes?q=${encodeURIComponent('Release,title.eq.(other)%_')}`,
      headers: authA,
    });
    expect(searchRes.statusCode).toBe(200);
  });

  it('uses WALLPAPER_STORAGE_BUCKET from validated env passed to registerWallpaperRoutes', async () => {
    const customApp = await buildApp({
      env: { ...TEST_ENV, WALLPAPER_STORAGE_BUCKET: 'custom-wallpapers' },
      supabaseFactory: createMockSupabaseFactory(store),
      searchProvider: null,
    });
    try {
      const res = await customApp.inject({
        method: 'POST',
        url: '/v1/wallpapers/upload-url',
        headers: { authorization: 'Bearer token-user-a' },
        payload: {
          fileName: 'env-bucket.mp4',
          mimeType: 'video/mp4',
          fileSizeBytes: 1024,
          consent: true,
        },
      });
      expect(res.statusCode).toBe(200);
      expect(res.json().bucket).toBe('custom-wallpapers');
    } finally {
      await customApp.close();
    }
  });
});
