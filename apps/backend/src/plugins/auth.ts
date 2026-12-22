import type { FastifyInstance, FastifyRequest } from 'fastify';
import type { SupabaseClient } from '@supabase/supabase-js';
import { AppError } from '../lib/errors.js';
import type { SupabaseFactory } from '../lib/supabase.js';

export interface AuthenticatedUser {
  id: string;
  email?: string;
}

declare module 'fastify' {
  interface FastifyRequest {
    user: AuthenticatedUser;
    supabase: SupabaseClient;
    accessToken: string;
  }
}

export function extractBearerToken(authHeader?: string): string {
  if (!authHeader) {
    throw new AppError(401, 'UNAUTHORIZED', 'Missing Authorization header');
  }
  const [scheme, token] = authHeader.split(' ');
  if (!scheme || scheme.toLowerCase() !== 'bearer' || !token) {
    throw new AppError(401, 'UNAUTHORIZED', 'Authorization header must use Bearer scheme');
  }
  return token.trim();
}

export function createAuthPreHandler(supabaseFactory: SupabaseFactory) {
  return async function authenticate(request: FastifyRequest): Promise<void> {
    const token = extractBearerToken(request.headers.authorization);
    const { data, error } = await supabaseFactory.anonClient.auth.getUser(token);

    if (error || !data?.user) {
      throw new AppError(401, 'UNAUTHORIZED', 'Invalid or expired access token');
    }

    request.user = {
      id: data.user.id,
      email: data.user.email,
    };
    request.accessToken = token;
    request.supabase = supabaseFactory.createUserClient(token);
  };
}

export function registerAuthDecorator(
  app: FastifyInstance,
  supabaseFactory: SupabaseFactory,
) {
  const authenticate = createAuthPreHandler(supabaseFactory);
  app.decorate('authenticate', authenticate);
}

declare module 'fastify' {
  interface FastifyInstance {
    authenticate: (request: FastifyRequest) => Promise<void>;
  }
}
