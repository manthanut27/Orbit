export type ErrorCode =
  | 'BAD_REQUEST'
  | 'VALIDATION_ERROR'
  | 'UNAUTHORIZED'
  | 'FORBIDDEN'
  | 'NOT_FOUND'
  | 'CONFLICT'
  | 'RATE_LIMITED'
  | 'SERVICE_UNAVAILABLE'
  | 'INTERNAL_ERROR';

export class AppError extends Error {
  public readonly statusCode: number;
  public readonly code: ErrorCode;
  public readonly details?: unknown;

  constructor(statusCode: number, code: ErrorCode, message: string, details?: unknown) {
    super(message);
    this.name = 'AppError';
    this.statusCode = statusCode;
    this.code = code;
    this.details = details;
  }
}

export const REDACTED_LOG_PATHS = [
  'req.headers.authorization',
  'req.headers.apikey',
  'req.headers.cookie',
  'req.body.body',
  'req.body.settings',
  'req.body.audio',
  'req.body.transcript',
  'req.body.clipboard',
  'req.body.apiKey',
  'req.body.geminiApiKey',
  'req.body.secret',
  'req.body.token',
  'req.body.payload',
] as const;

const SENSITIVE_KEY_PATTERN =
  /authorization|apikey|api_key|gemini|secret|password|token|refresh|cookie|audio|transcript|clipboard|note_body/i;

export function redactSensitiveDetails(value: unknown, depth = 0): unknown {
  if (depth > 4 || value === null || value === undefined) return value;
  if (typeof value !== 'object') return value;
  if (Array.isArray(value)) {
    return value.map((item) => redactSensitiveDetails(item, depth + 1));
  }
  const out: Record<string, unknown> = {};
  for (const [key, entry] of Object.entries(value as Record<string, unknown>)) {
    out[key] = SENSITIVE_KEY_PATTERN.test(key)
      ? '[REDACTED]'
      : redactSensitiveDetails(entry, depth + 1);
  }
  return out;
}

export function formatErrorEnvelope(
  code: ErrorCode,
  message: string,
  requestId: string,
  details?: unknown,
) {
  return {
    error: {
      code,
      message,
      requestId,
      ...(details !== undefined ? { details: redactSensitiveDetails(details) } : {}),
    },
  };
}
