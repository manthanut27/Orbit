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
  createVoiceMacroSchema,
  updateVoiceMacroSchema,
  voiceMacroSchema,
} from '../schemas/orbitFeatures.js';

export function registerVoiceMacroRoutes(app: FastifyInstance) {
  const r = app.withTypeProvider<ZodTypeProvider>();

  r.get(
    '/v1/voice-macros',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Voice Macros'],
        summary: 'List voice macros (metadata/templates only; never raw audio)',
        security: [{ bearerAuth: [] }],
        querystring: paginationQuerySchema,
        response: {
          200: z.object({
            items: z.array(voiceMacroSchema),
            nextCursor: z.string().nullable(),
          }),
          401: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      let query = request.supabase
        .from('voice_macros')
        .select('*')
        .eq('user_id', request.user.id)
        .order('updated_at', { ascending: false })
        .limit(request.query.limit);

      if (!request.query.includeDeleted) query = query.is('deleted_at', null);
      if (request.query.cursor) query = query.lt('updated_at', request.query.cursor);

      const { data, error } = await query;
      if (error) handleDbError(error, 'Voice macro');

      const items = data ?? [];
      return { items, nextCursor: getNextCursor(items, request.query.limit) };
    },
  );

  r.post(
    '/v1/voice-macros',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Voice Macros'],
        summary: 'Create a voice macro',
        security: [{ bearerAuth: [] }],
        body: createVoiceMacroSchema,
        response: {
          201: z.object({ item: voiceMacroSchema }),
          400: errorEnvelopeSchema,
          401: errorEnvelopeSchema,
        },
      },
    },
    async (request, reply) => {
      const { data, error } = await request.supabase
        .from('voice_macros')
        .insert({
          ...(request.body.id ? { id: request.body.id } : {}),
          user_id: request.user.id,
          name: request.body.name,
          trigger_phrase: request.body.trigger_phrase,
          action_category: request.body.action_category,
          payload: request.body.payload,
          target_ide: request.body.target_ide ?? null,
          requires_confirmation: true,
          is_enabled: request.body.is_enabled,
        })
        .select('*')
        .single();

      if (error) handleDbError(error, 'Voice macro');
      return reply.code(201).send({ item: data });
    },
  );

  r.patch(
    '/v1/voice-macros/:id',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Voice Macros'],
        summary: 'Update a voice macro',
        security: [{ bearerAuth: [] }],
        params: idParamSchema,
        body: updateVoiceMacroSchema,
        response: {
          200: z.object({ item: voiceMacroSchema }),
          400: errorEnvelopeSchema,
          404: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      const { data, error } = await request.supabase
        .from('voice_macros')
        .update(request.body)
        .eq('id', request.params.id)
        .eq('user_id', request.user.id)
        .is('deleted_at', null)
        .select('*')
        .maybeSingle();

      if (error) handleDbError(error, 'Voice macro');
      return { item: assertFound(data, 'Voice macro') };
    },
  );

  r.delete(
    '/v1/voice-macros/:id',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Voice Macros'],
        summary: 'Soft-delete a voice macro',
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
        .from('voice_macros')
        .update({ deleted_at: new Date().toISOString() })
        .eq('id', request.params.id)
        .eq('user_id', request.user.id)
        .is('deleted_at', null)
        .select('id')
        .maybeSingle();

      if (error) handleDbError(error, 'Voice macro');
      assertFound(data, 'Voice macro');
      return { deleted: true as const, id: request.params.id };
    },
  );
}
