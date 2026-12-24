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
  createHotkeyProfileSchema,
  hotkeyProfileSchema,
  updateHotkeyProfileSchema,
} from '../schemas/orbitFeatures.js';

export function registerHotkeyProfileRoutes(app: FastifyInstance) {
  const r = app.withTypeProvider<ZodTypeProvider>();

  r.get(
    '/v1/hotkey-profiles',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Hotkey Profiles'],
        summary: 'List global hotkey profiles',
        security: [{ bearerAuth: [] }],
        querystring: paginationQuerySchema,
        response: {
          200: z.object({
            items: z.array(hotkeyProfileSchema),
            nextCursor: z.string().nullable(),
          }),
          401: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      let query = request.supabase
        .from('hotkey_profiles')
        .select('*')
        .eq('user_id', request.user.id)
        .order('updated_at', { ascending: false })
        .limit(request.query.limit);

      if (!request.query.includeDeleted) query = query.is('deleted_at', null);
      if (request.query.cursor) query = query.lt('updated_at', request.query.cursor);

      const { data, error } = await query;
      if (error) handleDbError(error, 'Hotkey profile');

      const items = data ?? [];
      return { items, nextCursor: getNextCursor(items, request.query.limit) };
    },
  );

  r.post(
    '/v1/hotkey-profiles',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Hotkey Profiles'],
        summary: 'Create a global hotkey profile',
        security: [{ bearerAuth: [] }],
        body: createHotkeyProfileSchema,
        response: {
          201: z.object({ item: hotkeyProfileSchema }),
          400: errorEnvelopeSchema,
        },
      },
    },
    async (request, reply) => {
      if (request.body.is_active) {
        await request.supabase
          .from('hotkey_profiles')
          .update({ is_active: false })
          .eq('user_id', request.user.id)
          .eq('is_active', true);
      }

      const { data, error } = await request.supabase
        .from('hotkey_profiles')
        .insert({
          ...(request.body.id ? { id: request.body.id } : {}),
          user_id: request.user.id,
          name: request.body.name,
          bindings: request.body.bindings,
          is_active: request.body.is_active,
        })
        .select('*')
        .single();

      if (error) handleDbError(error, 'Hotkey profile');
      return reply.code(201).send({ item: data });
    },
  );

  r.patch(
    '/v1/hotkey-profiles/:id',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Hotkey Profiles'],
        summary: 'Update a global hotkey profile',
        security: [{ bearerAuth: [] }],
        params: idParamSchema,
        body: updateHotkeyProfileSchema,
        response: {
          200: z.object({ item: hotkeyProfileSchema }),
          404: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      if (request.body.is_active) {
        await request.supabase
          .from('hotkey_profiles')
          .update({ is_active: false })
          .eq('user_id', request.user.id)
          .eq('is_active', true)
          .neq('id', request.params.id);
      }

      const { data, error } = await request.supabase
        .from('hotkey_profiles')
        .update(request.body)
        .eq('id', request.params.id)
        .eq('user_id', request.user.id)
        .is('deleted_at', null)
        .select('*')
        .maybeSingle();

      if (error) handleDbError(error, 'Hotkey profile');
      return { item: assertFound(data, 'Hotkey profile') };
    },
  );

  r.delete(
    '/v1/hotkey-profiles/:id',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Hotkey Profiles'],
        summary: 'Soft-delete a global hotkey profile',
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
        .from('hotkey_profiles')
        .update({ deleted_at: new Date().toISOString(), is_active: false })
        .eq('id', request.params.id)
        .eq('user_id', request.user.id)
        .is('deleted_at', null)
        .select('id')
        .maybeSingle();

      if (error) handleDbError(error, 'Hotkey profile');
      assertFound(data, 'Hotkey profile');
      return { deleted: true as const, id: request.params.id };
    },
  );
}
