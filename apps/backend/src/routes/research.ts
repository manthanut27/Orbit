import type { FastifyInstance } from 'fastify';
import type { ZodTypeProvider } from 'fastify-type-provider-zod';
import { z } from 'zod';
import type { Env } from '../config/env.js';
import { AppError } from '../lib/errors.js';
import { errorEnvelopeSchema } from '../schemas/common.js';

export interface SearchResultItem {
  title: string;
  url: string;
  snippet: string;
  domain: string;
  publishedAt: string | null;
}

export interface SearchProvider {
  search(query: string, maxResults: number): Promise<SearchResultItem[]>;
}

const PRIVATE_HOST_REGEX =
  /^(localhost|127\.\d+\.\d+\.\d+|10\.\d+\.\d+\.\d+|192\.168\.\d+\.\d+|169\.254\.\d+\.\d+|172\.(1[6-9]|2\d|3[01])\.\d+\.\d+|\[::1\]|0\.0\.0\.0)$/i;

export function isSafePublicHttpUrl(rawUrl: string): boolean {
  try {
    const parsed = new URL(rawUrl);
    if (parsed.protocol !== 'http:' && parsed.protocol !== 'https:') return false;
    if (PRIVATE_HOST_REGEX.test(parsed.hostname)) return false;
    return true;
  } catch {
    return false;
  }
}

export function extractDomain(rawUrl: string): string {
  try {
    return new URL(rawUrl).hostname;
  } catch {
    return '';
  }
}

export function createSearchProvider(env: Env): SearchProvider | null {
  if (env.SEARCH_PROVIDER === 'disabled' || !env.SEARCH_API_KEY) {
    return null;
  }

  return {
    async search(query: string, maxResults: number): Promise<SearchResultItem[]> {
      const controller = new AbortController();
      const timeout = setTimeout(() => controller.abort(), env.SEARCH_TIMEOUT_MS);

      try {
        if (env.SEARCH_PROVIDER === 'brave') {
          const url = new URL('https://api.search.brave.com/res/v1/web/search');
          url.searchParams.set('q', query);
          url.searchParams.set('count', String(maxResults));

          const res = await fetch(url, {
            headers: {
              Accept: 'application/json',
              'X-Subscription-Token': env.SEARCH_API_KEY,
            },
            signal: controller.signal,
          });
          if (!res.ok) {
            throw new AppError(502, 'SERVICE_UNAVAILABLE', 'Search provider request failed');
          }
          const json = (await res.json()) as {
            web?: {
              results?: Array<{
                title?: string;
                url?: string;
                description?: string;
                page_age?: string;
              }>;
            };
          };
          return (json.web?.results ?? [])
            .filter((item) => item.url && isSafePublicHttpUrl(item.url))
            .slice(0, maxResults)
            .map((item) => ({
              title: item.title ?? '',
              url: item.url!,
              snippet: item.description ?? '',
              domain: extractDomain(item.url!),
              publishedAt: item.page_age ?? null,
            }));
        }

        if (env.SEARCH_PROVIDER === 'tavily') {
          const res = await fetch('https://api.tavily.com/search', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({
              api_key: env.SEARCH_API_KEY,
              query,
              max_results: maxResults,
            }),
            signal: controller.signal,
          });
          if (!res.ok) {
            throw new AppError(502, 'SERVICE_UNAVAILABLE', 'Search provider request failed');
          }
          const json = (await res.json()) as {
            results?: Array<{
              title?: string;
              url?: string;
              content?: string;
              published_date?: string;
            }>;
          };
          return (json.results ?? [])
            .filter((item) => item.url && isSafePublicHttpUrl(item.url))
            .slice(0, maxResults)
            .map((item) => ({
              title: item.title ?? '',
              url: item.url!,
              snippet: item.content ?? '',
              domain: extractDomain(item.url!),
              publishedAt: item.published_date ?? null,
            }));
        }

        // serper
        const res = await fetch('https://google.serper.dev/search', {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            'X-API-KEY': env.SEARCH_API_KEY,
          },
          body: JSON.stringify({ q: query, num: maxResults }),
          signal: controller.signal,
        });
        if (!res.ok) {
          throw new AppError(502, 'SERVICE_UNAVAILABLE', 'Search provider request failed');
        }
        const json = (await res.json()) as {
          organic?: Array<{
            title?: string;
            link?: string;
            snippet?: string;
            date?: string;
          }>;
        };
        return (json.organic ?? [])
          .filter((item) => item.link && isSafePublicHttpUrl(item.link))
          .slice(0, maxResults)
          .map((item) => ({
            title: item.title ?? '',
            url: item.link!,
            snippet: item.snippet ?? '',
            domain: extractDomain(item.link!),
            publishedAt: item.date ?? null,
          }));
      } catch (err) {
        if (err instanceof AppError) throw err;
        throw new AppError(502, 'SERVICE_UNAVAILABLE', 'Web search provider unavailable');
      } finally {
        clearTimeout(timeout);
      }
    },
  };
}

export function registerResearchRoutes(
  app: FastifyInstance,
  env: Env,
  customProvider?: SearchProvider | null,
) {
  const r = app.withTypeProvider<ZodTypeProvider>();
  const provider = customProvider !== undefined ? customProvider : createSearchProvider(env);

  r.post(
    '/v1/research/search',
    {
      preHandler: [app.authenticate],
      config: {
        rateLimit: {
          max: 30,
          timeWindow: '1 minute',
        },
      },
      schema: {
        tags: ['Research'],
        summary: 'Search the web via backend-managed search provider',
        security: [{ bearerAuth: [] }],
        body: z.object({
          query: z.string().trim().min(1).max(400),
          maxResults: z.number().int().min(1).max(env.SEARCH_MAX_RESULTS).default(5),
        }),
        response: {
          200: z.object({
            query: z.string(),
            provider: z.string(),
            retrievedAt: z.string(),
            results: z.array(
              z.object({
                title: z.string(),
                url: z.string(),
                snippet: z.string(),
                domain: z.string(),
                publishedAt: z.string().nullable(),
              }),
            ),
          }),
          503: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      if (!provider) {
        throw new AppError(
          503,
          'SERVICE_UNAVAILABLE',
          'Web research search provider is not configured',
        );
      }

      const results = await provider.search(request.body.query, request.body.maxResults);
      return {
        query: request.body.query,
        provider: env.SEARCH_PROVIDER,
        retrievedAt: new Date().toISOString(),
        results,
      };
    },
  );
}
