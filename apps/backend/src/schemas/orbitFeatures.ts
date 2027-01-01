import { z } from 'zod';
import { isoDateTimeSchema, uuidSchema } from './common.js';

export const WALLPAPER_BUCKET = 'orbit-wallpapers';
export const WALLPAPER_MAX_BYTES = 52_428_800; // 50 MiB

export const layoutModeSchema = z.enum(['overlay', 'fullscreen']);
export type LayoutMode = z.infer<typeof layoutModeSchema>;

export const widgetCategorySchema = z.enum([
  'productivity',
  'focus',
  'workspace',
  'system',
  'developer',
  'ai',
  'accessibility',
]);

export const widgetCatalogItemSchema = z.object({
  key: z.string(),
  display_name: z.string(),
  category: widgetCategorySchema,
  supported_modes: z.array(z.enum(['overlay', 'fullscreen', 'top_edge'])),
  schema_version: z.number().int(),
  is_enabled: z.boolean(),
  sort_order: z.number().int(),
  created_at: z.string(),
  updated_at: z.string(),
});

// Safe file name for opt-in wallpaper uploads (no traversal or path separators)
export const safeWallpaperFileNameSchema = z
  .string()
  .min(1)
  .max(200)
  .regex(/^[a-zA-Z0-9._-]+$/, 'File name may only contain letters, numbers, dots, underscores, and hyphens')
  .refine((name) => !name.includes('..'), 'Path traversal is not allowed');

// 1. Voice Macros (metadata/templates only — never raw audio or unapproved transcripts)
export const voiceMacroActionCategorySchema = z.enum([
  'allowlisted_tool',
  'ide_prompt_template',
]);
export const targetIdeSchema = z.enum([
  'antigravity',
  'claude_code',
  'claude_desktop',
  'chatgpt_desktop',
  'other',
]);

export const voiceMacroSchema = z.object({
  id: uuidSchema,
  user_id: uuidSchema,
  name: z.string(),
  trigger_phrase: z.string(),
  action_category: voiceMacroActionCategorySchema,
  payload: z.record(z.unknown()),
  target_ide: targetIdeSchema.nullable(),
  requires_confirmation: z.boolean(),
  is_enabled: z.boolean(),
  created_at: z.string(),
  updated_at: z.string(),
  deleted_at: z.string().nullable(),
});

export const createVoiceMacroSchema = z
  .object({
    id: uuidSchema.optional(),
    name: z.string().min(1).max(120),
    trigger_phrase: z.string().min(1).max(200),
    action_category: voiceMacroActionCategorySchema,
    payload: z.record(z.unknown()).default({}),
    target_ide: targetIdeSchema.nullable().optional(),
    requires_confirmation: z.literal(true).default(true),
    is_enabled: z.boolean().default(true),
  })
  .strict();

export const updateVoiceMacroSchema = z
  .object({
    name: z.string().min(1).max(120).optional(),
    trigger_phrase: z.string().min(1).max(200).optional(),
    action_category: voiceMacroActionCategorySchema.optional(),
    payload: z.record(z.unknown()).optional(),
    target_ide: targetIdeSchema.nullable().optional(),
    requires_confirmation: z.literal(true).optional(),
    is_enabled: z.boolean().optional(),
  })
  .strict();

// 2. Wallpapers (metadata & power-policy preferences; local paths live only in SQLite)
export const wallpaperMediaTypeSchema = z.enum(['static_image', 'video_loop']);
export const wallpaperSourceKindSchema = z.enum(['local_only', 'cloud_synced']);
export const wallpaperMimeTypeSchema = z.enum([
  'image/png',
  'image/jpeg',
  'image/webp',
  'image/gif',
  'video/mp4',
  'video/webm',
]);

export const wallpaperSchema = z.object({
  id: uuidSchema,
  user_id: uuidSchema,
  name: z.string(),
  media_type: wallpaperMediaTypeSchema,
  source_kind: wallpaperSourceKindSchema,
  content_hash: z.string().nullable(),
  mime_type: wallpaperMimeTypeSchema.nullable(),
  resolution: z.record(z.unknown()).nullable(),
  storage_path: z.string().nullable(),
  storage_consent_at: z.string().nullable(),
  pause_on_battery: z.boolean(),
  resume_on_ac: z.boolean(),
  pause_on_power_saver: z.boolean(),
  low_battery_threshold: z.number().int(),
  fallback_wallpaper_id: uuidSchema.nullable(),
  created_at: z.string(),
  updated_at: z.string(),
  deleted_at: z.string().nullable(),
});

