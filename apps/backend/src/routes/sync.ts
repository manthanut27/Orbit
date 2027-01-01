import type { FastifyInstance } from 'fastify';
import type { ZodTypeProvider } from 'fastify-type-provider-zod';
import { z } from 'zod';
import { handleDbError } from '../lib/db.js';
import { errorEnvelopeSchema, isoDateTimeSchema, uuidSchema } from '../schemas/common.js';
import {
  targetIdeSchema,
  updateAgenticWorkflowSchema,
  updateAmbientAudioPresetSchema,
  updateHotkeyProfileSchema,
  updateQuickLaunchProfileSchema,
  updateVoiceMacroSchema,
  updateWallpaperSchema,
  updateWindowSnapPresetSchema,
  upsertIdeIntegrationPreferenceSchema,
} from '../schemas/orbitFeatures.js';
import { httpUrlSchema } from './bookmarks.js';
import { assertOwnedStoragePath } from './storage.js';

const syncEntityTypeSchema = z.enum([
  'task',
  'note',
  'reminder',
  'habit',
  'habit_entry',
  'focus_session',
  'layout',
  'shortcut',
  'bookmark',
  'settings',
  'voice_macro',
  'wallpaper',
  'agentic_workflow',
  'ide_preference',
  'window_snap_preset',
  'quick_launch_profile',
  'hotkey_profile',
  'ambient_audio_preset',
]);

type SyncEntityType = z.infer<typeof syncEntityTypeSchema>;

const ENTITY_TABLE_MAP: Record<SyncEntityType, string> = {
  task: 'tasks',
  note: 'notes',
  reminder: 'reminders',
  habit: 'habits',
  habit_entry: 'habit_entries',
  focus_session: 'focus_sessions',
  layout: 'dashboard_layouts',
  shortcut: 'shortcuts',
  bookmark: 'bookmarks',
  settings: 'user_settings',
  voice_macro: 'voice_macros',
  wallpaper: 'wallpapers',
  agentic_workflow: 'agentic_workflows',
  ide_preference: 'ide_integration_preferences',
  window_snap_preset: 'window_snap_presets',
  quick_launch_profile: 'quick_launch_profiles',
  hotkey_profile: 'hotkey_profiles',
  ambient_audio_preset: 'ambient_audio_presets',
};

const CONFLICT_CHECKED_ENTITIES = new Set<SyncEntityType>([
  'task',
  'note',
  'reminder',
  'layout',
  'voice_macro',
  'wallpaper',
  'agentic_workflow',
  'window_snap_preset',
  'quick_launch_profile',
  'hotkey_profile',
  'ambient_audio_preset',
]);

const SOFT_DELETE_ENTITIES = new Set<SyncEntityType>([
  'task',
  'note',
  'reminder',
  'habit',
  'layout',
  'shortcut',
  'bookmark',
  'voice_macro',
  'wallpaper',
  'agentic_workflow',
  'ide_preference',
  'window_snap_preset',
  'quick_launch_profile',
  'hotkey_profile',
  'ambient_audio_preset',
]);

const syncMutationSchema = z.object({
  mutationId: uuidSchema,
  entityType: syncEntityTypeSchema,
  entityId: uuidSchema,
  operation: z.enum(['upsert', 'delete']),
  baseUpdatedAt: isoDateTimeSchema.nullable().optional(),
  payload: z.record(z.unknown()).default({}),
});

const syncMutationResultSchema = z.object({
  mutationId: uuidSchema,
  entityType: syncEntityTypeSchema,
  entityId: uuidSchema,
  status: z.enum(['applied', 'conflict', 'rejected']),
  idempotentReplay: z.boolean().default(false),
  record: z.record(z.unknown()).nullable().optional(),
  serverRecord: z.record(z.unknown()).nullable().optional(),
  reason: z.string().optional(),
});

export function hasConflict(
  serverUpdatedAt: string | undefined,
  baseUpdatedAt: string | null | undefined,
): boolean {
  if (!serverUpdatedAt || !baseUpdatedAt) return false;
  return new Date(serverUpdatedAt).getTime() > new Date(baseUpdatedAt).getTime();
}

export function sanitizeSyncPayload(
  payload: Record<string, unknown>,
  userId: string,
  entityId: string,
  entityType: SyncEntityType,
): Record<string, unknown> {
  const sanitized: Record<string, unknown> = { ...payload };
  // Never trust client-supplied ownership or server-authoritative timestamps
  delete sanitized.user_id;
  delete sanitized.created_at;
  delete sanitized.updated_at;

  if (entityType === 'settings') {
    sanitized.user_id = userId;
    delete sanitized.id;
  } else {
    sanitized.id = entityId;
    sanitized.user_id = userId;
  }
  return sanitized;
}

