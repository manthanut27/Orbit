import type { FastifyInstance } from 'fastify';
import type { ZodTypeProvider } from 'fastify-type-provider-zod';
import { z } from 'zod';
import type { Env } from '../config/env.js';
import { AppError } from '../lib/errors.js';
import { errorEnvelopeSchema } from '../schemas/common.js';

const safeFileNameSchema = z
  .string()
  .min(1)
  .max(200)
  .regex(/^[a-zA-Z0-9._-]+$/, 'File name may only contain letters, numbers, dots, underscores, and hyphens')
  .refine((name) => !name.includes('..'), 'Path traversal is not allowed');

export function buildUserStoragePath(userId: string, category: 'avatars' | 'attachments', fileName: string): string {
  return `${userId}/${category}/${fileName}`;
}

export function assertOwnedStoragePath(userId: string, path: string): void {
  if (path.includes('..') || !path.startsWith(`${userId}/`)) {
    throw new AppError(403, 'FORBIDDEN', 'Storage path does not belong to authenticated user');
  }
}

export function registerStorageRoutes(app: FastifyInstance, env: Env) {
  const r = app.withTypeProvider<ZodTypeProvider>();

  r.post(
    '/v1/storage/upload-url',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Storage'],
        summary: 'Create a signed upload URL scoped to the authenticated user',
        security: [{ bearerAuth: [] }],
        body: z.object({
          category: z.enum(['avatars', 'attachments']),
          fileName: safeFileNameSchema,
        }),
        response: {
          200: z.object({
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
      const path = buildUserStoragePath(
        request.user.id,
        request.body.category,
        request.body.fileName,
      );

      const { data, error } = await request.supabase.storage
        .from(env.SUPABASE_STORAGE_BUCKET)
        .createSignedUploadUrl(path);

      if (error || !data) {
        throw new AppError(502, 'SERVICE_UNAVAILABLE', 'Failed to create signed upload URL');
      }

      return {
        path: data.path,
        signedUrl: data.signedUrl,
        token: data.token,
      };
    },
  );

  r.post(
    '/v1/storage/download-url',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Storage'],
        summary: 'Create a short-lived signed download URL for an owned file',
        security: [{ bearerAuth: [] }],
        body: z.object({
          path: z.string().min(1).max(400),
          expiresInSeconds: z.number().int().min(30).max(3600).default(300),
        }),
        response: {
          200: z.object({
            signedUrl: z.string(),
            expiresInSeconds: z.number().int(),
          }),
          403: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      assertOwnedStoragePath(request.user.id, request.body.path);

      const { data, error } = await request.supabase.storage
        .from(env.SUPABASE_STORAGE_BUCKET)
        .createSignedUrl(request.body.path, request.body.expiresInSeconds);

      if (error || !data) {
        throw new AppError(502, 'SERVICE_UNAVAILABLE', 'Failed to create signed download URL');
      }

      return {
        signedUrl: data.signedUrl,
        expiresInSeconds: request.body.expiresInSeconds,
      };
    },
  );
}