export const createWallpaperSchema = z
  .object({
    id: uuidSchema.optional(),
    name: z.string().min(1).max(120),
    media_type: wallpaperMediaTypeSchema,
    source_kind: wallpaperSourceKindSchema.default('local_only'),
    content_hash: z
      .string()
      .regex(/^[0-9a-fA-F]{64}$/, 'Must be a SHA-256 hex digest')
      .nullable()
      .optional(),
    mime_type: wallpaperMimeTypeSchema.nullable().optional(),
    resolution: z.record(z.unknown()).nullable().optional(),
    storage_path: z.string().min(1).max(512).nullable().optional(),
    storage_consent_at: isoDateTimeSchema.nullable().optional(),
    pause_on_battery: z.boolean().default(true),
    resume_on_ac: z.boolean().default(true),
    pause_on_power_saver: z.boolean().default(true),
    low_battery_threshold: z.number().int().min(5).max(80).default(20),
    fallback_wallpaper_id: uuidSchema.nullable().optional(),
  })
  .strict()
  .refine(
    (w) =>
      !w.storage_path ||
      (w.source_kind === 'cloud_synced' && Boolean(w.storage_consent_at)),
    {
      message: 'storage_path requires source_kind="cloud_synced" and storage_consent_at',
      path: ['storage_consent_at'],
    },
  );

export const updateWallpaperSchema = z
  .object({
    name: z.string().min(1).max(120).optional(),
    media_type: wallpaperMediaTypeSchema.optional(),
    source_kind: wallpaperSourceKindSchema.optional(),
    content_hash: z
      .string()
      .regex(/^[0-9a-fA-F]{64}$/, 'Must be a SHA-256 hex digest')
      .nullable()
      .optional(),
    mime_type: wallpaperMimeTypeSchema.nullable().optional(),
    resolution: z.record(z.unknown()).nullable().optional(),
    storage_path: z.string().min(1).max(512).nullable().optional(),
    storage_consent_at: isoDateTimeSchema.nullable().optional(),
    pause_on_battery: z.boolean().optional(),
    resume_on_ac: z.boolean().optional(),
    pause_on_power_saver: z.boolean().optional(),
    low_battery_threshold: z.number().int().min(5).max(80).optional(),
    fallback_wallpaper_id: uuidSchema.nullable().optional(),
  })
  .strict()
  .superRefine((w, ctx) => {
    if (w.storage_path) {
      if (w.source_kind !== undefined && w.source_kind !== 'cloud_synced') {
        ctx.addIssue({
          code: z.ZodIssueCode.custom,
          message: 'storage_path requires source_kind="cloud_synced" and storage_consent_at',
          path: ['source_kind'],
        });
      }
      if (w.storage_consent_at === null) {
        ctx.addIssue({
          code: z.ZodIssueCode.custom,
          message: 'storage_path requires source_kind="cloud_synced" and storage_consent_at',
          path: ['storage_consent_at'],
        });
      }
    }
  });

export const wallpaperUploadUrlRequestSchema = z
  .object({
    fileName: safeWallpaperFileNameSchema,
    mimeType: wallpaperMimeTypeSchema,
    fileSizeBytes: z.number().int().min(1).max(WALLPAPER_MAX_BYTES),
    consent: z.literal(true),
  })
  .strict();

// 3. Agentic Workflows
export const triggerIdeScopeSchema = z.enum([
  'antigravity',
  'claude_code',
  'claude_desktop',
  'chatgpt_desktop',
  'any_supported',
]);

export const agenticWorkflowStepSchema = z.object({
  id: z.string().min(1).max(80),
  title: z.string().min(1).max(200),
  kind: z.enum(['checklist', 'prompt_template', 'allowlisted_tool']),
  payload: z.record(z.unknown()).default({}),
});

export const agenticWorkflowDefinitionSchema = z.object({
  steps: z.array(agenticWorkflowStepSchema).max(50).default([]),
});

export const agenticWorkflowSchema = z.object({
  id: uuidSchema,
  user_id: uuidSchema,
  name: z.string(),
  description: z.string(),
  trigger_ide_scope: triggerIdeScopeSchema,
  definition: z.record(z.unknown()),
  schema_version: z.number().int(),
  is_enabled: z.boolean(),
  created_at: z.string(),
  updated_at: z.string(),
  deleted_at: z.string().nullable(),
});

