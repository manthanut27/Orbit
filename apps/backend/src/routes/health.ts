import type { FastifyInstance } from 'fastify';
import type { ZodTypeProvider } from 'fastify-type-provider-zod';
import { z } from 'zod';
import type { Env } from '../config/env.js';

export function registerHealthRoutes(app: FastifyInstance, env: Env) {
  const r = app.withTypeProvider<ZodTypeProvider>();

  r.get(
    '/health',
    {
      schema: {
        tags: ['Health'],
        summary: 'Liveness and readiness check',
        response: {
          200: z.object({
            status: z.literal('ok'),
            service: z.literal('orbit-backend'),
            environment: z.string(),
            timestamp: z.string(),
            searchProvider: z.string(),
          }),
        },
      },
    },
    async () => {
      return {
        status: 'ok' as const,
        service: 'orbit-backend' as const,
        environment: env.NODE_ENV,
        timestamp: new Date().toISOString(),
        searchProvider: env.SEARCH_PROVIDER,
      };
    },
  );
}
