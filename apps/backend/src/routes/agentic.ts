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
  agenticWorkflowSchema,
  createAgenticWorkflowSchema,
  ideIntegrationPreferenceSchema,
  updateAgenticWorkflowSchema,
  upsertIdeIntegrationPreferenceSchema,
} from '../schemas/orbitFeatures.js';

export function registerAgenticRoutes(app: FastifyInstance) {
  const r = app.withTypeProvider<ZodTypeProvider>();

  // --- Agentic Workflows CRUD ---
  r.get(
    '/v1/agentic/workflows',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Agentic'],
        summary: 'List structured agentic workflow templates',
        security: [{ bearerAuth: [] }],
        querystring: paginationQuerySchema,
        response: {
          200: z.object({
            items: z.array(agenticWorkflowSchema),
            nextCursor: z.string().nullable(),
          }),
          401: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      let query = request.supabase
        .from('agentic_workflows')
        .select('*')
        .eq('user_id', request.user.id)
        .order('updated_at', { ascending: false })
        .limit(request.query.limit);

      if (!request.query.includeDeleted) query = query.is('deleted_at', null);
      if (request.query.cursor) query = query.lt('updated_at', request.query.cursor);

      const { data, error } = await query;
      if (error) handleDbError(error, 'Agentic workflow');

      const items = data ?? [];
      return { items, nextCursor: getNextCursor(items, request.query.limit) };
    },
  );

  r.post(
    '/v1/agentic/workflows',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Agentic'],
        summary: 'Create an agentic workflow template',
        security: [{ bearerAuth: [] }],
        body: createAgenticWorkflowSchema,
        response: {
          201: z.object({ item: agenticWorkflowSchema }),
          400: errorEnvelopeSchema,
        },
      },
    },
    async (request, reply) => {
      const { data, error } = await request.supabase
        .from('agentic_workflows')
        .insert({
          ...(request.body.id ? { id: request.body.id } : {}),
          user_id: request.user.id,
          name: request.body.name,
          description: request.body.description,
          trigger_ide_scope: request.body.trigger_ide_scope,
          definition: request.body.definition,
          schema_version: request.body.schema_version,
          is_enabled: request.body.is_enabled,
        })
        .select('*')
        .single();

      if (error) handleDbError(error, 'Agentic workflow');
      return reply.code(201).send({ item: data });
    },
  );

  r.patch(
    '/v1/agentic/workflows/:id',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Agentic'],
        summary: 'Update an agentic workflow template',
        security: [{ bearerAuth: [] }],
        params: idParamSchema,
        body: updateAgenticWorkflowSchema,
        response: {
          200: z.object({ item: agenticWorkflowSchema }),
          404: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      const { data, error } = await request.supabase
        .from('agentic_workflows')
        .update(request.body)
        .eq('id', request.params.id)
        .eq('user_id', request.user.id)
        .is('deleted_at', null)
        .select('*')
        .maybeSingle();

      if (error) handleDbError(error, 'Agentic workflow');
      return { item: assertFound(data, 'Agentic workflow') };
    },
  );

  r.delete(
    '/v1/agentic/workflows/:id',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Agentic'],
        summary: 'Soft-delete an agentic workflow template',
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
        .from('agentic_workflows')
        .update({ deleted_at: new Date().toISOString() })
        .eq('id', request.params.id)
        .eq('user_id', request.user.id)
        .is('deleted_at', null)
        .select('id')
        .maybeSingle();

      if (error) handleDbError(error, 'Agentic workflow');
      assertFound(data, 'Agentic workflow');
      return { deleted: true as const, id: request.params.id };
    },
  );

  // --- IDE Integration Preferences (NO live task or /swarm status) ---
  r.get(
    '/v1/agentic/ide-preferences',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Agentic'],
        summary: 'List IDE integration and status icon preferences',
        security: [{ bearerAuth: [] }],
        response: {
          200: z.object({
            items: z.array(ideIntegrationPreferenceSchema),
          }),
          401: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      const { data, error } = await request.supabase
        .from('ide_integration_preferences')
        .select('*')
        .eq('user_id', request.user.id)
        .is('deleted_at', null)
        .order('updated_at', { ascending: false });

      if (error) handleDbError(error, 'IDE integration preference');
      return { items: data ?? [] };
    },
  );

  r.put(
    '/v1/agentic/ide-preferences',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Agentic'],
        summary: 'Create or update IDE integration preferences for an IDE key',
        security: [{ bearerAuth: [] }],
        body: upsertIdeIntegrationPreferenceSchema,
        response: {
          200: z.object({ item: ideIntegrationPreferenceSchema }),
          400: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      const { data, error } = await request.supabase
        .from('ide_integration_preferences')
        .upsert(
          {
            user_id: request.user.id,
            ide_key: request.body.ide_key,
            detection_enabled: request.body.detection_enabled,
            status_icon_enabled: request.body.status_icon_enabled,
            swarm_indicator_enabled: request.body.swarm_indicator_enabled,
            prompt_handoff_confirmation: true,
            icon_preferences: request.body.icon_preferences,
            hook_mode: request.body.hook_mode,
            deleted_at: null,
          },
          { onConflict: 'user_id,ide_key' },
        )
        .select('*')
        .single();

      if (error) handleDbError(error, 'IDE integration preference');
      return { item: data };
    },
  );

  r.delete(
    '/v1/agentic/ide-preferences/:id',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Agentic'],
        summary: 'Soft-delete IDE integration preferences',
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
        .from('ide_integration_preferences')
        .update({ deleted_at: new Date().toISOString() })
        .eq('id', request.params.id)
        .eq('user_id', request.user.id)
        .is('deleted_at', null)
        .select('id')
        .maybeSingle();

      if (error) handleDbError(error, 'IDE integration preference');
      assertFound(data, 'IDE integration preference');
      return { deleted: true as const, id: request.params.id };
    },
  );
}