export const createAgenticWorkflowSchema = z
  .object({
    id: uuidSchema.optional(),
    name: z.string().min(1).max(120),
    description: z.string().max(1000).default(''),
    trigger_ide_scope: triggerIdeScopeSchema.default('any_supported'),
    definition: agenticWorkflowDefinitionSchema.default({ steps: [] }),
    schema_version: z.number().int().min(1).default(1),
    is_enabled: z.boolean().default(true),
  })
  .strict();

export const updateAgenticWorkflowSchema = z
  .object({
    name: z.string().min(1).max(120).optional(),
    description: z.string().max(1000).optional(),
    trigger_ide_scope: triggerIdeScopeSchema.optional(),
    definition: agenticWorkflowDefinitionSchema.optional(),
    schema_version: z.number().int().min(1).optional(),
    is_enabled: z.boolean().optional(),
  })
  .strict();

// 4. IDE Integration Preferences (NO live task or /swarm status)
export const hookModeSchema = z.enum([
  'none',
  'status_file',
  'local_ipc',
  'process_only',
]);

export const ideIntegrationPreferenceSchema = z.object({
  id: uuidSchema,
  user_id: uuidSchema,
  ide_key: targetIdeSchema,
  detection_enabled: z.boolean(),
  status_icon_enabled: z.boolean(),
  swarm_indicator_enabled: z.boolean(),
  prompt_handoff_confirmation: z.boolean(),
  icon_preferences: z.record(z.unknown()),
  hook_mode: hookModeSchema,
  created_at: z.string(),
  updated_at: z.string(),
  deleted_at: z.string().nullable(),
});

export const upsertIdeIntegrationPreferenceSchema = z
  .object({
    ide_key: targetIdeSchema,
    detection_enabled: z.boolean().default(true),
    status_icon_enabled: z.boolean().default(true),
    swarm_indicator_enabled: z.boolean().default(true),
    prompt_handoff_confirmation: z.literal(true).default(true),
    icon_preferences: z.record(z.unknown()).default({}),
    hook_mode: hookModeSchema.default('process_only'),
  })
  .strict();

// 5. Window Snap Presets
export const snapZoneSchema = z.object({
  id: z.string().min(1).max(80),
  monitorIndex: z.number().int().min(0).max(16).default(0),
  x: z.number().min(0).max(1),
  y: z.number().min(0).max(1),
  width: z.number().positive().max(1),
  height: z.number().positive().max(1),
});

export const windowSnapPresetSchema = z.object({
  id: uuidSchema,
  user_id: uuidSchema,
  name: z.string(),
  monitor_count_hint: z.number().int().nullable(),
  zones: z.array(z.record(z.unknown())),
  is_enabled: z.boolean(),
  created_at: z.string(),
  updated_at: z.string(),
  deleted_at: z.string().nullable(),
});

export const createWindowSnapPresetSchema = z
  .object({
    id: uuidSchema.optional(),
    name: z.string().min(1).max(120),
    monitor_count_hint: z.number().int().min(1).max(16).nullable().optional(),
    zones: z.array(snapZoneSchema).max(32).default([]),
    is_enabled: z.boolean().default(true),
  })
  .strict();

export const updateWindowSnapPresetSchema = z
  .object({
    name: z.string().min(1).max(120).optional(),
    monitor_count_hint: z.number().int().min(1).max(16).nullable().optional(),
    zones: z.array(snapZoneSchema).max(32).optional(),
    is_enabled: z.boolean().optional(),
  })
  .strict();

// 6. Quick-Launch Profiles (rejects raw shell invocations and unsafe schemes)
const UNSAFE_LAUNCH_TARGET_PATTERN =
  /^(?:javascript|vbscript|data):|\b(?:powershell|pwsh|cmd\.exe|wscript|cscript|bash|sh)\b\s+(?:-c|-command|\/c|\/k)/i;

export function isSafeQuickLaunchTarget(type: 'app' | 'folder' | 'url', target: string): boolean {
  const trimmed = target.trim();
  if (!trimmed || UNSAFE_LAUNCH_TARGET_PATTERN.test(trimmed)) return false;
  if (type === 'url') {
    try {
      const parsed = new URL(trimmed);
      return parsed.protocol === 'https:' || parsed.protocol === 'http:';
    } catch {
      return false;
    }
  }
  return !trimmed.includes('\0') && !trimmed.includes('..');
}

