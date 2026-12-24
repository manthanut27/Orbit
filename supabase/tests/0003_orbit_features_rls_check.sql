-- 0003_orbit_features_rls_check.sql
-- Non-destructive verification script for Phase 1 migration 0003_orbit_features.sql.
-- Run against a local/staging Supabase PostgreSQL database inside a rolled-back
-- transaction so no fixture data persists.

BEGIN;

-- 1. Verify all 9 new tables exist and have RLS enabled
DO $$
DECLARE
  expected_tables TEXT[] := ARRAY[
    'widget_catalog',
    'voice_macros',
    'wallpapers',
    'agentic_workflows',
    'ide_integration_preferences',
    'window_snap_presets',
    'quick_launch_profiles',
    'hotkey_profiles',
    'ambient_audio_presets'
  ];
  tbl TEXT;
  rls_enabled BOOLEAN;
BEGIN
  FOREACH tbl IN ARRAY expected_tables LOOP
    SELECT c.relrowsecurity
      INTO rls_enabled
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public' AND c.relname = tbl;

    IF rls_enabled IS NULL THEN
      RAISE EXCEPTION 'Missing expected table public.%', tbl;
    END IF;
    IF NOT rls_enabled THEN
      RAISE EXCEPTION 'RLS is NOT enabled on public.%', tbl;
    END IF;
  END LOOP;
END;
$$;

-- 2. Verify dashboard_layouts.mode exists and enforces ('overlay', 'fullscreen')
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'dashboard_layouts'
      AND column_name = 'mode'
  ) THEN
    RAISE EXCEPTION 'Missing dashboard_layouts.mode column';
  END IF;
END;
$$;

-- 3. Verify NO forbidden transient/local-only tables exist in public schema
DO $$
DECLARE
  forbidden_tables TEXT[] := ARRAY[
    'voice_audio',
    'voice_transcripts',
    'live_ide_status',
    'swarm_status',
    'battery_telemetry',
    'git_status',
    'localhost_ports',
    'network_telemetry',
    'clipboard_transforms',
    'ambient_audio_streams',
    'focus_assist_state',
    'display_brightness_state',
    'idle_timers'
  ];
  tbl TEXT;
BEGIN
  FOREACH tbl IN ARRAY forbidden_tables LOOP
    IF EXISTS (
      SELECT 1
      FROM information_schema.tables
      WHERE table_schema = 'public' AND table_name = tbl
    ) THEN
      RAISE EXCEPTION 'Forbidden local-only/transient table exists in public schema: %', tbl;
    END IF;
  END LOOP;
END;
$$;

-- 4. Verify orbit-wallpapers bucket is private with restricted MIME types and size limit
DO $$
DECLARE
  is_public BOOLEAN;
  max_bytes BIGINT;
  mimes TEXT[];
BEGIN
  SELECT public, file_size_limit, allowed_mime_types
    INTO is_public, max_bytes, mimes
  FROM storage.buckets
  WHERE id = 'orbit-wallpapers';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Missing storage bucket orbit-wallpapers';
  END IF;
  IF is_public THEN
    RAISE EXCEPTION 'Bucket orbit-wallpapers must be private (public = false)';
  END IF;
  IF max_bytes IS NULL OR max_bytes > 52428800 THEN
    RAISE EXCEPTION 'Bucket orbit-wallpapers file_size_limit unexpected: %', max_bytes;
  END IF;
  IF mimes IS NULL OR array_length(mimes, 1) = 0 THEN
    RAISE EXCEPTION 'Bucket orbit-wallpapers must restrict allowed_mime_types';
  END IF;
END;
$$;

-- 5. Verify widget_catalog has NO client write policies (read-only for authenticated)
DO $$
BEGIN
  IF EXISTS (
    SELECT 1
    FROM pg_policies
    WHERE schemaname = 'public'
      AND tablename = 'widget_catalog'
      AND cmd IN ('INSERT', 'UPDATE', 'DELETE', 'ALL')
  ) THEN
    RAISE EXCEPTION 'widget_catalog must not expose client write RLS policies';
  END IF;
END;
$$;

-- 6. Cross-user RLS isolation test using two synthetic auth users
INSERT INTO auth.users (id, email)
VALUES
  ('00000000-0000-0000-0000-0000000000a1', 'rls-user-a@example.invalid'),
  ('00000000-0000-0000-0000-0000000000b2', 'rls-user-b@example.invalid')
ON CONFLICT (id) DO NOTHING;

-- Switch to authenticated role as User A
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', true);
SELECT set_config('request.jwt.claim.role', 'authenticated', true);

-- User A can read widget_catalog
DO $$
DECLARE
  catalog_count INT;
BEGIN
  SELECT count(*) INTO catalog_count FROM public.widget_catalog;
  IF catalog_count < 1 THEN
    RAISE EXCEPTION 'Authenticated user cannot read widget_catalog';
  END IF;
