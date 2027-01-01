-- 0004_align_ide_enums_and_indexes.sql
-- Orbit Phase 2: Align IDE enum CHECK constraints with apps/backend/src/schemas/orbitFeatures.ts,
-- add missing foreign-key/lookup indexes, and enforce partial unique indexes for default layouts
-- and active hotkey profiles.
--
-- Notes:
--   - Additive and non-destructive; safe to run after 0001, 0002, and 0003.
--   - Retains backward compatibility with 'claude_code' while adding 'claude_desktop' and 'chatgpt_desktop'.
--   - dashboard_layouts default uniqueness is scoped per (user_id, mode) so users may keep one
--     default overlay layout and one default fullscreen layout simultaneously.

-- 1. Align voice_macros.target_ide CHECK constraint
DO $$
DECLARE
  con RECORD;
BEGIN
  FOR con IN
    SELECT c.conname
    FROM pg_constraint c
    WHERE c.conrelid = 'public.voice_macros'::regclass
      AND c.contype = 'c'
      AND pg_get_constraintdef(c.oid) ILIKE '%target_ide%'
  LOOP
    EXECUTE format('ALTER TABLE public.voice_macros DROP CONSTRAINT IF EXISTS %I;', con.conname);
  END LOOP;
END;
$$;

ALTER TABLE public.voice_macros
  ADD CONSTRAINT chk_voice_macros_target_ide
  CHECK (
    target_ide IS NULL
    OR target_ide IN ('antigravity', 'claude_code', 'claude_desktop', 'chatgpt_desktop', 'other')
  );

-- 2. Align agentic_workflows.trigger_ide_scope CHECK constraint
DO $$
DECLARE
  con RECORD;
BEGIN
  FOR con IN
    SELECT c.conname
    FROM pg_constraint c
    WHERE c.conrelid = 'public.agentic_workflows'::regclass
      AND c.contype = 'c'
      AND pg_get_constraintdef(c.oid) ILIKE '%trigger_ide_scope%'
  LOOP
    EXECUTE format('ALTER TABLE public.agentic_workflows DROP CONSTRAINT IF EXISTS %I;', con.conname);
  END LOOP;
END;
$$;

ALTER TABLE public.agentic_workflows
  ADD CONSTRAINT chk_agentic_workflows_trigger_ide_scope
  CHECK (
    trigger_ide_scope IN ('antigravity', 'claude_code', 'claude_desktop', 'chatgpt_desktop', 'any_supported')
  );

-- 3. Align ide_integration_preferences.ide_key CHECK constraint
DO $$
DECLARE
  con RECORD;
BEGIN
  FOR con IN
    SELECT c.conname
    FROM pg_constraint c
    WHERE c.conrelid = 'public.ide_integration_preferences'::regclass
      AND c.contype = 'c'
      AND pg_get_constraintdef(c.oid) ILIKE '%ide_key%'
  LOOP
    EXECUTE format('ALTER TABLE public.ide_integration_preferences DROP CONSTRAINT IF EXISTS %I;', con.conname);
  END LOOP;
END;
$$;

ALTER TABLE public.ide_integration_preferences
  ADD CONSTRAINT chk_ide_integration_prefs_ide_key
  CHECK (
    ide_key IN ('antigravity', 'claude_code', 'claude_desktop', 'chatgpt_desktop', 'other')
  );

-- 4. Missing lookup & foreign-key indexes
CREATE INDEX IF NOT EXISTS idx_habit_entries_user_habit
  ON public.habit_entries (user_id, habit_id);

CREATE INDEX IF NOT EXISTS idx_wallpapers_fallback_wallpaper_id
  ON public.wallpapers (fallback_wallpaper_id)
  WHERE fallback_wallpaper_id IS NOT NULL;

-- 5. Partial unique indexes for default layout (per mode) and active hotkey profile
-- Deduplicate defensively before creating unique indexes is intentionally left to operators;
-- in clean or app-managed DBs at most one active/default row exists per scope.
CREATE UNIQUE INDEX IF NOT EXISTS uq_dashboard_layouts_user_mode_default
  ON public.dashboard_layouts (user_id, mode)
  WHERE is_default = true AND deleted_at IS NULL;

CREATE UNIQUE INDEX IF NOT EXISTS uq_hotkey_profiles_user_active
  ON public.hotkey_profiles (user_id)
  WHERE is_active = true AND deleted_at IS NULL;

-- =============================================================================
-- ROLLBACK PLAN (manual execution only; verify existing rows match prior enums)
-- =============================================================================
-- DROP INDEX IF EXISTS public.uq_hotkey_profiles_user_active;
-- DROP INDEX IF EXISTS public.uq_dashboard_layouts_user_mode_default;
-- DROP INDEX IF EXISTS public.idx_wallpapers_fallback_wallpaper_id;
-- DROP INDEX IF EXISTS public.idx_habit_entries_user_habit;
-- ALTER TABLE public.ide_integration_preferences DROP CONSTRAINT IF EXISTS chk_ide_integration_prefs_ide_key;
-- ALTER TABLE public.ide_integration_preferences ADD CONSTRAINT chk_ide_integration_prefs_ide_key
--   CHECK (ide_key IN ('antigravity', 'claude_code', 'other'));
-- ALTER TABLE public.agentic_workflows DROP CONSTRAINT IF EXISTS chk_agentic_workflows_trigger_ide_scope;
-- ALTER TABLE public.agentic_workflows ADD CONSTRAINT chk_agentic_workflows_trigger_ide_scope
--   CHECK (trigger_ide_scope IN ('antigravity', 'claude_code', 'any_supported'));
-- ALTER TABLE public.voice_macros DROP CONSTRAINT IF EXISTS chk_voice_macros_target_ide;
-- ALTER TABLE public.voice_macros ADD CONSTRAINT chk_voice_macros_target_ide
--   CHECK (target_ide IS NULL OR target_ide IN ('antigravity', 'claude_code', 'other'));
