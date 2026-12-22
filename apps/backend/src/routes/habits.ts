import type { FastifyInstance } from 'fastify';
import type { ZodTypeProvider } from 'fastify-type-provider-zod';
import { z } from 'zod';
import { assertFound, handleDbError } from '../lib/db.js';
import {
  errorEnvelopeSchema,
  idParamSchema,
  isoDateOnlySchema,
  paginationQuerySchema,
  uuidSchema,
} from '../schemas/common.js';

export const habitSchema = z.object({
  id: uuidSchema,
  user_id: uuidSchema,
  title: z.string(),
  schedule: z.record(z.unknown()),
  is_active: z.boolean(),
  created_at: z.string(),
  updated_at: z.string(),
  deleted_at: z.string().nullable(),
});

export const habitEntrySchema = z.object({
  id: uuidSchema,
  user_id: uuidSchema,
  habit_id: uuidSchema,
  entry_date: z.string(),
  completed: z.boolean(),
  created_at: z.string(),
  updated_at: z.string(),
});

export function registerHabitRoutes(app: FastifyInstance) {
  const r = app.withTypeProvider<ZodTypeProvider>();

  r.get(
    '/v1/habits',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Habits'],
        summary: 'List habits',
        security: [{ bearerAuth: [] }],
        querystring: paginationQuerySchema,
        response: {
          200: z.object({
            items: z.array(habitSchema),
            nextCursor: z.string().nullable(),
          }),
          401: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      let query = request.supabase
        .from('habits')
        .select('*')
        .eq('user_id', request.user.id)
        .order('updated_at', { ascending: false })
        .limit(request.query.limit);

      if (!request.query.includeDeleted) {
        query = query.is('deleted_at', null);
      }
      if (request.query.cursor) {
        query = query.lt('updated_at', request.query.cursor);
      }

      const { data, error } = await query;
      if (error) handleDbError(error, 'Habit');

      const items = data ?? [];
      const nextCursor =
        items.length === request.query.limit
          ? (items[items.length - 1]?.updated_at ?? null)
          : null;

      return { items, nextCursor };
    },
  );

  r.post(
    '/v1/habits',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Habits'],
        summary: 'Create a habit',
        security: [{ bearerAuth: [] }],
        body: z.object({
          id: uuidSchema.optional(),
          title: z.string().min(1).max(250),
          schedule: z.record(z.unknown()).default({ frequency: 'daily' }),
          is_active: z.boolean().default(true),
        }),
        response: {
          201: z.object({ item: habitSchema }),
          400: errorEnvelopeSchema,
        },
      },
    },
    async (request, reply) => {
      const { data, error } = await request.supabase
        .from('habits')
        .insert({
          ...(request.body.id ? { id: request.body.id } : {}),
          user_id: request.user.id,
          title: request.body.title,
          schedule: request.body.schedule,
          is_active: request.body.is_active,
        })
        .select('*')
        .single();

      if (error) handleDbError(error, 'Habit');
      return reply.code(201).send({ item: data });
    },
  );

  r.patch(
    '/v1/habits/:id',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Habits'],
        summary: 'Update a habit',
        security: [{ bearerAuth: [] }],
        params: idParamSchema,
        body: z.object({
          title: z.string().min(1).max(250).optional(),
          schedule: z.record(z.unknown()).optional(),
          is_active: z.boolean().optional(),
        }),
        response: {
          200: z.object({ item: habitSchema }),
          404: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      const { data, error } = await request.supabase
        .from('habits')
        .update(request.body)
        .eq('id', request.params.id)
        .eq('user_id', request.user.id)
        .is('deleted_at', null)
        .select('*')
        .maybeSingle();

      if (error) handleDbError(error, 'Habit');
      return { item: assertFound(data, 'Habit') };
    },
  );

  r.delete(
    '/v1/habits/:id',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Habits'],
        summary: 'Soft-delete a habit',
        security: [{ bearerAuth: [] }],
        params: idParamSchema,
        response: {
          200: z.object({ deleted: z.literal(true), id: uuidSchema }),
          404: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      const { data, error } = await request.supabase
        .from('habits')
        .update({ deleted_at: new Date().toISOString() })
        .eq('id', request.params.id)
        .eq('user_id', request.user.id)
        .is('deleted_at', null)
        .select('id')
        .maybeSingle();

      if (error) handleDbError(error, 'Habit');
      assertFound(data, 'Habit');
      return { deleted: true as const, id: request.params.id };
    },
  );

  r.get(
    '/v1/habits/:id/entries',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Habits'],
        summary: 'List entries for a habit',
        security: [{ bearerAuth: [] }],
        params: idParamSchema,
        querystring: z.object({
          from: isoDateOnlySchema.optional(),
          to: isoDateOnlySchema.optional(),
        }),
        response: {
          200: z.object({ items: z.array(habitEntrySchema) }),
          401: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      let query = request.supabase
        .from('habit_entries')
        .select('*')
        .eq('user_id', request.user.id)
        .eq('habit_id', request.params.id)
        .order('entry_date', { ascending: false });

      if (request.query.from) query = query.gte('entry_date', request.query.from);
      if (request.query.to) query = query.lte('entry_date', request.query.to);

      const { data, error } = await query;
      if (error) handleDbError(error, 'Habit entry');
      return { items: data ?? [] };
    },
  );

  r.put(
    '/v1/habits/:id/entries/:date',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Habits'],
        summary: 'Upsert a habit completion entry for a date (idempotent)',
        security: [{ bearerAuth: [] }],
        params: z.object({
          id: uuidSchema,
          date: isoDateOnlySchema,
        }),
        body: z.object({
          completed: z.boolean().default(true),
        }),
        response: {
          200: z.object({ item: habitEntrySchema }),
          404: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      const { data: habit, error: habitErr } = await request.supabase
        .from('habits')
        .select('id')
        .eq('id', request.params.id)
        .eq('user_id', request.user.id)
        .is('deleted_at', null)
        .maybeSingle();

      if (habitErr) handleDbError(habitErr, 'Habit');
      assertFound(habit, 'Habit');

      const { data, error } = await request.supabase
        .from('habit_entries')
        .upsert(
          {
            user_id: request.user.id,
            habit_id: request.params.id,
            entry_date: request.params.date,
            completed: request.body.completed,
          },
          { onConflict: 'user_id,habit_id,entry_date' },
        )
        .select('*')
        .single();

      if (error) handleDbError(error, 'Habit entry');
      return { item: data };
    },
  );
}
