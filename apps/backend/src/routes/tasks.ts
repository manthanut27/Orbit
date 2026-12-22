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

const taskPrioritySchema = z.enum(['low', 'medium', 'high', 'urgent']);
const taskStatusSchema = z.enum(['todo', 'in_progress', 'done', 'archived']);

export const taskSchema = z.object({
  id: uuidSchema,
  user_id: uuidSchema,
  title: z.string(),
  description: z.string(),
  priority: taskPrioritySchema,
  status: taskStatusSchema,
  due_at: z.string().nullable(),
  completed_at: z.string().nullable(),
  created_at: z.string(),
  updated_at: z.string(),
  deleted_at: z.string().nullable(),
});

export function registerTaskRoutes(app: FastifyInstance) {
  const r = app.withTypeProvider<ZodTypeProvider>();

  r.get(
    '/v1/tasks',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Tasks'],
        summary: 'List tasks with cursor pagination',
        security: [{ bearerAuth: [] }],
        querystring: paginationQuerySchema.extend({
          status: taskStatusSchema.optional(),
        }),
        response: {
          200: z.object({
            items: z.array(taskSchema),
            nextCursor: z.string().nullable(),
          }),
          401: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      let query = request.supabase
        .from('tasks')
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
      if (error) handleDbError(error, 'Task');

      const items = data ?? [];
      const nextCursor =
        items.length === request.query.limit
          ? (items[items.length - 1]?.updated_at ?? null)
          : null;

      return { items, nextCursor };
    },
  );

  r.post(
    '/v1/tasks',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Tasks'],
        summary: 'Create a task',
        security: [{ bearerAuth: [] }],
        body: z.object({
          id: uuidSchema.optional(),
          title: z.string().min(1).max(500),
          description: z.string().max(10000).default(''),
          priority: taskPrioritySchema.default('medium'),
          status: taskStatusSchema.default('todo'),
          due_at: isoDateTimeSchema.nullable().optional(),
        }),
        response: {
          201: z.object({ item: taskSchema }),
          400: errorEnvelopeSchema,
          401: errorEnvelopeSchema,
        },
      },
    },
    async (request, reply) => {
      const payload = {
        ...(request.body.id ? { id: request.body.id } : {}),
        user_id: request.user.id,
        title: request.body.title,
        description: request.body.description,
        priority: request.body.priority,
        status: request.body.status,
        due_at: request.body.due_at ?? null,
        completed_at: request.body.status === 'done' ? new Date().toISOString() : null,
      };

      const { data, error } = await request.supabase
        .from('tasks')
        .insert(payload)
        .select('*')
        .single();

      if (error) handleDbError(error, 'Task');
      return reply.code(201).send({ item: data });
    },
  );

  r.patch(
    '/v1/tasks/:id',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Tasks'],
        summary: 'Update a task',
        security: [{ bearerAuth: [] }],
        params: idParamSchema,
        body: z.object({
          title: z.string().min(1).max(500).optional(),
          description: z.string().max(10000).optional(),
          priority: taskPrioritySchema.optional(),
          status: taskStatusSchema.optional(),
          due_at: isoDateTimeSchema.nullable().optional(),
          completed_at: isoDateTimeSchema.nullable().optional(),
        }),
        response: {
          200: z.object({ item: taskSchema }),
          404: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      const updates: Record<string, unknown> = { ...request.body };
      if (request.body.status === 'done' && request.body.completed_at === undefined) {
        updates.completed_at = new Date().toISOString();
      } else if (request.body.status && request.body.status !== 'done' && request.body.completed_at === undefined) {
        updates.completed_at = null;
      }

      const { data, error } = await request.supabase
        .from('tasks')
        .update(updates)
        .eq('id', request.params.id)
        .eq('user_id', request.user.id)
        .is('deleted_at', null)
        .select('*')
        .maybeSingle();

      if (error) handleDbError(error, 'Task');
      return { item: assertFound(data, 'Task') };
    },
  );

  r.delete(
    '/v1/tasks/:id',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Tasks'],
        summary: 'Soft-delete a task (tombstone)',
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
        .from('tasks')
        .update({ deleted_at: new Date().toISOString() })
        .eq('id', request.params.id)
        .eq('user_id', request.user.id)
        .is('deleted_at', null)
        .select('id')
        .maybeSingle();

      if (error) handleDbError(error, 'Task');
      assertFound(data, 'Task');
      return { deleted: true as const, id: request.params.id };
    },
  );
}
