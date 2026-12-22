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

export const bookmarkSchema = z.object({
  id: uuidSchema,
  user_id: uuidSchema,
  title: z.string(),
  url: z.string(),
  tags: z.array(z.string()),
  sort_order: z.number().int(),
  created_at: z.string(),
  updated_at: z.string(),
  deleted_at: z.string().nullable(),
});

const httpUrlSchema = z
  .string()
  .url()
  .max(2048)
  .refine((u) => u.startsWith('http://') || u.startsWith('https://'), {
    message: 'URL must use http or https protocol',
  });

export function registerBookmarkRoutes(app: FastifyInstance) {
  const r = app.withTypeProvider<ZodTypeProvider>();

  r.get(
    '/v1/bookmarks',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Shortcuts & Bookmarks'],
        summary: 'List bookmarks',
        security: [{ bearerAuth: [] }],
        querystring: paginationQuerySchema,
        response: {
          200: z.object({
            items: z.array(bookmarkSchema),
            nextCursor: z.string().nullable(),
          }),
          401: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      let query = request.supabase
        .from('bookmarks')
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
      if (error) handleDbError(error, 'Bookmark');

      const items = data ?? [];
      const nextCursor =
        items.length === request.query.limit
          ? (items[items.length - 1]?.updated_at ?? null)
          : null;

      return { items, nextCursor };
    },
  );

  r.post(
    '/v1/bookmarks',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Shortcuts & Bookmarks'],
        summary: 'Create a bookmark',
        security: [{ bearerAuth: [] }],
        body: z.object({
          id: uuidSchema.optional(),
          title: z.string().min(1).max(250),
          url: httpUrlSchema,
          tags: z.array(z.string().max(50)).max(25).default([]),
          sort_order: z.number().int().default(0),
        }),
        response: {
          201: z.object({ item: bookmarkSchema }),
          400: errorEnvelopeSchema,
        },
      },
    },
    async (request, reply) => {
      const { data, error } = await request.supabase
        .from('bookmarks')
        .insert({
          ...(request.body.id ? { id: request.body.id } : {}),
          user_id: request.user.id,
          title: request.body.title,
          url: request.body.url,
          tags: request.body.tags,
          sort_order: request.body.sort_order,
        })
        .select('*')
        .single();

      if (error) handleDbError(error, 'Bookmark');
      return reply.code(201).send({ item: data });
    },
  );

  r.patch(
    '/v1/bookmarks/:id',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Shortcuts & Bookmarks'],
        summary: 'Update a bookmark',
        security: [{ bearerAuth: [] }],
        params: idParamSchema,
        body: z.object({
          title: z.string().min(1).max(250).optional(),
          url: httpUrlSchema.optional(),
          tags: z.array(z.string().max(50)).max(25).optional(),
          sort_order: z.number().int().optional(),
        }),
        response: {
          200: z.object({ item: bookmarkSchema }),
          404: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      const { data, error } = await request.supabase
        .from('bookmarks')
        .update(request.body)
        .eq('id', request.params.id)
        .eq('user_id', request.user.id)
        .is('deleted_at', null)
        .select('*')
        .maybeSingle();

      if (error) handleDbError(error, 'Bookmark');
      return { item: assertFound(data, 'Bookmark') };
    },
  );

  r.delete(
    '/v1/bookmarks/:id',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Shortcuts & Bookmarks'],
        summary: 'Soft-delete a bookmark',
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
        .from('bookmarks')
        .update({ deleted_at: new Date().toISOString() })
        .eq('id', request.params.id)
        .eq('user_id', request.user.id)
        .is('deleted_at', null)
        .select('id')
        .maybeSingle();

      if (error) handleDbError(error, 'Bookmark');
      assertFound(data, 'Bookmark');
      return { deleted: true as const, id: request.params.id };
    },
  );
}
