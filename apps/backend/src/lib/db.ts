import type { PostgrestError } from '@supabase/supabase-js';
import { AppError } from './errors.js';

/**
 * Translates a Supabase PostgrestError into a safe, non-leaking AppError.
 */
export function handleDbError(error: PostgrestError, resourceName = 'Resource'): never {
  if (error.code === 'PGRST116') {
    throw new AppError(404, 'NOT_FOUND', `${resourceName} not found`);
  }
  if (error.code === '23505') {
    throw new AppError(409, 'CONFLICT', `${resourceName} already exists`);
  }
  if (error.code === '23503' || error.code === '22P02' || error.code === '23514') {
    throw new AppError(400, 'VALIDATION_ERROR', `Invalid ${resourceName.toLowerCase()} data`);
  }
  if (error.code === '42501') {
    throw new AppError(403, 'FORBIDDEN', 'Access denied');
  }
  throw new AppError(500, 'INTERNAL_ERROR', `Failed to process ${resourceName.toLowerCase()}`);
}

export function assertFound<T>(data: T | null, resourceName = 'Resource'): T {
  if (!data) {
    throw new AppError(404, 'NOT_FOUND', `${resourceName} not found`);
  }
  return data;
}

export function getNextCursor<T extends { updated_at: string }>(
  items: T[],
  limit: number,
): string | null {
  return items.length === limit ? (items[items.length - 1]?.updated_at ?? null) : null;
}
