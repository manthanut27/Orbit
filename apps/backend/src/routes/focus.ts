import type { FastifyInstance } from 'fastify';
import type { ZodTypeProvider } from 'fastify-type-provider-zod';
import { z } from 'zod';
import { assertFound, handleDbError } from '../lib/db.js';
import {
  errorEnvelopeSchema,
  idParamSchema,
  isoDateOnlySchema,
  isoDateTimeSchema,
  paginationQuerySchema,
  uuidSchema,
} from '../schemas/common.js';

const sessionTypeSchema = z.enum([
  'pomodoro',
  'short_break',
  'long_break',
  'stopwatch',
  'countdown',
]);

const sessionStatusSchema = z.enum(['active', 'paused', 'completed', 'cancelled']);

export const focusSessionSchema = z.object({
  id: uuidSchema,
  user_id: uuidSchema,
  session_type: sessionTypeSchema,
  planned_seconds: z.number().int().nullable(),
  actual_seconds: z.number().int(),
  started_at: z.string(),
  ended_at: z.string().nullable(),
  status: sessionStatusSchema,
  created_at: z.string(),
  updated_at: z.string(),
});

export interface AnalyticsSummary {
  from: string;
  to: string;
  tasksCompleted: number;
  focusMinutes: number;
  focusSessionsCompleted: number;
  habitCompletions: number;
}

export function computeAnalyticsSummary(
  from: string,
  to: string,
  tasks: Array<{ completed_at: string | null }>,
  sessions: Array<{ actual_seconds: number; status: string }>,
  habitEntries: Array<{ completed: boolean }>,
): AnalyticsSummary {
  const tasksCompleted = tasks.filter((t) => Boolean(t.completed_at)).length;
  const completedSessions = sessions.filter((s) => s.status === 'completed');
  const totalSeconds = completedSessions.reduce((acc, s) => acc + (s.actual_seconds || 0), 0);
  const habitCompletions = habitEntries.filter((h) => h.completed).length;

  return {
    from,
    to,
    tasksCompleted,
    focusMinutes: Math.round(totalSeconds / 60),
    focusSessionsCompleted: completedSessions.length,
    habitCompletions,
  };
}

export function registerFocusRoutes(app: FastifyInstance) {
  const r = app.withTypeProvider<ZodTypeProvider>();

  r.get(
    '/v1/focus/sessions',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Focus & Analytics'],
        summary: 'List focus sessions',
        security: [{ bearerAuth: [] }],
        querystring: paginationQuerySchema,
        response: {
          200: z.object({
            items: z.array(focusSessionSchema),
            nextCursor: z.string().nullable(),
          }),
          401: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      let query = request.supabase
        .from('focus_sessions')
        .select('*')
        .eq('user_id', request.user.id)
        .order('updated_at', { ascending: false })
        .limit(request.query.limit);

      if (request.query.cursor) {
        query = query.lt('updated_at', request.query.cursor);
      }

      const { data, error } = await query;
      if (error) handleDbError(error, 'Focus session');

      const items = data ?? [];
      const nextCursor =
        items.length === request.query.limit
          ? (items[items.length - 1]?.updated_at ?? null)
          : null;

      return { items, nextCursor };
    },
  );

  r.post(
    '/v1/focus/sessions',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Focus & Analytics'],
        summary: 'Create/record a focus session',
        security: [{ bearerAuth: [] }],
        body: z.object({
          id: uuidSchema.optional(),
          session_type: sessionTypeSchema,
          planned_seconds: z.number().int().min(0).max(86400).nullable().optional(),
          actual_seconds: z.number().int().min(0).max(86400).default(0),
          started_at: isoDateTimeSchema,
          ended_at: isoDateTimeSchema.nullable().optional(),
          status: sessionStatusSchema.default('active'),
        }),
        response: {
          201: z.object({ item: focusSessionSchema }),
          400: errorEnvelopeSchema,
        },
      },
    },
    async (request, reply) => {
      const { data, error } = await request.supabase
        .from('focus_sessions')
        .insert({
          ...(request.body.id ? { id: request.body.id } : {}),
          user_id: request.user.id,
          session_type: request.body.session_type,
          planned_seconds: request.body.planned_seconds ?? null,
          actual_seconds: request.body.actual_seconds,
          started_at: request.body.started_at,
          ended_at: request.body.ended_at ?? null,
          status: request.body.status,
        })
        .select('*')
        .single();

      if (error) handleDbError(error, 'Focus session');
      return reply.code(201).send({ item: data });
    },
  );

  r.patch(
    '/v1/focus/sessions/:id',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Focus & Analytics'],
        summary: 'Update a focus session',
        security: [{ bearerAuth: [] }],
        params: idParamSchema,
        body: z.object({
          actual_seconds: z.number().int().min(0).max(86400).optional(),
          ended_at: isoDateTimeSchema.nullable().optional(),
          status: sessionStatusSchema.optional(),
        }),
        response: {
          200: z.object({ item: focusSessionSchema }),
          404: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      const { data, error } = await request.supabase
        .from('focus_sessions')
        .update(request.body)
        .eq('id', request.params.id)
        .eq('user_id', request.user.id)
        .select('*')
        .maybeSingle();

      if (error) handleDbError(error, 'Focus session');
      return { item: assertFound(data, 'Focus session') };
    },
  );

  r.get(
    '/v1/analytics/summary',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Focus & Analytics'],
        summary: 'Get productivity analytics summary for a date range',
        security: [{ bearerAuth: [] }],
        querystring: z.object({
          from: isoDateOnlySchema.optional(),
          to: isoDateOnlySchema.optional(),
        }),
        response: {
          200: z.object({
            from: z.string(),
            to: z.string(),
            tasksCompleted: z.number().int(),
            focusMinutes: z.number().int(),
            focusSessionsCompleted: z.number().int(),
            habitCompletions: z.number().int(),
          }),
          401: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      const now = new Date();
      const defaultFrom = new Date(now.getTime() - 7 * 86400000).toISOString().slice(0, 10);
      const defaultTo = now.toISOString().slice(0, 10);
      const from = request.query.from ?? defaultFrom;
      const to = request.query.to ?? defaultTo;
      const fromIso = `${from}T00:00:00.000Z`;
      const toIso = `${to}T23:59:59.999Z`;

      const [tasksRes, sessionsRes, habitsRes] = await Promise.all([
        request.supabase
          .from('tasks')
          .select('completed_at')
          .eq('user_id', request.user.id)
          .is('deleted_at', null)
          .gte('completed_at', fromIso)
          .lte('completed_at', toIso),
        request.supabase
          .from('focus_sessions')
          .select('actual_seconds, status')
          .eq('user_id', request.user.id)
          .gte('started_at', fromIso)
          .lte('started_at', toIso),
        request.supabase
          .from('habit_entries')
          .select('completed')
          .eq('user_id', request.user.id)
          .gte('entry_date', from)
          .lte('entry_date', to),
      ]);

      if (tasksRes.error) handleDbError(tasksRes.error, 'Tasks');
      if (sessionsRes.error) handleDbError(sessionsRes.error, 'Focus sessions');
      if (habitsRes.error) handleDbError(habitsRes.error, 'Habit entries');

      return computeAnalyticsSummary(
        from,
        to,
        tasksRes.data ?? [],
        sessionsRes.data ?? [],
        habitsRes.data ?? [],
      );
    },
  );
}
