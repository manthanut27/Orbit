import type { FastifyInstance } from 'fastify';
import type { ZodTypeProvider } from 'fastify-type-provider-zod';
import { z } from 'zod';
import type { Env } from '../config/env.js';
import { assertFound, getNextCursor, handleDbError } from '../lib/db.js';
import { AppError } from '../lib/errors.js';
import {
  errorEnvelopeSchema,
  idParamSchema,
  paginationQuerySchema,
  uuidSchema,
} from '../schemas/common.js';
import {
  createWallpaperSchema,
  updateWallpaperSchema,
  WALLPAPER_BUCKET,
  wallpaperSchema,
  wallpaperUploadUrlRequestSchema,
} from '../schemas/orbitFeatures.js';

export function buildWallpaperStoragePath(userId: string, fileName: string): string {
  return `${userId}/${fileName}`;
}

export interface WallpaperRouteOptions {
  env?: Pick<Env, 'WALLPAPER_STORAGE_BUCKET'>;
}

export function registerWallpaperRoutes(app: FastifyInstance, options?: WallpaperRouteOptions) {
  const r = app.withTypeProvider<ZodTypeProvider>();
  const wallpaperBucket =
    options?.env?.WALLPAPER_STORAGE_BUCKET ||
    process.env.WALLPAPER_STORAGE_BUCKET?.trim() ||
    WALLPAPER_BUCKET;

  r.get(
    '/v1/wallpapers',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Wallpapers'],
        summary: 'List wallpaper metadata and power-policy preferences',
        security: [{ bearerAuth: [] }],
        querystring: paginationQuerySchema,
        response: {
          200: z.object({
            items: z.array(wallpaperSchema),
            nextCursor: z.string().nullable(),
          }),
          401: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      let query = request.supabase
        .from('wallpapers')
        .select('*')
        .eq('user_id', request.user.id)
        .order('updated_at', { ascending: false })
        .limit(request.query.limit);

      if (!request.query.includeDeleted) query = query.is('deleted_at', null);
      if (request.query.cursor) query = query.lt('updated_at', request.query.cursor);

      const { data, error } = await query;
      if (error) handleDbError(error, 'Wallpaper');

      const items = data ?? [];
      return { items, nextCursor: getNextCursor(items, request.query.limit) };
    },
  );

  r.post(
    '/v1/wallpapers',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Wallpapers'],
        summary: 'Create wallpaper metadata and power-policy preferences',
        security: [{ bearerAuth: [] }],
        body: createWallpaperSchema,
        response: {
          201: z.object({ item: wallpaperSchema }),
          400: errorEnvelopeSchema,
          403: errorEnvelopeSchema,
        },
      },
    },
    async (request, reply) => {
      if (
        request.body.storage_path &&
        (!request.body.storage_path.startsWith(`${request.user.id}/`) ||
          request.body.storage_path.includes('..'))
      ) {
        throw new AppError(403, 'FORBIDDEN', 'Wallpaper storage_path must belong to authenticated user');
      }

      const { data, error } = await request.supabase
        .from('wallpapers')
        .insert({
          ...(request.body.id ? { id: request.body.id } : {}),
          user_id: request.user.id,
          name: request.body.name,
          media_type: request.body.media_type,
          source_kind: request.body.source_kind,
          content_hash: request.body.content_hash ?? null,
          mime_type: request.body.mime_type ?? null,
          resolution: request.body.resolution ?? null,
          storage_path: request.body.storage_path ?? null,
          storage_consent_at: request.body.storage_consent_at ?? null,
          pause_on_battery: request.body.pause_on_battery,
          resume_on_ac: request.body.resume_on_ac,
          pause_on_power_saver: request.body.pause_on_power_saver,
          low_battery_threshold: request.body.low_battery_threshold,
          fallback_wallpaper_id: request.body.fallback_wallpaper_id ?? null,
        })
        .select('*')
        .single();

      if (error) handleDbError(error, 'Wallpaper');
      return reply.code(201).send({ item: data });
    },
  );

  r.patch(
    '/v1/wallpapers/:id',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Wallpapers'],
        summary: 'Update wallpaper metadata or power-policy preferences',
        security: [{ bearerAuth: [] }],
        params: idParamSchema,
        body: updateWallpaperSchema,
        response: {
          200: z.object({ item: wallpaperSchema }),
          403: errorEnvelopeSchema,
          404: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      if (
        request.body.storage_path &&
        (!request.body.storage_path.startsWith(`${request.user.id}/`) ||
          request.body.storage_path.includes('..'))
      ) {
        throw new AppError(403, 'FORBIDDEN', 'Wallpaper storage_path must belong to authenticated user');
      }

      const { data, error } = await request.supabase
        .from('wallpapers')
        .update(request.body)
        .eq('id', request.params.id)
        .eq('user_id', request.user.id)
        .is('deleted_at', null)
        .select('*')
        .maybeSingle();

      if (error) handleDbError(error, 'Wallpaper');
      return { item: assertFound(data, 'Wallpaper') };
    },
  );

  r.delete(
    '/v1/wallpapers/:id',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Wallpapers'],
        summary: 'Soft-delete wallpaper metadata',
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
        .from('wallpapers')
        .update({ deleted_at: new Date().toISOString() })
        .eq('id', request.params.id)
        .eq('user_id', request.user.id)
        .is('deleted_at', null)
        .select('id')
        .maybeSingle();

      if (error) handleDbError(error, 'Wallpaper');
      assertFound(data, 'Wallpaper');
      return { deleted: true as const, id: request.params.id };
    },
  );

  // Opt-in signed upload URL for explicitly consented wallpaper uploads
  r.post(
    '/v1/wallpapers/upload-url',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Wallpapers'],
        summary: 'Create an opt-in signed upload URL in orbit-wallpapers bucket',
        security: [{ bearerAuth: [] }],
        body: wallpaperUploadUrlRequestSchema,
        response: {
          200: z.object({
            bucket: z.string(),
            path: z.string(),
            signedUrl: z.string(),
            token: z.string(),
          }),
          400: errorEnvelopeSchema,
          401: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      const path = buildWallpaperStoragePath(request.user.id, request.body.fileName);

      const { data, error } = await request.supabase.storage
        .from(wallpaperBucket)
        .createSignedUploadUrl(path);

      if (error || !data) {
        throw new AppError(502, 'SERVICE_UNAVAILABLE', 'Failed to create wallpaper signed upload URL');
      }

      return {
        bucket: wallpaperBucket,
        path: data.path,
        signedUrl: data.signedUrl,
        token: data.token,
      };
    },
  );

  // Owner-scoped short-lived signed download URL for an uploaded wallpaper
  r.get(
    '/v1/wallpapers/:id/download-url',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Wallpapers'],
        summary: 'Create a short-lived signed download URL for an owned cloud wallpaper',
        security: [{ bearerAuth: [] }],
        params: idParamSchema,
        querystring: z.object({
          expiresInSeconds: z.coerce.number().int().min(30).max(3600).default(300),
        }),
        response: {
          200: z.object({
            bucket: z.string(),
            path: z.string(),
            signedUrl: z.string(),
            expiresInSeconds: z.number().int(),
          }),
          401: errorEnvelopeSchema,
          403: errorEnvelopeSchema,
          404: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      const { data: wp, error: fetchErr } = await request.supabase
        .from('wallpapers')
        .select('id, user_id, storage_path')
        .eq('id', request.params.id)
        .eq('user_id', request.user.id)
        .is('deleted_at', null)
        .maybeSingle();

      if (fetchErr) handleDbError(fetchErr, 'Wallpaper');
      const wallpaper = assertFound(wp, 'Wallpaper') as {
        id: string;
        user_id: string;
        storage_path: string | null;
      };

      if (!wallpaper.storage_path) {
        throw new AppError(404, 'NOT_FOUND', 'Wallpaper does not have a cloud storage object');
      }

      if (
        !wallpaper.storage_path.startsWith(`${request.user.id}/`) ||
        wallpaper.storage_path.includes('..')
      ) {
        throw new AppError(403, 'FORBIDDEN', 'Wallpaper storage_path does not belong to authenticated user');
      }

      const { data, error } = await request.supabase.storage
        .from(wallpaperBucket)
        .createSignedUrl(wallpaper.storage_path, request.query.expiresInSeconds);

      if (error || !data) {
        throw new AppError(502, 'SERVICE_UNAVAILABLE', 'Failed to create wallpaper signed download URL');
      }

      return {
        bucket: wallpaperBucket,
        path: wallpaper.storage_path,
        signedUrl: data.signedUrl,
        expiresInSeconds: request.query.expiresInSeconds,
      };
    },
  );
}
