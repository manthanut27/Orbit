-- 0003_orbit_features.sql
-- Orbit Phase 1: Additive schema for Top-Edge Widget Access, Full-Screen Mode,
-- Voice Control macros, Live Wallpaper metadata & power policies, Agentic Mode
-- workflows/IDE preferences, and approved Windows workspace/preset profiles.
--
-- Safety & architecture invariants:
--   - Additive and non-destructive; safe to run after 0001 and 0002.
--   - Owner-scoped RLS enabled on every new table; widget_catalog is read-only.
--   - Local-only / transient signals are intentionally EXCLUDED from PostgreSQL:
--     raw voice audio, draft transcripts, live IDE/'/swarm' task status,
--     battery/AC live state, live Git repo status, localhost port lists,
--     live network throughput & VPN state, clipboard contents/transforms,
--     active ambient audio streams, Focus Assist/brightness live state,
--     and idle/break timer counters.
--   - Never store Gemini API keys, IDE tokens, or secrets in these tables.

-- 1. Extend dashboard_layouts with layout mode (overlay vs Orbit Full-Screen Mode)
ALTER TABLE public.dashboard_layouts
  ADD COLUMN IF NOT EXISTS mode TEXT NOT NULL DEFAULT 'overlay';

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_constraint
    WHERE conname = 'chk_dashboard_layouts_mode'
      AND conrelid = 'public.dashboard_layouts'::regclass
  ) THEN
    ALTER TABLE public.dashboard_layouts
      ADD CONSTRAINT chk_dashboard_layouts_mode
      CHECK (mode IN ('overlay', 'fullscreen'));
  END IF;
END;
$$;

CREATE INDEX IF NOT EXISTS idx_dashboard_layouts_user_mode_updated
  ON public.dashboard_layouts (user_id, mode, updated_at DESC);

-- 2. Built-in Widget Catalog (global, read-only for authenticated clients)
CREATE TABLE IF NOT EXISTS public.widget_catalog (
  key TEXT PRIMARY KEY CHECK (char_length(key) BETWEEN 1 AND 80),
  display_name TEXT NOT NULL CHECK (char_length(display_name) BETWEEN 1 AND 120),
  category TEXT NOT NULL CHECK (category IN (
    'productivity',
    'focus',
    'workspace',
    'system',
    'developer',
    'ai',
    'accessibility'
  )),
  supported_modes TEXT[] NOT NULL DEFAULT ARRAY['overlay', 'fullscreen']::text[],
  schema_version INT NOT NULL DEFAULT 1 CHECK (schema_version >= 1),
  is_enabled BOOLEAN NOT NULL DEFAULT true,
  sort_order INT NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT chk_widget_catalog_modes CHECK (
    supported_modes <@ ARRAY['overlay', 'fullscreen', 'top_edge']::text[]
    AND array_length(supported_modes, 1) >= 1
  )
);

