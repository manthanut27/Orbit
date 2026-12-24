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
import {
  createWindowSnapPresetSchema,
  updateWindowSnapPresetSchema,
  windowSnapPresetSchema,
} from '../schemas/orbitFeatures.js';

export function registerWindowSnapPresetRoutes(app: FastifyInstance) {
  const r = app.withTypeProvider<ZodTypeProvider>();

  r.get(
    '/v1/window-snap-presets',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Window Snap Presets'],
        summary: 'List window snap presets',
        security: [{ bearerAuth: [] }],
        querystring: paginationQuerySchema,
        response: {
          200: z.object({
            items: z.array(windowSnapPresetSchema),
            nextCursor: z.string().nullable(),
          }),
          401: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      let query = request.supabase
        .from('window_snap_presets')
        .select('*')
        .eq('user_id', request.user.id)
        .order('updated_at', { ascending: false })
        .limit(request.query.limit);

      if (!request.query.includeDeleted) query = query.is('deleted_at', null);
      if (request.query.cursor) query = query.lt('updated_at', request.query.cursor);

      const { data, error } = await query;
      if (error) handleDbError(error, 'Window snap preset');

      const items = data ?? [];
      return { items, nextCursor: getNextCursor(items, request.query.limit) };
    },
  );

  r.post(
    '/v1/window-snap-presets',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Window Snap Presets'],
        summary: 'Create a window snap preset',
        security: [{ bearerAuth: [] }],
        body: createWindowSnapPresetSchema,
        response: {
          201: z.object({ item: windowSnapPresetSchema }),
          400: errorEnvelopeSchema,
        },
      },
    },
    async (request, reply) => {
      const { data, error } = await request.supabase
        .from('window_snap_presets')
        .insert({
          ...(request.body.id ? { id: request.body.id } : {}),
          user_id: request.user.id,
          name: request.body.name,
          monitor_count_hint: request.body.monitor_count_hint ?? null,
          zones: request.body.zones,
          is_enabled: request.body.is_enabled,
        })
        .select('*')
        .single();

      if (error) handleDbError(error, 'Window snap preset');
      return reply.code(201).send({ item: data });
    },
  );

  r.patch(
    '/v1/window-snap-presets/:id',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Window Snap Presets'],
        summary: 'Update a window snap preset',
        security: [{ bearerAuth: [] }],
        params: idParamSchema,
        body: updateWindowSnapPresetSchema,
        response: {
          200: z.object({ item: windowSnapPresetSchema }),
          404: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      const { data, error } = await request.supabase
        .from('window_snap_presets')
        .update(request.body)
        .eq('id', request.params.id)
        .eq('user_id', request.user.id)
        .is('deleted_at', null)
        .select('*')
        .maybeSingle();

      if (error) handleDbError(error, 'Window snap preset');
      return { item: assertFound(data, 'Window snap preset') };
    },
  );

  r.delete(
    '/v1/window-snap-presets/:id',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Window Snap Presets'],
        summary: 'Soft-delete a window snap preset',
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
        .from('window_snap_presets')
        .update({ deleted_at: new Date().toISOString() })
        .eq('id', request.params.id)
        .eq('user_id', request.user.id)
        .is('deleted_at', null)
        .select('id')
        .maybeSingle();

      if (error) handleDbError(error, 'Window snap preset');
      assertFound(data, 'Window snap preset');
      return { deleted: true as const, id: request.params.id };
    },
  );
}
