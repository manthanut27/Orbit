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
  createQuickLaunchProfileSchema,
  quickLaunchProfileSchema,
  updateQuickLaunchProfileSchema,
} from '../schemas/orbitFeatures.js';

export function registerQuickLaunchProfileRoutes(app: FastifyInstance) {
  const r = app.withTypeProvider<ZodTypeProvider>();

  r.get(
    '/v1/quick-launch-profiles',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Quick-Launch Profiles'],
        summary: 'List quick-launch profiles',
        security: [{ bearerAuth: [] }],
        querystring: paginationQuerySchema,
        response: {
          200: z.object({
            items: z.array(quickLaunchProfileSchema),
            nextCursor: z.string().nullable(),
          }),
          401: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      let query = request.supabase
        .from('quick_launch_profiles')
        .select('*')
        .eq('user_id', request.user.id)
        .order('updated_at', { ascending: false })
        .limit(request.query.limit);

      if (!request.query.includeDeleted) query = query.is('deleted_at', null);
      if (request.query.cursor) query = query.lt('updated_at', request.query.cursor);

      const { data, error } = await query;
      if (error) handleDbError(error, 'Quick-launch profile');

      const items = data ?? [];
      return { items, nextCursor: getNextCursor(items, request.query.limit) };
    },
  );

  r.post(
    '/v1/quick-launch-profiles',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Quick-Launch Profiles'],
        summary: 'Create a quick-launch profile',
        security: [{ bearerAuth: [] }],
        body: createQuickLaunchProfileSchema,
        response: {
          201: z.object({ item: quickLaunchProfileSchema }),
          400: errorEnvelopeSchema,
        },
      },
    },
    async (request, reply) => {
      const { data, error } = await request.supabase
        .from('quick_launch_profiles')
        .insert({
          ...(request.body.id ? { id: request.body.id } : {}),
          user_id: request.user.id,
          name: request.body.name,
          items: request.body.items,
          linked_mode: request.body.linked_mode ?? null,
          is_enabled: request.body.is_enabled,
        })
        .select('*')
        .single();

      if (error) handleDbError(error, 'Quick-launch profile');
      return reply.code(201).send({ item: data });
    },
  );

  r.patch(
    '/v1/quick-launch-profiles/:id',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Quick-Launch Profiles'],
        summary: 'Update a quick-launch profile',
        security: [{ bearerAuth: [] }],
        params: idParamSchema,
        body: updateQuickLaunchProfileSchema,
        response: {
          200: z.object({ item: quickLaunchProfileSchema }),
          404: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      const { data, error } = await request.supabase
        .from('quick_launch_profiles')
        .update(request.body)
        .eq('id', request.params.id)
        .eq('user_id', request.user.id)
        .is('deleted_at', null)
        .select('*')
        .maybeSingle();

      if (error) handleDbError(error, 'Quick-launch profile');
      return { item: assertFound(data, 'Quick-launch profile') };
    },
  );

  r.delete(
    '/v1/quick-launch-profiles/:id',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Quick-Launch Profiles'],
        summary: 'Soft-delete a quick-launch profile',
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
        .from('quick_launch_profiles')
        .update({ deleted_at: new Date().toISOString() })
        .eq('id', request.params.id)
        .eq('user_id', request.user.id)
        .is('deleted_at', null)
        .select('id')
        .maybeSingle();

      if (error) handleDbError(error, 'Quick-launch profile');
      assertFound(data, 'Quick-launch profile');
      return { deleted: true as const, id: request.params.id };
    },
  );
}