-- Seed canonical built-in widgets idempotently
INSERT INTO public.widget_catalog (key, display_name, category, supported_modes, schema_version, sort_order)
VALUES
  ('tasks', 'Tasks', 'productivity', ARRAY['overlay', 'fullscreen']::text[], 1, 10),
  ('notes', 'Notes', 'productivity', ARRAY['overlay', 'fullscreen']::text[], 1, 20),
  ('reminders', 'Reminders', 'productivity', ARRAY['overlay', 'fullscreen']::text[], 1, 30),
  ('habits', 'Habits', 'productivity', ARRAY['overlay', 'fullscreen']::text[], 1, 40),
  ('focus_timer', 'Focus Timer', 'focus', ARRAY['top_edge', 'overlay', 'fullscreen']::text[], 1, 50),
  ('bookmarks', 'Bookmarks', 'workspace', ARRAY['overlay', 'fullscreen']::text[], 1, 60),
  ('shortcuts', 'Quick Shortcuts', 'workspace', ARRAY['top_edge', 'overlay', 'fullscreen']::text[], 1, 70),
  ('clipboard', 'Clipboard History', 'workspace', ARRAY['overlay', 'fullscreen']::text[], 1, 80),
  ('system_stats', 'System Stats', 'system', ARRAY['top_edge', 'overlay', 'fullscreen']::text[], 1, 90),
  ('music_controls', 'Media Controls', 'system', ARRAY['top_edge', 'overlay', 'fullscreen']::text[], 1, 100),
  ('voice_quick_action', 'Voice Control', 'ai', ARRAY['top_edge', 'overlay', 'fullscreen']::text[], 1, 110),
  ('agentic_ai_status', 'Agentic AI Status', 'ai', ARRAY['top_edge', 'overlay', 'fullscreen']::text[], 1, 120),
  ('virtual_desktop_switcher', 'Virtual Desktops', 'workspace', ARRAY['top_edge', 'overlay', 'fullscreen']::text[], 1, 130),
  ('focus_assist', 'Focus Assist / DND', 'focus', ARRAY['top_edge', 'overlay', 'fullscreen']::text[], 1, 140),
  ('display_controls', 'Brightness & Night Light', 'system', ARRAY['top_edge', 'overlay', 'fullscreen']::text[], 1, 150),
  ('ambient_audio_mixer', 'Ambient Audio Mixer', 'focus', ARRAY['top_edge', 'overlay', 'fullscreen']::text[], 1, 160),
  ('break_nudges', 'Break & Hydration Nudges', 'focus', ARRAY['overlay', 'fullscreen']::text[], 1, 170),
  ('git_repo_status', 'Git Repo Status (Opt-In)', 'developer', ARRAY['top_edge', 'overlay', 'fullscreen']::text[], 1, 180),
  ('localhost_port_monitor', 'Localhost Port Monitor', 'developer', ARRAY['top_edge', 'overlay', 'fullscreen']::text[], 1, 190),
  ('network_indicator', 'Network & VPN Indicator', 'system', ARRAY['top_edge', 'overlay', 'fullscreen']::text[], 1, 200),
  ('clipboard_transforms', 'Clipboard Transforms (Local)', 'developer', ARRAY['overlay', 'fullscreen']::text[], 1, 210),
  ('hotkey_profiles', 'Hotkey Profiles', 'accessibility', ARRAY['overlay', 'fullscreen']::text[], 1, 220),
  ('accessibility_sync', 'Accessibility Sync', 'accessibility', ARRAY['overlay', 'fullscreen']::text[], 1, 230)
ON CONFLICT (key) DO UPDATE SET
  display_name = EXCLUDED.display_name,
  category = EXCLUDED.category,
  supported_modes = EXCLUDED.supported_modes,
  schema_version = EXCLUDED.schema_version,
  sort_order = EXCLUDED.sort_order;

-- 3. Voice Macros (metadata and safe templates only — never raw audio or unapproved transcripts)
CREATE TABLE IF NOT EXISTS public.voice_macros (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  name TEXT NOT NULL CHECK (char_length(name) BETWEEN 1 AND 120),
  trigger_phrase TEXT NOT NULL CHECK (char_length(trigger_phrase) BETWEEN 1 AND 200),
  action_category TEXT NOT NULL CHECK (action_category IN ('allowlisted_tool', 'ide_prompt_template')),
  payload JSONB NOT NULL DEFAULT '{}'::jsonb,
  target_ide TEXT CHECK (target_ide IS NULL OR target_ide IN ('antigravity', 'claude_code', 'other')),
  requires_confirmation BOOLEAN NOT NULL DEFAULT true CHECK (requires_confirmation = true),
  is_enabled BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  deleted_at TIMESTAMPTZ
);

CREATE INDEX IF NOT EXISTS idx_voice_macros_user_enabled_updated
  ON public.voice_macros (user_id, is_enabled, updated_at DESC);

