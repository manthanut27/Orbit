import type { FastifyInstance } from 'fastify';
import type { ZodTypeProvider } from 'fastify-type-provider-zod';
import { z } from 'zod';
import { assertFound, getNextCursor, handleDbError } from '../lib/db.js';
import {
  errorEnvelopeSchema,
  idParamSchema,
  paginationQuerySchema,
  uuidSchema,
} from '../schemas/common.js';

export const noteSchema = z.object({
  id: uuidSchema,
  user_id: uuidSchema,
  title: z.string(),
  body: z.string(),
  tags: z.array(z.string()),
  created_at: z.string(),
  updated_at: z.string(),
  deleted_at: z.string().nullable(),
});

export function sanitizePostgrestSearchTerm(raw: string): string {
  return raw
    .replace(/[\\]/g, '\\\\')
    .replace(/[%_]/g, '\\$&')
    .replace(/[,.()]/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

export function registerNoteRoutes(app: FastifyInstance) {
  const r = app.withTypeProvider<ZodTypeProvider>();

  r.get(
    '/v1/notes',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Notes'],
        summary: 'List notes with optional search and cursor pagination',
        security: [{ bearerAuth: [] }],
        querystring: paginationQuerySchema.extend({
          q: z.string().max(200).optional(),
        }),
        response: {
          200: z.object({
            items: z.array(noteSchema),
            nextCursor: z.string().nullable(),
          }),
          401: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      let query = request.supabase
        .from('notes')
        .select('*')
        .eq('user_id', request.user.id)
        .order('updated_at', { ascending: false })
        .limit(request.query.limit);

      if (!request.query.includeDeleted) {
        query = query.is('deleted_at', null);
      }
      if (request.query.q) {
        const sanitized = sanitizePostgrestSearchTerm(request.query.q);
        if (sanitized) {
          query = query.or(`title.ilike.%${sanitized}%,body.ilike.%${sanitized}%`);
        }
      }
      if (request.query.cursor) {
        query = query.lt('updated_at', request.query.cursor);
      }

      const { data, error } = await query;
      if (error) handleDbError(error, 'Note');

      const items = data ?? [];
      return { items, nextCursor: getNextCursor(items, request.query.limit) };
    },
  );

  r.post(
    '/v1/notes',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Notes'],
        summary: 'Create a note',
        security: [{ bearerAuth: [] }],
        body: z.object({
          id: uuidSchema.optional(),
          title: z.string().max(500).default(''),
          body: z.string().max(100000).default(''),
          tags: z.array(z.string().max(50)).max(25).default([]),
        }),
        response: {
          201: z.object({ item: noteSchema }),
          400: errorEnvelopeSchema,
        },
      },
    },
    async (request, reply) => {
      const { data, error } = await request.supabase
        .from('notes')
        .insert({
          ...(request.body.id ? { id: request.body.id } : {}),
          user_id: request.user.id,
          title: request.body.title,
          body: request.body.body,
          tags: request.body.tags,
        })
        .select('*')
        .single();

      if (error) handleDbError(error, 'Note');
      return reply.code(201).send({ item: data });
    },
  );

  r.patch(
    '/v1/notes/:id',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Notes'],
        summary: 'Update a note',
        security: [{ bearerAuth: [] }],
        params: idParamSchema,
        body: z.object({
          title: z.string().max(500).optional(),
          body: z.string().max(100000).optional(),
          tags: z.array(z.string().max(50)).max(25).optional(),
        }),
        response: {
          200: z.object({ item: noteSchema }),
          404: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      const { data, error } = await request.supabase
        .from('notes')
        .update(request.body)
        .eq('id', request.params.id)
        .eq('user_id', request.user.id)
        .is('deleted_at', null)
        .select('*')
        .maybeSingle();

      if (error) handleDbError(error, 'Note');
      return { item: assertFound(data, 'Note') };
    },
  );

  r.delete(
    '/v1/notes/:id',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Notes'],
        summary: 'Soft-delete a note',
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
        .from('notes')
        .update({ deleted_at: new Date().toISOString() })
        .eq('id', request.params.id)
        .eq('user_id', request.user.id)
        .is('deleted_at', null)
        .select('id')
        .maybeSingle();

      if (error) handleDbError(error, 'Note');
      assertFound(data, 'Note');
      return { deleted: true as const, id: request.params.id };
    },
  );
}
