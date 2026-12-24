import type { FastifyInstance } from 'fastify';
import type { ZodTypeProvider } from 'fastify-type-provider-zod';
import { z } from 'zod';
import { handleDbError } from '../lib/db.js';
import { errorEnvelopeSchema } from '../schemas/common.js';
import { layoutModeSchema, widgetCatalogItemSchema, widgetCategorySchema } from '../schemas/orbitFeatures.js';

export function registerWidgetRoutes(app: FastifyInstance) {
  const r = app.withTypeProvider<ZodTypeProvider>();

  // Read-only built-in widget catalog for authenticated users (no client write routes).
  r.get(
    '/v1/widgets/catalog',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Widgets'],
        summary: 'List built-in Orbit widget catalog (read-only)',
        security: [{ bearerAuth: [] }],
        querystring: z.object({
          category: widgetCategorySchema.optional(),
          mode: layoutModeSchema.optional(),
        }),
        response: {
          200: z.object({
            items: z.array(widgetCatalogItemSchema),
          }),
          401: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      let query = request.supabase
        .from('widget_catalog')
        .select('*')
        .eq('is_enabled', true)
        .order('sort_order', { ascending: true });

      if (request.query.category) {
        query = query.eq('category', request.query.category);
      }

      const { data, error } = await query;
      if (error) handleDbError(error, 'Widget catalog');

      const allItems = (data ?? []) as Array<z.infer<typeof widgetCatalogItemSchema>>;
      const items = request.query.mode
        ? allItems.filter((item) => item.supported_modes.includes(request.query.mode!))
        : allItems;

      return { items };
    },
  );
}