-- 4. Wallpapers (metadata & power-policy preferences; local paths live only in SQLite)
CREATE TABLE IF NOT EXISTS public.wallpapers (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  name TEXT NOT NULL CHECK (char_length(name) BETWEEN 1 AND 120),
  media_type TEXT NOT NULL CHECK (media_type IN ('static_image', 'video_loop')),
  source_kind TEXT NOT NULL DEFAULT 'local_only' CHECK (source_kind IN ('local_only', 'cloud_synced')),
  content_hash TEXT CHECK (content_hash IS NULL OR content_hash ~ '^[0-9a-fA-F]{64}$'),
  mime_type TEXT CHECK (mime_type IS NULL OR mime_type IN (
    'image/png',
    'image/jpeg',
    'image/webp',
    'image/gif',
    'video/mp4',
    'video/webm'
  )),
  resolution JSONB,
  storage_path TEXT CHECK (storage_path IS NULL OR char_length(storage_path) BETWEEN 1 AND 512),
  storage_consent_at TIMESTAMPTZ,
  pause_on_battery BOOLEAN NOT NULL DEFAULT true,
  resume_on_ac BOOLEAN NOT NULL DEFAULT true,
  pause_on_power_saver BOOLEAN NOT NULL DEFAULT true,
  low_battery_threshold INT NOT NULL DEFAULT 20 CHECK (low_battery_threshold BETWEEN 5 AND 80),
  fallback_wallpaper_id UUID REFERENCES public.wallpapers(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  deleted_at TIMESTAMPTZ,
  CONSTRAINT chk_wallpapers_cloud_consent CHECK (
    storage_path IS NULL OR (source_kind = 'cloud_synced' AND storage_consent_at IS NOT NULL)
  )
);

CREATE INDEX IF NOT EXISTS idx_wallpapers_user_source_updated
  ON public.wallpapers (user_id, source_kind, updated_at DESC);

-- 5. Agentic Workflows (structured workflow definitions; no arbitrary shell scripts or secrets)
CREATE TABLE IF NOT EXISTS public.agentic_workflows (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  name TEXT NOT NULL CHECK (char_length(name) BETWEEN 1 AND 120),
  description TEXT NOT NULL DEFAULT '' CHECK (char_length(description) <= 1000),
  trigger_ide_scope TEXT NOT NULL DEFAULT 'any_supported' CHECK (trigger_ide_scope IN ('antigravity', 'claude_code', 'any_supported')),
  definition JSONB NOT NULL DEFAULT '{"steps": []}'::jsonb,
  schema_version INT NOT NULL DEFAULT 1 CHECK (schema_version >= 1),
  is_enabled BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  deleted_at TIMESTAMPTZ
);

CREATE INDEX IF NOT EXISTS idx_agentic_workflows_user_enabled_updated
  ON public.agentic_workflows (user_id, is_enabled, updated_at DESC);

-- 6. IDE Integration Preferences (UI/hook prefs only; live task & /swarm status stays local)
CREATE TABLE IF NOT EXISTS public.ide_integration_preferences (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  ide_key TEXT NOT NULL CHECK (ide_key IN ('antigravity', 'claude_code', 'other')),
  detection_enabled BOOLEAN NOT NULL DEFAULT true,
  status_icon_enabled BOOLEAN NOT NULL DEFAULT true,
  swarm_indicator_enabled BOOLEAN NOT NULL DEFAULT true,
  prompt_handoff_confirmation BOOLEAN NOT NULL DEFAULT true CHECK (prompt_handoff_confirmation = true),
  icon_preferences JSONB NOT NULL DEFAULT '{}'::jsonb,
  hook_mode TEXT NOT NULL DEFAULT 'process_only' CHECK (hook_mode IN ('none', 'status_file', 'local_ipc', 'process_only')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  deleted_at TIMESTAMPTZ,
  CONSTRAINT uq_ide_integration_prefs_user_ide UNIQUE (user_id, ide_key)
);

CREATE INDEX IF NOT EXISTS idx_ide_integration_prefs_user_updated
  ON public.ide_integration_preferences (user_id, updated_at DESC);

-- 7. Window Snap Presets (normalized zone ratios; machine-specific handles stay local)
CREATE TABLE IF NOT EXISTS public.window_snap_presets (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  name TEXT NOT NULL CHECK (char_length(name) BETWEEN 1 AND 120),
  monitor_count_hint INT CHECK (monitor_count_hint IS NULL OR monitor_count_hint >= 1),
  zones JSONB NOT NULL DEFAULT '[]'::jsonb,
  is_enabled BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  deleted_at TIMESTAMPTZ
);

CREATE INDEX IF NOT EXISTS idx_window_snap_presets_user_updated
  ON public.window_snap_presets (user_id, updated_at DESC);

-- 8. Quick-Launch Profiles (ordered allowlisted targets validated locally before launch)
CREATE TABLE IF NOT EXISTS public.quick_launch_profiles (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  name TEXT NOT NULL CHECK (char_length(name) BETWEEN 1 AND 120),
  items JSONB NOT NULL DEFAULT '[]'::jsonb,
  linked_mode TEXT CHECK (linked_mode IS NULL OR linked_mode IN ('overlay', 'fullscreen')),
  is_enabled BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  deleted_at TIMESTAMPTZ
);

CREATE INDEX IF NOT EXISTS idx_quick_launch_profiles_user_updated
  ON public.quick_launch_profiles (user_id, updated_at DESC);

-- 9. Hotkey Profiles (action-to-shortcut bindings; reserved OS combos rejected in app/API)
CREATE TABLE IF NOT EXISTS public.hotkey_profiles (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  name TEXT NOT NULL CHECK (char_length(name) BETWEEN 1 AND 120),
  bindings JSONB NOT NULL DEFAULT '{}'::jsonb,
  is_active BOOLEAN NOT NULL DEFAULT false,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  deleted_at TIMESTAMPTZ
);

CREATE INDEX IF NOT EXISTS idx_hotkey_profiles_user_updated
  ON public.hotkey_profiles (user_id, updated_at DESC);

-- 10. Ambient Audio Presets (track mix/volume JSON referencing built-in local tracks; no audio blobs)
CREATE TABLE IF NOT EXISTS public.ambient_audio_presets (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  name TEXT NOT NULL CHECK (char_length(name) BETWEEN 1 AND 120),
  mix JSONB NOT NULL DEFAULT '[]'::jsonb,
  master_volume NUMERIC(4, 3) NOT NULL DEFAULT 0.700 CHECK (master_volume >= 0 AND master_volume <= 1),
  is_muted BOOLEAN NOT NULL DEFAULT false,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  deleted_at TIMESTAMPTZ
);

CREATE INDEX IF NOT EXISTS idx_ambient_audio_presets_user_updated
  ON public.ambient_audio_presets (user_id, updated_at DESC);

-- 11. Reuse server-authoritative updated_at trigger function from 0002
DO $$
DECLARE
  tbl TEXT;
BEGIN
  FOR tbl IN
    SELECT unnest(ARRAY[
      'widget_catalog',
      'voice_macros',
      'wallpapers',
      'agentic_workflows',
      'ide_integration_preferences',
      'window_snap_presets',
      'quick_launch_profiles',
      'hotkey_profiles',
      'ambient_audio_presets'
    ])
  LOOP
    EXECUTE format('DROP TRIGGER IF EXISTS trg_%I_updated_at ON public.%I;', tbl, tbl);
    EXECUTE format(
      'CREATE TRIGGER trg_%I_updated_at BEFORE UPDATE ON public.%I FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();',
      tbl, tbl
    );
  END LOOP;
END;
$$;

-- 12. Enable Row Level Security on every new table
ALTER TABLE public.widget_catalog ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.voice_macros ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.wallpapers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.agentic_workflows ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ide_integration_preferences ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.window_snap_presets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.quick_launch_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hotkey_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ambient_audio_presets ENABLE ROW LEVEL SECURITY;

-- widget_catalog: read-only for authenticated clients (no client insert/update/delete policies)
DROP POLICY IF EXISTS widget_catalog_select_authenticated ON public.widget_catalog;
CREATE POLICY widget_catalog_select_authenticated ON public.widget_catalog
  FOR SELECT TO authenticated
  USING (true);

-- Owner-scoped RLS policies for all 8 new user-owned tables
DO $$
DECLARE
  tbl TEXT;
BEGIN
  FOR tbl IN
    SELECT unnest(ARRAY[
      'voice_macros',
      'wallpapers',
      'agentic_workflows',
      'ide_integration_preferences',
      'window_snap_presets',
      'quick_launch_profiles',
      'hotkey_profiles',
      'ambient_audio_presets'
    ])
  LOOP
    EXECUTE format('DROP POLICY IF EXISTS %I_select_own ON public.%I;', tbl, tbl);
    EXECUTE format('DROP POLICY IF EXISTS %I_insert_own ON public.%I;', tbl, tbl);
    EXECUTE format('DROP POLICY IF EXISTS %I_update_own ON public.%I;', tbl, tbl);
    EXECUTE format('DROP POLICY IF EXISTS %I_delete_own ON public.%I;', tbl, tbl);

    EXECUTE format('CREATE POLICY %I_select_own ON public.%I FOR SELECT USING (auth.uid() = user_id);', tbl, tbl);
    EXECUTE format('CREATE POLICY %I_insert_own ON public.%I FOR INSERT WITH CHECK (auth.uid() = user_id);', tbl, tbl);
    EXECUTE format('CREATE POLICY %I_update_own ON public.%I FOR UPDATE USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id);', tbl, tbl);
    EXECUTE format('CREATE POLICY %I_delete_own ON public.%I FOR DELETE USING (auth.uid() = user_id);', tbl, tbl);
  END LOOP;
END;
$$;

-- 13. Opt-in private Storage bucket for explicitly consented wallpaper uploads
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'orbit-wallpapers',
  'orbit-wallpapers',
  false,
  52428800,
  ARRAY['image/png', 'image/jpeg', 'image/webp', 'image/gif', 'video/mp4', 'video/webm']::text[]
)
ON CONFLICT (id) DO NOTHING;

DROP POLICY IF EXISTS orbit_wallpapers_select_own ON storage.objects;
CREATE POLICY orbit_wallpapers_select_own ON storage.objects
  FOR SELECT USING (
    bucket_id = 'orbit-wallpapers'
    AND (storage.foldername(name))[1] = auth.uid()::text
  );

DROP POLICY IF EXISTS orbit_wallpapers_insert_own ON storage.objects;
CREATE POLICY orbit_wallpapers_insert_own ON storage.objects
  FOR INSERT WITH CHECK (
    bucket_id = 'orbit-wallpapers'
    AND (storage.foldername(name))[1] = auth.uid()::text
  );

DROP POLICY IF EXISTS orbit_wallpapers_update_own ON storage.objects;
CREATE POLICY orbit_wallpapers_update_own ON storage.objects
  FOR UPDATE USING (
    bucket_id = 'orbit-wallpapers'
    AND (storage.foldername(name))[1] = auth.uid()::text
  ) WITH CHECK (
    bucket_id = 'orbit-wallpapers'
    AND (storage.foldername(name))[1] = auth.uid()::text
  );

DROP POLICY IF EXISTS orbit_wallpapers_delete_own ON storage.objects;
CREATE POLICY orbit_wallpapers_delete_own ON storage.objects
  FOR DELETE USING (
    bucket_id = 'orbit-wallpapers'
    AND (storage.foldername(name))[1] = auth.uid()::text
  );

-- =============================================================================
-- ROLLBACK PLAN (manual execution only; back up data before running)
-- =============================================================================
-- DROP POLICY IF EXISTS orbit_wallpapers_delete_own ON storage.objects;
-- DROP POLICY IF EXISTS orbit_wallpapers_update_own ON storage.objects;
-- DROP POLICY IF EXISTS orbit_wallpapers_insert_own ON storage.objects;
-- DROP POLICY IF EXISTS orbit_wallpapers_select_own ON storage.objects;
-- DELETE FROM storage.buckets WHERE id = 'orbit-wallpapers';
-- DROP TABLE IF EXISTS public.ambient_audio_presets;
-- DROP TABLE IF EXISTS public.hotkey_profiles;
-- DROP TABLE IF EXISTS public.quick_launch_profiles;
-- DROP TABLE IF EXISTS public.window_snap_presets;
-- DROP TABLE IF EXISTS public.ide_integration_preferences;
-- DROP TABLE IF EXISTS public.agentic_workflows;
-- DROP TABLE IF EXISTS public.wallpapers;
-- DROP TABLE IF EXISTS public.voice_macros;
-- DROP TABLE IF EXISTS public.widget_catalog;
-- DROP INDEX IF EXISTS public.idx_dashboard_layouts_user_mode_updated;
-- ALTER TABLE public.dashboard_layouts DROP CONSTRAINT IF EXISTS chk_dashboard_layouts_mode;
-- ALTER TABLE public.dashboard_layouts DROP COLUMN IF EXISTS mode;
