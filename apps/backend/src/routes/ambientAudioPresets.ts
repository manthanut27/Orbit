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
  ambientAudioPresetSchema,
  createAmbientAudioPresetSchema,
  updateAmbientAudioPresetSchema,
} from '../schemas/orbitFeatures.js';

export function registerAmbientAudioPresetRoutes(app: FastifyInstance) {
  const r = app.withTypeProvider<ZodTypeProvider>();

  r.get(
    '/v1/ambient-audio-presets',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Ambient Audio Presets'],
        summary: 'List ambient focus audio mix presets (metadata only)',
        security: [{ bearerAuth: [] }],
        querystring: paginationQuerySchema,
        response: {
          200: z.object({
            items: z.array(ambientAudioPresetSchema),
            nextCursor: z.string().nullable(),
          }),
          401: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      let query = request.supabase
        .from('ambient_audio_presets')
        .select('*')
        .eq('user_id', request.user.id)
        .order('updated_at', { ascending: false })
        .limit(request.query.limit);

      if (!request.query.includeDeleted) query = query.is('deleted_at', null);
      if (request.query.cursor) query = query.lt('updated_at', request.query.cursor);

      const { data, error } = await query;
      if (error) handleDbError(error, 'Ambient audio preset');

      const items = data ?? [];
      return { items, nextCursor: getNextCursor(items, request.query.limit) };
    },
  );

  r.post(
    '/v1/ambient-audio-presets',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Ambient Audio Presets'],
        summary: 'Create an ambient focus audio mix preset',
        security: [{ bearerAuth: [] }],
        body: createAmbientAudioPresetSchema,
        response: {
          201: z.object({ item: ambientAudioPresetSchema }),
          400: errorEnvelopeSchema,
        },
      },
    },
    async (request, reply) => {
      const { data, error } = await request.supabase
        .from('ambient_audio_presets')
        .insert({
          ...(request.body.id ? { id: request.body.id } : {}),
          user_id: request.user.id,
          name: request.body.name,
          mix: request.body.mix,
          master_volume: request.body.master_volume,
          is_muted: request.body.is_muted,
        })
        .select('*')
        .single();

      if (error) handleDbError(error, 'Ambient audio preset');
      return reply.code(201).send({ item: data });
    },
  );

  r.patch(
    '/v1/ambient-audio-presets/:id',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Ambient Audio Presets'],
        summary: 'Update an ambient focus audio mix preset',
        security: [{ bearerAuth: [] }],
        params: idParamSchema,
        body: updateAmbientAudioPresetSchema,
        response: {
          200: z.object({ item: ambientAudioPresetSchema }),
          404: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      const { data, error } = await request.supabase
        .from('ambient_audio_presets')
        .update(request.body)
        .eq('id', request.params.id)
        .eq('user_id', request.user.id)
        .is('deleted_at', null)
        .select('*')
        .maybeSingle();

      if (error) handleDbError(error, 'Ambient audio preset');
      return { item: assertFound(data, 'Ambient audio preset') };
    },
  );

  r.delete(
    '/v1/ambient-audio-presets/:id',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Ambient Audio Presets'],
        summary: 'Soft-delete an ambient focus audio mix preset',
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
        .from('ambient_audio_presets')
        .update({ deleted_at: new Date().toISOString() })
        .eq('id', request.params.id)
        .eq('user_id', request.user.id)
        .is('deleted_at', null)
        .select('id')
        .maybeSingle();

      if (error) handleDbError(error, 'Ambient audio preset');
      assertFound(data, 'Ambient audio preset');
      return { deleted: true as const, id: request.params.id };
    },
  );
}
