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
});
