import type { FastifyInstance } from 'fastify';
import type { ZodTypeProvider } from 'fastify-type-provider-zod';
import { z } from 'zod';
import { assertFound, handleDbError } from '../lib/db.js';
import {
  errorEnvelopeSchema,
  idParamSchema,
  paginationQuerySchema,
  uuidSchema,
} from '../schemas/common.js';

const shortcutTypeSchema = z.enum(['app', 'file', 'folder', 'url']);

export const shortcutSchema = z.object({
  id: uuidSchema,
  user_id: uuidSchema,
  type: shortcutTypeSchema,
  label: z.string(),
  target: z.string(),
  icon_meta: z.record(z.unknown()).nullable(),
  sort_order: z.number().int(),
  created_at: z.string(),
  updated_at: z.string(),
  deleted_at: z.string().nullable(),
});

export function registerShortcutRoutes(app: FastifyInstance) {
  const r = app.withTypeProvider<ZodTypeProvider>();

  r.get(
    '/v1/shortcuts',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Shortcuts & Bookmarks'],
        summary: 'List shortcuts',
        security: [{ bearerAuth: [] }],
        querystring: paginationQuerySchema,
        response: {
          200: z.object({
            items: z.array(shortcutSchema),
            nextCursor: z.string().nullable(),
          }),
          401: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      let query = request.supabase
        .from('shortcuts')
        .select('*')
        .eq('user_id', request.user.id)
        .order('sort_order', { ascending: true })
        .order('updated_at', { ascending: false })
        .limit(request.query.limit);

      if (!request.query.includeDeleted) {
        query = query.is('deleted_at', null);
      }
      if (request.query.cursor) {
        query = query.lt('updated_at', request.query.cursor);
      }

      const { data, error } = await query;
      if (error) handleDbError(error, 'Shortcut');

      const items = data ?? [];
      const nextCursor =
        items.length === request.query.limit
          ? (items[items.length - 1]?.updated_at ?? null)
          : null;

      return { items, nextCursor };
    },
  );

  r.post(
    '/v1/shortcuts',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Shortcuts & Bookmarks'],
        summary: 'Create a shortcut',
        security: [{ bearerAuth: [] }],
        body: z.object({
          id: uuidSchema.optional(),
          type: shortcutTypeSchema,
          label: z.string().min(1).max(150),
          target: z.string().min(1).max(2048),
          icon_meta: z.record(z.unknown()).nullable().optional(),
          sort_order: z.number().int().default(0),
        }),
        response: {
          201: z.object({ item: shortcutSchema }),
          400: errorEnvelopeSchema,
        },
      },
    },
    async (request, reply) => {
      const { data, error } = await request.supabase
        .from('shortcuts')
        .insert({
          ...(request.body.id ? { id: request.body.id } : {}),
          user_id: request.user.id,
          type: request.body.type,
          label: request.body.label,
          target: request.body.target,
          icon_meta: request.body.icon_meta ?? null,
          sort_order: request.body.sort_order,
        })
        .select('*')
        .single();

      if (error) handleDbError(error, 'Shortcut');
      return reply.code(201).send({ item: data });
    },
  );

  r.patch(
    '/v1/shortcuts/:id',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Shortcuts & Bookmarks'],
        summary: 'Update a shortcut',
        security: [{ bearerAuth: [] }],
        params: idParamSchema,
        body: z.object({
          type: shortcutTypeSchema.optional(),
          label: z.string().min(1).max(150).optional(),
          target: z.string().min(1).max(2048).optional(),
          icon_meta: z.record(z.unknown()).nullable().optional(),
          sort_order: z.number().int().optional(),
        }),
        response: {
          200: z.object({ item: shortcutSchema }),
          404: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      const { data, error } = await request.supabase
        .from('shortcuts')
        .update(request.body)
        .eq('id', request.params.id)
        .eq('user_id', request.user.id)
        .is('deleted_at', null)
        .select('*')
        .maybeSingle();

      if (error) handleDbError(error, 'Shortcut');
      return { item: assertFound(data, 'Shortcut') };
    },
  );

  r.delete(
    '/v1/shortcuts/:id',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Shortcuts & Bookmarks'],
        summary: 'Soft-delete a shortcut',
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
        .from('shortcuts')
        .update({ deleted_at: new Date().toISOString() })
        .eq('id', request.params.id)
        .eq('user_id', request.user.id)
        .is('deleted_at', null)
        .select('id')
        .maybeSingle();

      if (error) handleDbError(error, 'Shortcut');
      assertFound(data, 'Shortcut');
      return { deleted: true as const, id: request.params.id };
    },
  );
}