export const quickLaunchItemSchema = z
  .object({
    type: z.enum(['app', 'folder', 'url']),
    label: z.string().min(1).max(120),
    target: z.string().min(1).max(2048),
  })
  .refine((item) => isSafeQuickLaunchTarget(item.type, item.target), {
    message: 'Unsafe or invalid quick-launch target',
    path: ['target'],
  });

export const quickLaunchProfileSchema = z.object({
  id: uuidSchema,
  user_id: uuidSchema,
  name: z.string(),
  items: z.array(z.record(z.unknown())),
  linked_mode: layoutModeSchema.nullable(),
  is_enabled: z.boolean(),
  created_at: z.string(),
  updated_at: z.string(),
  deleted_at: z.string().nullable(),
});

export const createQuickLaunchProfileSchema = z
  .object({
    id: uuidSchema.optional(),
    name: z.string().min(1).max(120),
    items: z.array(quickLaunchItemSchema).max(30).default([]),
    linked_mode: layoutModeSchema.nullable().optional(),
    is_enabled: z.boolean().default(true),
  })
  .strict();

export const updateQuickLaunchProfileSchema = z
  .object({
    name: z.string().min(1).max(120).optional(),
    items: z.array(quickLaunchItemSchema).max(30).optional(),
    linked_mode: layoutModeSchema.nullable().optional(),
    is_enabled: z.boolean().optional(),
  })
  .strict();

// 7. Hotkey Profiles (rejects reserved OS shortcuts)
const RESERVED_OS_SHORTCUTS = new Set([
  'ctrl+alt+delete',
  'ctrl+alt+del',
  'win+l',
  'alt+tab',
  'alt+f4',
  'win+d',
  'ctrl+shift+esc',
]);

export function isReservedOsShortcut(combo: string): boolean {
  const normalized = combo
    .toLowerCase()
    .split('+')
    .map((p) => p.trim())
    .filter(Boolean)
    .join('+');
  return RESERVED_OS_SHORTCUTS.has(normalized);
}

export const hotkeyBindingsSchema = z
  .record(z.string().min(1).max(80), z.string().min(1).max(60))
  .refine(
    (bindings) => Object.values(bindings).every((combo) => !isReservedOsShortcut(combo)),
    { message: 'Reserved Windows OS shortcuts cannot be assigned' },
  );

export const hotkeyProfileSchema = z.object({
  id: uuidSchema,
  user_id: uuidSchema,
  name: z.string(),
  bindings: z.record(z.string()),
  is_active: z.boolean(),
  created_at: z.string(),
  updated_at: z.string(),
  deleted_at: z.string().nullable(),
});

export const createHotkeyProfileSchema = z
  .object({
    id: uuidSchema.optional(),
    name: z.string().min(1).max(120),
    bindings: hotkeyBindingsSchema.default({}),
    is_active: z.boolean().default(false),
  })
  .strict();

export const updateHotkeyProfileSchema = z
  .object({
    name: z.string().min(1).max(120).optional(),
    bindings: hotkeyBindingsSchema.optional(),
    is_active: z.boolean().optional(),
  })
  .strict();

// 8. Ambient Audio Presets (mix metadata only; no binary audio blobs)
export const ambientTrackMixSchema = z.object({
  trackId: z
    .string()
    .min(1)
    .max(80)
    .regex(/^[a-z0-9_-]+$/, 'trackId must be a lowercase built-in track identifier'),
  volume: z.number().min(0).max(1),
  enabled: z.boolean().default(true),
});

export const ambientAudioPresetSchema = z.object({
  id: uuidSchema,
  user_id: uuidSchema,
  name: z.string(),
  mix: z.array(z.record(z.unknown())),
  master_volume: z.number(),
  is_muted: z.boolean(),
  created_at: z.string(),
  updated_at: z.string(),
  deleted_at: z.string().nullable(),
});

export const createAmbientAudioPresetSchema = z
  .object({
    id: uuidSchema.optional(),
    name: z.string().min(1).max(120),
    mix: z.array(ambientTrackMixSchema).max(16).default([]),
    master_volume: z.number().min(0).max(1).default(0.7),
    is_muted: z.boolean().default(false),
  })
  .strict();

export const updateAmbientAudioPresetSchema = z
  .object({
    name: z.string().min(1).max(120).optional(),
    mix: z.array(ambientTrackMixSchema).max(16).optional(),
    master_volume: z.number().min(0).max(1).optional(),
    is_muted: z.boolean().optional(),
  })
  .strict();
