# Orbit Backend API

Node.js + TypeScript + Fastify modular monolith backed by Supabase (PostgreSQL, Auth, Storage) and deployed on Render.

## Local Setup

1. Copy `.env.example` to `.env` and fill in your Supabase credentials:
   - `SUPABASE_URL`
   - `SUPABASE_ANON_KEY`
   - `SUPABASE_STORAGE_BUCKET=user-files`
   - Optional: `SEARCH_PROVIDER` (`brave` | `tavily` | `serper` | `disabled`) and `SEARCH_API_KEY`
2. Install dependencies:
   ```powershell
   npm install
   ```
3. Run typecheck, tests, and build:
   ```powershell
   npm run typecheck
   npm test
   npm run build
   ```
4. Start the development server:
   ```powershell
   npm run dev
   ```
   OpenAPI docs are available at `http://localhost:3000/documentation` (JSON at `/documentation/json`).

## Database Migrations & RLS

SQL migrations live in `../../supabase/migrations/`:
- `0001_initial_schema.sql`: Tables, constraints, and indexes.
- `0002_rls_and_triggers.sql`: `updated_at` triggers, `auth.users` onboarding trigger, Row Level Security policies on all tables, and private `user-files` Storage bucket policies.

Apply these migrations to your Supabase PostgreSQL project via the Supabase CLI (`supabase db push`) or Supabase SQL Editor before starting the API against live Supabase.

## API Testing Collection

See [orbit-api.http](file:///c:/Users/manthan/Desktop/dev%20projects/Orbit/apps/backend/docs/orbit-api.http) for a ready-to-run REST Client collection covering `/health`, `/v1/me`, `/v1/settings`, `/v1/tasks`, `/v1/notes`, `/v1/sync/push`, `/v1/sync/pull`, and `/v1/research/search`.

## Render Deployment

The repository includes [render.yaml](file:///c:/Users/manthan/Desktop/dev%20projects/Orbit/render.yaml) configured with:
- `rootDir: apps/backend`
- `buildCommand: npm ci && npm run build`
- `startCommand: npm start`
- `healthCheckPath: /health`

Configure `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`, and `SEARCH_API_KEY` in Render's environment secret manager (never commit secrets to Git).
