# Orbit — Windows Desktop Companion

Flutter + Dart + Riverpod Windows desktop application with a top-edge hover indicator, fullscreen suppression, draggable/resizable widget dashboard, SQLite offline cache + outbox sync, and Gemini AI with explicit user approval for allowlisted desktop actions.

## Build & Run

1. Enable Windows Developer Mode (`start ms-settings:developers`, required for Flutter plugin symlinks).
2. Install dependencies and run tests:
   ```powershell
   flutter pub get
   flutter analyze --no-fatal-infos
   flutter test
   ```
3. Run in debug mode (pointing to the live Render backend and Supabase project):
   ```powershell
   flutter run -d windows `
     --dart-define=ORBIT_BACKEND_URL=https://orbit-wmr1.onrender.com `
     --dart-define=ORBIT_SUPABASE_URL=https://tnsxbvvaqrtilwfocevu.supabase.co `
     --dart-define=ORBIT_SUPABASE_ANON_KEY=<your-supabase-anon-key>
   ```
4. Build Windows release binary:
   ```powershell
   flutter build windows --release
   ```
   Output is generated in `build/windows/x64/runner/Release/`.

## Installer

An Inno Setup script is provided at `../../installer/orbit.iss` to package `build/windows/x64/runner/Release/` into a Windows installer (`OrbitSetup-0.1.0.exe`) that preserves user data on uninstall.
