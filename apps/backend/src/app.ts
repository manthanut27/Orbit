import Fastify, { type FastifyError, type FastifyInstance } from 'fastify';
import cors from '@fastify/cors';
import helmet from '@fastify/helmet';
import rateLimit from '@fastify/rate-limit';
import swagger from '@fastify/swagger';
import swaggerUi from '@fastify/swagger-ui';
import {
  jsonSchemaTransform,
  serializerCompiler,
  validatorCompiler,
} from 'fastify-type-provider-zod';
import type { Env } from './config/env.js';
import { AppError, formatErrorEnvelope, REDACTED_LOG_PATHS } from './lib/errors.js';
import { createSupabaseFactory, type SupabaseFactory } from './lib/supabase.js';
import { registerAuthDecorator } from './plugins/auth.js';
import { registerAgenticRoutes } from './routes/agentic.js';
import { registerAmbientAudioPresetRoutes } from './routes/ambientAudioPresets.js';
import { registerBookmarkRoutes } from './routes/bookmarks.js';
import { registerFocusRoutes } from './routes/focus.js';
import { registerHabitRoutes } from './routes/habits.js';
import { registerHealthRoutes } from './routes/health.js';
import { registerHotkeyProfileRoutes } from './routes/hotkeyProfiles.js';
import { registerLayoutRoutes } from './routes/layouts.js';
import { registerMeRoutes } from './routes/me.js';
import { registerNoteRoutes } from './routes/notes.js';
import { registerQuickLaunchProfileRoutes } from './routes/quickLaunchProfiles.js';
import { registerReminderRoutes } from './routes/reminders.js';
import { registerResearchRoutes, type SearchProvider } from './routes/research.js';
import { registerShortcutRoutes } from './routes/shortcuts.js';
import { registerStorageRoutes } from './routes/storage.js';
import { registerSyncRoutes } from './routes/sync.js';
import { registerTaskRoutes } from './routes/tasks.js';
import { registerVoiceMacroRoutes } from './routes/voiceMacros.js';
import { registerWallpaperRoutes } from './routes/wallpapers.js';
import { registerWidgetRoutes } from './routes/widgets.js';
import { registerWindowSnapPresetRoutes } from './routes/windowSnapPresets.js';

export interface BuildAppOptions {
  env: Env;
  supabaseFactory?: SupabaseFactory;
  searchProvider?: SearchProvider | null;
}

export async function buildApp(options: BuildAppOptions): Promise<FastifyInstance> {
  const { env } = options;
  const app = Fastify({
    bodyLimit: 1048576, // 1 MiB
    logger:
      env.NODE_ENV === 'test'
        ? false
        : {
            level: env.LOG_LEVEL,
            redact: {
              paths: [...REDACTED_LOG_PATHS],
              censor: '[REDACTED]',
            },
          },
  });

  app.setValidatorCompiler(validatorCompiler);
  app.setSerializerCompiler(serializerCompiler);

  await app.register(helmet, { contentSecurityPolicy: false });
  await app.register(cors, {
    origin: env.CORS_ORIGINS.split(',').map((o) => o.trim()),
    credentials: false,
  });
  await app.register(rateLimit, {
    max: 120,
    timeWindow: '1 minute',
  });

  await app.register(swagger, {
    openapi: {
      info: {
        title: 'Orbit Backend API',
        description: 'Windows Productivity Companion REST & Sync API',
        version: '0.1.0',
      },
      components: {
        securitySchemes: {
          bearerAuth: {
            type: 'http',
            scheme: 'bearer',
            bearerFormat: 'JWT',
          },
        },
      },
    },
    transform: jsonSchemaTransform,
  });

  await app.register(swaggerUi, {
    routePrefix: '/documentation',
  });

  const supabaseFactory = options.supabaseFactory ?? createSupabaseFactory(env);
  registerAuthDecorator(app, supabaseFactory);

  app.setErrorHandler((err: FastifyError | AppError, request, reply) => {
    if (err instanceof AppError) {
      return reply
        .code(err.statusCode)
        .send(formatErrorEnvelope(err.code, err.message, request.id, err.details));
    }

    if (err.validation) {
      return reply
        .code(400)
        .send(formatErrorEnvelope('VALIDATION_ERROR', 'Request validation failed', request.id, err.validation));
    }

    if (err.statusCode === 429) {
      return reply
        .code(429)
        .send(formatErrorEnvelope('RATE_LIMITED', 'Too many requests', request.id));
    }

    request.log.error({ err: { message: err.message, name: err.name } }, 'Unhandled server error');
    return reply
      .code(500)
      .send(formatErrorEnvelope('INTERNAL_ERROR', 'An unexpected error occurred', request.id));
  });

  registerHealthRoutes(app, env);
  registerMeRoutes(app);
  registerTaskRoutes(app);
  registerNoteRoutes(app);
  registerReminderRoutes(app);
  registerHabitRoutes(app);
  registerFocusRoutes(app);
  registerLayoutRoutes(app);
  registerWidgetRoutes(app);
  registerVoiceMacroRoutes(app);
  registerWallpaperRoutes(app, { env });
  registerAgenticRoutes(app);
  registerWindowSnapPresetRoutes(app);
  registerQuickLaunchProfileRoutes(app);
  registerHotkeyProfileRoutes(app);
  registerAmbientAudioPresetRoutes(app);
  registerShortcutRoutes(app);
  registerBookmarkRoutes(app);
  registerStorageRoutes(app, env);
  registerSyncRoutes(app);
  registerResearchRoutes(app, env, options.searchProvider);

  return app;
}
