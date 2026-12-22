import type { FastifyInstance } from 'fastify';
import type { ZodTypeProvider } from 'fastify-type-provider-zod';
import { z } from 'zod';
import { assertFound, handleDbError } from '../lib/db.js';
import {
  errorEnvelopeSchema,
  idParamSchema,
  isoDateTimeSchema,
  paginationQuerySchema,
  uuidSchema,
} from '../schemas/common.js';

const reminderStatusSchema = z.enum(['pending', 'delivered', 'dismissed', 'completed']);

export const reminderSchema = z.object({
  id: uuidSchema,
  user_id: uuidSchema,
  title: z.string(),
  scheduled_at: z.string(),
  recurrence: z.record(z.unknown()).nullable(),
  status: reminderStatusSchema,
  delivered_at: z.string().nullable(),
  created_at: z.string(),
  updated_at: z.string(),
  deleted_at: z.string().nullable(),
});

export function registerReminderRoutes(app: FastifyInstance) {
  const r = app.withTypeProvider<ZodTypeProvider>();

  r.get(
    '/v1/reminders',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Reminders'],
        summary: 'List reminders',
        security: [{ bearerAuth: [] }],
        querystring: paginationQuerySchema.extend({
          status: reminderStatusSchema.optional(),
        }),
        response: {
          200: z.object({
            items: z.array(reminderSchema),
            nextCursor: z.string().nullable(),
          }),
          401: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      let query = request.supabase
        .from('reminders')
        .select('*')
        .eq('user_id', request.user.id)
        .order('updated_at', { ascending: false })
        .limit(request.query.limit);

      if (!request.query.includeDeleted) {
        query = query.is('deleted_at', null);
      }
      if (request.query.status) {
        query = query.eq('status', request.query.status);
      }
      if (request.query.cursor) {
        query = query.lt('updated_at', request.query.cursor);
      }

      const { data, error } = await query;
      if (error) handleDbError(error, 'Reminder');

      const items = data ?? [];
      const nextCursor =
        items.length === request.query.limit
          ? (items[items.length - 1]?.updated_at ?? null)
          : null;

      return { items, nextCursor };
    },
  );

  r.post(
    '/v1/reminders',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Reminders'],
        summary: 'Create a reminder',
        security: [{ bearerAuth: [] }],
        body: z.object({
          id: uuidSchema.optional(),
          title: z.string().min(1).max(500),
          scheduled_at: isoDateTimeSchema,
          recurrence: z.record(z.unknown()).nullable().optional(),
          status: reminderStatusSchema.default('pending'),
        }),
        response: {
          201: z.object({ item: reminderSchema }),
          400: errorEnvelopeSchema,
        },
      },
    },
    async (request, reply) => {
      const { data, error } = await request.supabase
        .from('reminders')
        .insert({
          ...(request.body.id ? { id: request.body.id } : {}),
          user_id: request.user.id,
          title: request.body.title,
          scheduled_at: request.body.scheduled_at,
          recurrence: request.body.recurrence ?? null,
          status: request.body.status,
        })
        .select('*')
        .single();

      if (error) handleDbError(error, 'Reminder');
      return reply.code(201).send({ item: data });
    },
  );

  r.patch(
    '/v1/reminders/:id',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Reminders'],
        summary: 'Update a reminder',
        security: [{ bearerAuth: [] }],
        params: idParamSchema,
        body: z.object({
          title: z.string().min(1).max(500).optional(),
          scheduled_at: isoDateTimeSchema.optional(),
          recurrence: z.record(z.unknown()).nullable().optional(),
          status: reminderStatusSchema.optional(),
          delivered_at: isoDateTimeSchema.nullable().optional(),
        }),
        response: {
          200: z.object({ item: reminderSchema }),
          404: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      const { data, error } = await request.supabase
        .from('reminders')
        .update(request.body)
        .eq('id', request.params.id)
        .eq('user_id', request.user.id)
        .is('deleted_at', null)
        .select('*')
        .maybeSingle();

      if (error) handleDbError(error, 'Reminder');
      return { item: assertFound(data, 'Reminder') };
    },
  );

  r.delete(
    '/v1/reminders/:id',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Reminders'],
        summary: 'Soft-delete a reminder',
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
        .from('reminders')
        .update({ deleted_at: new Date().toISOString() })
        .eq('id', request.params.id)
        .eq('user_id', request.user.id)
        .is('deleted_at', null)
        .select('id')
        .maybeSingle();

      if (error) handleDbError(error, 'Reminder');
      assertFound(data, 'Reminder');
      return { deleted: true as const, id: request.params.id };
    },
  );
}