END;
$$;

-- User A cannot write to widget_catalog
DO $$
BEGIN
  INSERT INTO public.widget_catalog (key, display_name, category)
  VALUES ('unauthorized_widget', 'Unauthorized', 'ai');
  RAISE EXCEPTION 'Expected RLS rejection on widget_catalog INSERT';
EXCEPTION
  WHEN insufficient_privilege THEN
    NULL; -- expected
END;
$$;

-- User A inserts one row into each new user-owned table + fullscreen layout
INSERT INTO public.dashboard_layouts (user_id, name, mode)
VALUES ('00000000-0000-0000-0000-0000000000a1', 'Focus WS', 'fullscreen');

INSERT INTO public.voice_macros (user_id, name, trigger_phrase, action_category)
VALUES ('00000000-0000-0000-0000-0000000000a1', 'Start Focus', 'start focus', 'allowlisted_tool');

INSERT INTO public.wallpapers (user_id, name, media_type, source_kind)
VALUES ('00000000-0000-0000-0000-0000000000a1', 'Local Loop', 'video_loop', 'local_only');

INSERT INTO public.agentic_workflows (user_id, name, trigger_ide_scope)
VALUES ('00000000-0000-0000-0000-0000000000a1', 'PR Review', 'antigravity');

INSERT INTO public.ide_integration_preferences (user_id, ide_key)
VALUES ('00000000-0000-0000-0000-0000000000a1', 'antigravity');

INSERT INTO public.window_snap_presets (user_id, name, zones)
VALUES ('00000000-0000-0000-0000-0000000000a1', 'Coding Split', '[]'::jsonb);

INSERT INTO public.quick_launch_profiles (user_id, name, items)
VALUES ('00000000-0000-0000-0000-0000000000a1', 'Dev Stack', '[]'::jsonb);

INSERT INTO public.hotkey_profiles (user_id, name, bindings)
VALUES ('00000000-0000-0000-0000-0000000000a1', 'Default Keys', '{}'::jsonb);

INSERT INTO public.ambient_audio_presets (user_id, name, mix)
VALUES ('00000000-0000-0000-0000-0000000000a1', 'Rain Focus', '[]'::jsonb);

-- Invalid dashboard_layouts.mode is rejected by CHECK constraint
DO $$
BEGIN
  INSERT INTO public.dashboard_layouts (user_id, name, mode)
  VALUES ('00000000-0000-0000-0000-0000000000a1', 'Bad Mode', 'invalid_mode');
  RAISE EXCEPTION 'Expected CHECK constraint failure for invalid dashboard_layouts.mode';
EXCEPTION
  WHEN check_violation THEN
    NULL; -- expected
END;
$$;

-- Cloud wallpaper with storage_path but without storage_consent_at is rejected
DO $$
BEGIN
  INSERT INTO public.wallpapers (user_id, name, media_type, source_kind, storage_path)
  VALUES ('00000000-0000-0000-0000-0000000000a1', 'No Consent', 'video_loop', 'cloud_synced', '00000000-0000-0000-0000-0000000000a1/clip.mp4');
  RAISE EXCEPTION 'Expected CHECK constraint failure for unconsented wallpaper upload';
EXCEPTION
  WHEN check_violation THEN
    NULL; -- expected
END;
$$;

-- Switch to User B: must see 0 rows of User A across all user-owned tables
SELECT set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000b2', true);

DO $$
DECLARE
  tbl TEXT;
  row_count INT;
  user_tables TEXT[] := ARRAY[
    'dashboard_layouts',
    'voice_macros',
    'wallpapers',
    'agentic_workflows',
    'ide_integration_preferences',
    'window_snap_presets',
    'quick_launch_profiles',
    'hotkey_profiles',
    'ambient_audio_presets'
  ];
BEGIN
  FOREACH tbl IN ARRAY user_tables LOOP
    EXECUTE format('SELECT count(*) FROM public.%I WHERE user_id = %L;', tbl, '00000000-0000-0000-0000-0000000000a1')
      INTO row_count;
    IF row_count <> 0 THEN
      RAISE EXCEPTION 'RLS leak on public.%: User B saw % rows owned by User A', tbl, row_count;
    END IF;
  END LOOP;
END;
$$;

-- User B cannot insert a row spoofing User A's user_id
DO $$
BEGIN
  INSERT INTO public.voice_macros (user_id, name, trigger_phrase, action_category)
  VALUES ('00000000-0000-0000-0000-0000000000a1', 'Spoof', 'spoof', 'allowlisted_tool');
  RAISE EXCEPTION 'Expected RLS rejection on spoofed user_id INSERT';
EXCEPTION
  WHEN insufficient_privilege THEN
    NULL; -- expected
END;
$$;

-- Reset role and rollback all synthetic test data
RESET ROLE;
ROLLBACK;