/** Formats the first Zod validation issue into a safe, concise error message. */
function formatZodIssue(error: z.ZodError, entityType: SyncEntityType): string {
  const issue = error.issues[0];
  if (!issue) return `Invalid ${entityType} payload`;
  const path = issue.path.length > 0 ? `${issue.path.join('.')}: ` : '';
  return `${entityType} ${path}${issue.message}`;
}

/** Validates mandatory safety invariants and Zod schemas for entities pushed via /v1/sync/push. */
export function validateSyncPayload(
  entityType: SyncEntityType,
  sanitized: Record<string, unknown>,
): string | null {
  const candidate: Record<string, unknown> = { ...sanitized };
  const userId = String(candidate.user_id ?? '');
  delete candidate.id;
  delete candidate.user_id;
  delete candidate.deleted_at;

  if (entityType === 'bookmark') {
    if (candidate.url !== undefined) {
      const parsedUrl = httpUrlSchema.safeParse(candidate.url);
      if (!parsedUrl.success) {
        return formatZodIssue(parsedUrl.error, entityType);
      }
    }
    return null;
  }

  if (entityType === 'voice_macro') {
    if (candidate.requires_confirmation === false) {
      return 'voice_macro requires_confirmation cannot be false';
    }
    const parsed = updateVoiceMacroSchema.safeParse(candidate);
    if (!parsed.success) return formatZodIssue(parsed.error, entityType);
    sanitized.requires_confirmation = true;
    return null;
  }

  if (entityType === 'ide_preference') {
    if (candidate.prompt_handoff_confirmation === false) {
      return 'ide_preference prompt_handoff_confirmation cannot be false';
    }
    const ideKeyCheck = targetIdeSchema.safeParse(candidate.ide_key);
    if (!ideKeyCheck.success) {
      return 'ide_preference ide_key must be a valid supported IDE identifier';
    }
    const parsed = upsertIdeIntegrationPreferenceSchema.safeParse(candidate);
    if (!parsed.success) return formatZodIssue(parsed.error, entityType);
    sanitized.prompt_handoff_confirmation = true;
    return null;
  }

  if (entityType === 'wallpaper') {
    const parsed = updateWallpaperSchema.safeParse(candidate);
    if (!parsed.success) return formatZodIssue(parsed.error, entityType);

    if (candidate.storage_path) {
      try {
        assertOwnedStoragePath(userId, String(candidate.storage_path));
      } catch {
        return 'wallpaper storage_path must belong to authenticated user';
      }
      if (
        candidate.source_kind !== 'cloud_synced' ||
        !candidate.storage_consent_at
      ) {
        return 'wallpaper storage_path requires source_kind="cloud_synced" and storage_consent_at';
      }
    }
    return null;
  }

  if (entityType === 'agentic_workflow') {
    const parsed = updateAgenticWorkflowSchema.safeParse(candidate);
    if (!parsed.success) return formatZodIssue(parsed.error, entityType);
    return null;
  }

  if (entityType === 'window_snap_preset') {
    const parsed = updateWindowSnapPresetSchema.safeParse(candidate);
    if (!parsed.success) return formatZodIssue(parsed.error, entityType);
    return null;
  }

  if (entityType === 'quick_launch_profile') {
    const parsed = updateQuickLaunchProfileSchema.safeParse(candidate);
    if (!parsed.success) return formatZodIssue(parsed.error, entityType);
    return null;
  }

  if (entityType === 'hotkey_profile') {
    const parsed = updateHotkeyProfileSchema.safeParse(candidate);
    if (!parsed.success) return formatZodIssue(parsed.error, entityType);
    return null;
  }

  if (entityType === 'ambient_audio_preset') {
    const parsed = updateAmbientAudioPresetSchema.safeParse(candidate);
    if (!parsed.success) return formatZodIssue(parsed.error, entityType);
    return null;
  }

  return null;
}

