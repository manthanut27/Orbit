import type { FastifyInstance } from 'fastify';
import type { ZodTypeProvider } from 'fastify-type-provider-zod';
import { z } from 'zod';
import { handleDbError } from '../lib/db.js';
import { errorEnvelopeSchema } from '../schemas/common.js';
import { assertOwnedStoragePath } from './storage.js';

const profileSchema = z.object({
  id: z.string().uuid(),
  display_name: z.string(),
  avatar_path: z.string().nullable(),
  created_at: z.string(),
  updated_at: z.string(),
});

const settingsSchema = z.object({
  user_id: z.string().uuid(),
  schema_version: z.number().int(),
  settings: z.record(z.unknown()),
  updated_at: z.string(),
});

export function registerMeRoutes(app: FastifyInstance) {
  const r = app.withTypeProvider<ZodTypeProvider>();

  r.get(
    '/v1/me',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Profile & Settings'],
        summary: 'Get authenticated user profile',
        security: [{ bearerAuth: [] }],
        response: {
          200: z.object({
            user: z.object({ id: z.string().uuid(), email: z.string().optional() }),
            profile: profileSchema,
          }),
          401: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      const { data, error } = await request.supabase
        .from('profiles')
        .select('*')
        .eq('id', request.user.id)
        .maybeSingle();

      if (error) handleDbError(error, 'Profile');

      if (!data) {
        const { data: created, error: createErr } = await request.supabase
          .from('profiles')
          .upsert({ id: request.user.id, display_name: '' }, { onConflict: 'id' })
          .select('*')
          .single();
        if (createErr) handleDbError(createErr, 'Profile');
        return { user: request.user, profile: created };
      }

      return { user: request.user, profile: data };
    },
  );

  r.patch(
    '/v1/me',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Profile & Settings'],
        summary: 'Update authenticated user profile',
        security: [{ bearerAuth: [] }],
        body: z.object({
          display_name: z.string().min(0).max(120).optional(),
          avatar_path: z.string().max(500).nullable().optional(),
        }),
        response: {
          200: z.object({ profile: profileSchema }),
          400: errorEnvelopeSchema,
          401: errorEnvelopeSchema,
          403: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      const updates: Record<string, unknown> = { id: request.user.id };
      if (request.body.display_name !== undefined) {
        updates.display_name = request.body.display_name;
      }
      if (request.body.avatar_path !== undefined) {
        if (request.body.avatar_path !== null) {
          assertOwnedStoragePath(request.user.id, request.body.avatar_path);
        }
        updates.avatar_path = request.body.avatar_path;
      }

      const { data, error } = await request.supabase
        .from('profiles')
        .upsert(updates, { onConflict: 'id' })
        .select('*')
        .single();

      if (error) handleDbError(error, 'Profile');
      return { profile: data };
    },
  );

  r.get(
    '/v1/settings',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Profile & Settings'],
        summary: 'Get user settings',
        security: [{ bearerAuth: [] }],
        response: {
          200: z.object({ settings: settingsSchema }),
          401: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      const { data, error } = await request.supabase
        .from('user_settings')
        .select('*')
        .eq('user_id', request.user.id)
        .maybeSingle();

      if (error) handleDbError(error, 'Settings');

      if (!data) {
        const { data: created, error: createErr } = await request.supabase
          .from('user_settings')
          .upsert(
            { user_id: request.user.id, schema_version: 1, settings: {} },
            { onConflict: 'user_id' },
          )
          .select('*')
          .single();
        if (createErr) handleDbError(createErr, 'Settings');
        return { settings: created };
      }

      return { settings: data };
    },
  );

  r.put(
    '/v1/settings',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Profile & Settings'],
        summary: 'Replace user settings (non-secret preferences only)',
        security: [{ bearerAuth: [] }],
        body: z.object({
          schema_version: z.number().int().min(1).default(1),
          settings: z.record(z.unknown()),
        }),
        response: {
          200: z.object({ settings: settingsSchema }),
          400: errorEnvelopeSchema,
          401: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      const { data, error } = await request.supabase
        .from('user_settings')
        .upsert(
          {
            user_id: request.user.id,
            schema_version: request.body.schema_version,
            settings: request.body.settings,
          },
          { onConflict: 'user_id' },
        )
        .select('*')
        .single();

      if (error) handleDbError(error, 'Settings');
      return { settings: data };
    },
  );
}
