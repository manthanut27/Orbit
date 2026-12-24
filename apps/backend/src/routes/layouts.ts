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
import { layoutModeSchema } from '../schemas/orbitFeatures.js';

export const widgetConfigSchema = z.object({
  instanceId: z.string().min(1).max(100),
  widgetType: z.string().min(1).max(80),
  schemaVersion: z.number().int().min(1).default(1),
  x: z.number().min(0),
  y: z.number().min(0),
  width: z.number().positive(),
  height: z.number().positive(),
  visible: z.boolean().default(true),
  config: z.record(z.unknown()).default({}),
});

export const layoutPayloadSchema = z.object({
  widgets: z.array(widgetConfigSchema).max(100),
  appearance: z
    .object({
      opacity: z.number().min(0.2).max(1).optional(),
      theme: z.enum(['system', 'light', 'dark']).optional(),
    })
    .optional(),
});

export const dashboardLayoutSchema = z.object({
  id: uuidSchema,
  user_id: uuidSchema,
  name: z.string(),
  mode: layoutModeSchema.default('overlay'),
  is_default: z.boolean(),
  schema_version: z.number().int(),
  layout: z.record(z.unknown()),
  created_at: z.string(),
  updated_at: z.string(),
  deleted_at: z.string().nullable(),
});

export function registerLayoutRoutes(app: FastifyInstance) {
  const r = app.withTypeProvider<ZodTypeProvider>();

  r.get(
    '/v1/layouts',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Layouts'],
        summary: 'List dashboard layouts',
        security: [{ bearerAuth: [] }],
        querystring: paginationQuerySchema.extend({
          mode: layoutModeSchema.optional(),
        }),
        response: {
          200: z.object({
            items: z.array(dashboardLayoutSchema),
            nextCursor: z.string().nullable(),
          }),
          401: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      let query = request.supabase
        .from('dashboard_layouts')
        .select('*')
        .eq('user_id', request.user.id)
        .order('updated_at', { ascending: false })
        .limit(request.query.limit);

      if (request.query.mode) {
        query = query.eq('mode', request.query.mode);
      }
      if (!request.query.includeDeleted) {
        query = query.is('deleted_at', null);
      }
      if (request.query.cursor) {
        query = query.lt('updated_at', request.query.cursor);
      }

      const { data, error } = await query;
      if (error) handleDbError(error, 'Layout');

      const items = data ?? [];
      return { items, nextCursor: getNextCursor(items, request.query.limit) };
    },
  );

  r.post(
    '/v1/layouts',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Layouts'],
        summary: 'Create a dashboard layout',
        security: [{ bearerAuth: [] }],
        body: z.object({
          id: uuidSchema.optional(),
          name: z.string().min(1).max(120),
          mode: layoutModeSchema.default('overlay'),
          is_default: z.boolean().default(false),
          schema_version: z.number().int().min(1).default(1),
          layout: layoutPayloadSchema,
        }),
        response: {
          201: z.object({ item: dashboardLayoutSchema }),
          400: errorEnvelopeSchema,
        },
      },
    },
    async (request, reply) => {
      if (request.body.is_default) {
        await request.supabase
          .from('dashboard_layouts')
          .update({ is_default: false })
          .eq('user_id', request.user.id)
          .eq('mode', request.body.mode)
          .eq('is_default', true);
      }

      const { data, error } = await request.supabase
        .from('dashboard_layouts')
        .insert({
          ...(request.body.id ? { id: request.body.id } : {}),
          user_id: request.user.id,
          name: request.body.name,
          mode: request.body.mode,
          is_default: request.body.is_default,
          schema_version: request.body.schema_version,
          layout: request.body.layout,
        })
        .select('*')
        .single();

      if (error) handleDbError(error, 'Layout');
      return reply.code(201).send({ item: data });
    },
  );

  r.patch(
    '/v1/layouts/:id',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Layouts'],
        summary: 'Update a dashboard layout',
        security: [{ bearerAuth: [] }],
        params: idParamSchema,
        body: z.object({
          name: z.string().min(1).max(120).optional(),
          mode: layoutModeSchema.optional(),
          is_default: z.boolean().optional(),
          schema_version: z.number().int().min(1).optional(),
          layout: layoutPayloadSchema.optional(),
        }),
        response: {
          200: z.object({ item: dashboardLayoutSchema }),
          404: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      if (request.body.is_default) {
        let targetMode = request.body.mode;
        if (!targetMode) {
          const { data: existing, error: existingErr } = await request.supabase
            .from('dashboard_layouts')
            .select('mode')
            .eq('id', request.params.id)
            .eq('user_id', request.user.id)
            .is('deleted_at', null)
            .maybeSingle();

          if (existingErr) handleDbError(existingErr, 'Layout');
          targetMode = (assertFound(existing, 'Layout') as { mode: 'overlay' | 'fullscreen' }).mode;
        }

        await request.supabase
          .from('dashboard_layouts')
          .update({ is_default: false })
          .eq('user_id', request.user.id)
          .eq('mode', targetMode)
          .eq('is_default', true)
          .neq('id', request.params.id);
      }

      const { data, error } = await request.supabase
        .from('dashboard_layouts')
        .update(request.body)
        .eq('id', request.params.id)
        .eq('user_id', request.user.id)
        .is('deleted_at', null)
        .select('*')
        .maybeSingle();

      if (error) handleDbError(error, 'Layout');
      return { item: assertFound(data, 'Layout') };
    },
  );

  r.delete(
    '/v1/layouts/:id',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Layouts'],
        summary: 'Soft-delete a dashboard layout',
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
        .from('dashboard_layouts')
        .update({ deleted_at: new Date().toISOString(), is_default: false })
        .eq('id', request.params.id)
        .eq('user_id', request.user.id)
        .is('deleted_at', null)
        .select('id')
        .maybeSingle();

      if (error) handleDbError(error, 'Layout');
      assertFound(data, 'Layout');
      return { deleted: true as const, id: request.params.id };
    },
  );
}