export function registerSyncRoutes(app: FastifyInstance) {
  const r = app.withTypeProvider<ZodTypeProvider>();

  r.post(
    '/v1/sync/push',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Sync'],
        summary: 'Push offline mutations with idempotency and conflict detection',
        security: [{ bearerAuth: [] }],
        body: z.object({
          mutations: z.array(syncMutationSchema).min(1).max(100),
        }),
        response: {
          200: z.object({
            serverTime: z.string(),
            results: z.array(syncMutationResultSchema),
          }),
          400: errorEnvelopeSchema,
          401: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      const results: Array<z.infer<typeof syncMutationResultSchema>> = [];
      const userId = request.user.id;

      for (const mutation of request.body.mutations) {
        // 1. Idempotency check
        const { data: existingIdem, error: idemErr } = await request.supabase
          .from('sync_idempotency')
          .select('response_payload')
          .eq('user_id', userId)
          .eq('mutation_id', mutation.mutationId)
          .maybeSingle();

        if (idemErr) handleDbError(idemErr, 'Sync idempotency');

        if (existingIdem?.response_payload) {
          const prev = existingIdem.response_payload as z.infer<typeof syncMutationResultSchema>;
          results.push({ ...prev, idempotentReplay: true });
          continue;
        }

        const table = ENTITY_TABLE_MAP[mutation.entityType];
        const idCol = mutation.entityType === 'settings' ? 'user_id' : 'id';
        const targetId = mutation.entityType === 'settings' ? userId : mutation.entityId;

        let result: z.infer<typeof syncMutationResultSchema>;

        if (mutation.operation === 'delete') {
          if (SOFT_DELETE_ENTITIES.has(mutation.entityType)) {
            const { data, error } = await request.supabase
              .from(table)
              .update({ deleted_at: new Date().toISOString() })
              .eq(idCol, targetId)
              .eq('user_id', userId)
              .select('*')
              .maybeSingle();

            if (error) {
              result = {
                mutationId: mutation.mutationId,
                entityType: mutation.entityType,
                entityId: mutation.entityId,
                status: 'rejected',
                idempotentReplay: false,
                reason: 'Failed to delete entity',
              };
            } else {
              result = {
                mutationId: mutation.mutationId,
                entityType: mutation.entityType,
                entityId: mutation.entityId,
                status: 'applied',
                idempotentReplay: false,
                record: (data as Record<string, unknown> | null) ?? null,
              };
            }
          } else {
            result = {
              mutationId: mutation.mutationId,
              entityType: mutation.entityType,
              entityId: mutation.entityId,
              status: 'rejected',
              idempotentReplay: false,
              reason: `Delete is not supported for ${mutation.entityType}`,
            };
          }
        } else {
          // Upsert path with optional optimistic conflict check
          if (CONFLICT_CHECKED_ENTITIES.has(mutation.entityType) && mutation.baseUpdatedAt) {
            const { data: currentRow, error: fetchErr } = await request.supabase
              .from(table)
              .select('*')
              .eq(idCol, targetId)
              .eq('user_id', userId)
              .maybeSingle();

            if (fetchErr) handleDbError(fetchErr, 'Sync fetch');

            if (
              currentRow &&
              hasConflict(
                (currentRow as { updated_at?: string }).updated_at,
                mutation.baseUpdatedAt,
              )
            ) {
              result = {
                mutationId: mutation.mutationId,
                entityType: mutation.entityType,
                entityId: mutation.entityId,
                status: 'conflict',
                idempotentReplay: false,
                serverRecord: currentRow as Record<string, unknown>,
                reason: 'Server record has a newer updated_at than baseUpdatedAt',
              };
              results.push(result);
              continue;
            }
          }

          const sanitized = sanitizeSyncPayload(
            mutation.payload,
            userId,
            mutation.entityId,
            mutation.entityType,
          );

          const safetyError = validateSyncPayload(mutation.entityType, sanitized);
          if (safetyError) {
            result = {
              mutationId: mutation.mutationId,
              entityType: mutation.entityType,
              entityId: mutation.entityId,
              status: 'rejected',
              idempotentReplay: false,
              reason: safetyError,
            };
            results.push(result);
            continue;
          }

          const conflictTarget =
            mutation.entityType === 'ide_preference' ? 'user_id,ide_key' : idCol;

          const { data: upserted, error: upsertErr } = await request.supabase
            .from(table)
            .upsert(sanitized, { onConflict: conflictTarget })
            .select('*')
            .single();

          if (upsertErr) {
            result = {
              mutationId: mutation.mutationId,
              entityType: mutation.entityType,
              entityId: mutation.entityId,
              status: 'rejected',
              idempotentReplay: false,
              reason: 'Invalid entity payload or constraint violation',
            };
          } else {
            result = {
              mutationId: mutation.mutationId,
              entityType: mutation.entityType,
              entityId: mutation.entityId,
              status: 'applied',
              idempotentReplay: false,
              record: upserted as Record<string, unknown>,
            };
          }
        }

        // Record idempotency outcome for applied/rejected mutations
        const { error: idemUpsertErr } = await request.supabase.from('sync_idempotency').upsert(
          {
            user_id: userId,
            mutation_id: mutation.mutationId,
            entity_type: mutation.entityType,
            entity_id: mutation.entityId,
            response_payload: result,
          },
          { onConflict: 'user_id,mutation_id' },
        );
        if (idemUpsertErr) handleDbError(idemUpsertErr, 'Sync idempotency');

        results.push(result);
      }

      return {
        serverTime: new Date().toISOString(),
        results,
      };
    },
  );

  r.get(
    '/v1/sync/pull',
    {
      preHandler: [app.authenticate],
      schema: {
        tags: ['Sync'],
        summary: 'Pull incremental changes and tombstones since a server timestamp',
        security: [{ bearerAuth: [] }],
        querystring: z.object({
          since: isoDateTimeSchema.default('1970-01-01T00:00:00.000Z'),
          limit: z.coerce.number().int().min(1).max(200).default(100),
        }),
        response: {
          200: z.object({
            serverTime: z.string(),
            hasMore: z.boolean(),
            changes: z.object({
              tasks: z.array(z.record(z.unknown())),
              notes: z.array(z.record(z.unknown())),
              reminders: z.array(z.record(z.unknown())),
              habits: z.array(z.record(z.unknown())),
              habit_entries: z.array(z.record(z.unknown())),
              focus_sessions: z.array(z.record(z.unknown())),
              dashboard_layouts: z.array(z.record(z.unknown())),
              shortcuts: z.array(z.record(z.unknown())),
              bookmarks: z.array(z.record(z.unknown())),
              user_settings: z.array(z.record(z.unknown())),
              voice_macros: z.array(z.record(z.unknown())),
              wallpapers: z.array(z.record(z.unknown())),
              agentic_workflows: z.array(z.record(z.unknown())),
              ide_integration_preferences: z.array(z.record(z.unknown())),
              window_snap_presets: z.array(z.record(z.unknown())),
              quick_launch_profiles: z.array(z.record(z.unknown())),
              hotkey_profiles: z.array(z.record(z.unknown())),
              ambient_audio_presets: z.array(z.record(z.unknown())),
            }),
          }),
          401: errorEnvelopeSchema,
        },
      },
    },
    async (request) => {
      const { since, limit } = request.query;
      const userId = request.user.id;
      const serverTime = new Date().toISOString();

      const tables = [
        'tasks',
        'notes',
        'reminders',
        'habits',
        'habit_entries',
        'focus_sessions',
        'dashboard_layouts',
        'shortcuts',
        'bookmarks',
        'user_settings',
        'voice_macros',
        'wallpapers',
        'agentic_workflows',
        'ide_integration_preferences',
        'window_snap_presets',
        'quick_launch_profiles',
        'hotkey_profiles',
        'ambient_audio_presets',
      ] as const;

      const responses = await Promise.all(
        tables.map((tbl) =>
          request.supabase
            .from(tbl)
            .select('*')
            .eq('user_id', userId)
            .gt('updated_at', since)
            .order('updated_at', { ascending: true })
            .limit(limit),
        ),
      );

      for (const res of responses) {
        if (res.error) handleDbError(res.error, 'Sync pull');
      }

      const changes = {
        tasks: responses[0]?.data ?? [],
        notes: responses[1]?.data ?? [],
        reminders: responses[2]?.data ?? [],
        habits: responses[3]?.data ?? [],
        habit_entries: responses[4]?.data ?? [],
        focus_sessions: responses[5]?.data ?? [],
        dashboard_layouts: responses[6]?.data ?? [],
        shortcuts: responses[7]?.data ?? [],
        bookmarks: responses[8]?.data ?? [],
        user_settings: responses[9]?.data ?? [],
        voice_macros: responses[10]?.data ?? [],
        wallpapers: responses[11]?.data ?? [],
        agentic_workflows: responses[12]?.data ?? [],
        ide_integration_preferences: responses[13]?.data ?? [],
        window_snap_presets: responses[14]?.data ?? [],
        quick_launch_profiles: responses[15]?.data ?? [],
        hotkey_profiles: responses[16]?.data ?? [],
        ambient_audio_presets: responses[17]?.data ?? [],
      };

      const hasMore = Object.values(changes).some((arr) => arr.length === limit);

      return { serverTime, hasMore, changes };
    },
  );
}
