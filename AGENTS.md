<!-- BEGIN:nextjs-agent-rules -->

# This is NOT the Next.js you know

This version has breaking changes — APIs, conventions, and file structure may all differ from your training data. Read the relevant guide in `node_modules/next/dist/docs/` before writing any code. Heed deprecation notices.

<!-- END:nextjs-agent-rules -->

## Commands

- `npm run dev` — dev server at http://localhost:3000
- `npm run lint` — runs `eslint` (flat config, ESLint 9). This is **not** `next lint`; don't run `next lint`.
- Typecheck: `npx tsc --noEmit` (there is no `typecheck` script).
- No test framework is configured — don't invent test commands.

## Stack notes

- Next.js 16.2.10 (App Router) + React 19.2.4. TypeScript strict, `noEmit`, `moduleResolution: bundler`.
- Path alias `@/*` maps to the repo root (`./*`), not `src/`.
- Tailwind CSS v4: configured inline via `@import "tailwindcss"` + `@theme` in `app/globals.css` and the `@tailwindcss/postcss` plugin. There is **no** `tailwind.config.ts`; do not create one.
- Data layer: official Supabase packages for Next.js — `@supabase/ssr` (cookie-based auth + server/client helpers) and `@supabase/supabase-js` (types + admin client). See `package.json` and the Supabase section below.

## Project context

- `open-daycare`: a Spanish-language daycare management app (staff + family/parent flows). UI copy is in Spanish.
- App Router pages live under `app/staff/*` and `app/family/*` (mock-driven), auth pages under `app/(auth)/login` and `app/(auth)/activate`. Route protection lives in `proxy.ts` (Next.js 16 `proxy`, not `middleware`).
- `references/pantallas/*.dc.html` are the design source of truth for each screen; open `references/pantallas/index.dc.html` for the catalog of 15 screens. `references/screenshots/*.png` are rendered previews. Implement against these: fonts are Fredoka (headings) + Nunito (body) on a warm palette (background `#f6ecdf`, accent `#d9583c`/`#f2937a`, staff blue `#2e89a6`, family purple `#7b5fc0`).

## MCPs

- Playwright: screenshots and any Playwright output go in `.playwright-mcp/` (gitignored).
- Context7: use it to fetch current framework docs instead of relying on training data.
- Supabase: database, auth, edge functions, storage, and more. Use MCP tools for SQL execution, migrations, advisors, and logs.

## Supabase

- Project uses Supabase for database, authentication, and backend services.
- **Official Supabase packages only**: ALL database and auth access from the Next.js app MUST go through `@supabase/ssr` + `@supabase/supabase-js` via the helpers in `utils/supabase/*`. Do NOT add or use another client/ORM/driver (Prisma, Drizzle, Kysely, raw `pg`, direct REST/`fetch` to PostgREST) and do NOT hardcode `createClient` calls inside components — always import the shared helpers.
- **Client helpers** (`@/utils/supabase/*`):
  - Server components / Server Actions / Route Handlers: `createClient` from `@/utils/supabase/server` (`createServerClient`, cookie-based session).
  - Client components: `createClient` from `@/utils/supabase/client` (`createBrowserClient`).
  - Proxy/middleware: `createClient` from `@/utils/supabase/middleware` (`createServerClient`, refreshes session on each request and returns `{ supabase, response }`).
  - Admin/service-role (server-only: migrations scripts, privileged backend ops): `createAdminClient` from `@/utils/supabase/admin` (`createClient` from `@supabase/supabase-js` with `SUPABASE_SERVICE_ROLE_KEY`). Never import it in client components and never expose the service role key.
- **Env vars**: `NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY` (client-side), `SUPABASE_SERVICE_ROLE_KEY` (server-only).
- **Migrations are mandatory**: Every database manipulation (DDL or DML) MUST be applied via `apply_migration`. Never use `execute_sql` for permanent changes — only for temporary queries or debugging.
- **Schema changes**: iterate with `execute_sql` if needed, then commit via `apply_migration` with a clean migration file.
- **Migration file naming**: files in `supabase/migrations/` follow `YYYYMMDDHHMMSS_NN_description.sql`. The timestamp prefix MUST equal the `version` recorded in `supabase_migrations.schema_migrations` for the applied migration (`apply_migration` stamps the current UTC timestamp). After applying via MCP, rename/create the local file with that same prefix so local and remote stay in sync. Never leave duplicate or stale migration files in the repo.
- **Current schema**: only `daycares` (SPEC 07) and `users` (SPEC 08) with enums `user_role` (`staff`, `parent`, `admin`) and `user_status` (`pending`, `active`) are applied remotely; 4 daycares seeded. Local migrations for SPEC 11 (`invitations`, `parent_children`) and SPEC 12 (`posts`, `post_images`) are NOT applied yet and their versions predate the applied ones — reconcile versions before any `supabase db push`.
- **Seed data**: insert via migration, not raw SQL. Use `ON CONFLICT DO NOTHING` for idempotency.
- **`updated_at`**: tables with `updated_at` use the `BEFORE UPDATE` trigger `users_set_updated_at` calling `private.set_updated_at()`. `EXECUTE` is granted to `authenticated` because triggers run with the invoking role's privileges (`authenticated` already has `USAGE` on `private`).
- **RLS testing**: `execute_sql` runs as the database owner and bypasses RLS. Verify policies from the app with a real session, or inspect `pg_policies` / `pg_proc` metadata.
- **RLS**: enable Row Level Security on every table in exposed schemas. Never use `user_metadata` for authorization — use `raw_app_meta_data` / `app_metadata` instead.
- **RLS policies and helpers**:
  - Never query `public.users` directly inside a policy on `public.users` — it causes infinite recursion. Use the existing `SECURITY DEFINER` helpers in the `private` schema: `private.current_user_daycare_id()` and `private.has_role(user_role[])`.
  - Write policies with explicit `TO authenticated`, and both `USING` and `WITH CHECK` on `UPDATE`.
  - Keep `SECURITY DEFINER` functions out of `public`: put them in `private`, set `search_path`, `REVOKE ALL ... FROM PUBLIC, anon, authenticated`, and grant `EXECUTE` only to `authenticated` when needed by a policy.
- **Auth users seeding**: GoTrue signup rejects `@google.com` with `email_address_invalid`, so seed staff users via a migration inserting into `auth.users` (bcrypt with `extensions.crypt` / `extensions.gen_salt('bf')`) and `auth.identities` (idempotent guard: `IF EXISTS ... THEN RETURN`). The `on_auth_user_created` trigger (`public.handle_new_user()`) creates the matching `public.users` row from `raw_user_meta_data`: `daycare_id`, `role` (defaults to `parent`), `full_name` (defaults to email local-part), `status` (defaults to `active`). Dev staff user: `fernando@google.com` / `Abc123456@` (staff, "Guardería Sala Soles", id `c9871f46-5177-41ba-84ef-b506c15214c4` for the daycare).
- **Security**: never expose `service_role` key in client code. Use publishable keys for frontend. Views bypass RLS by default — use `security_invoker = true`.
- **CLI**: use `supabase migration new <name>` to create migration files. Check CLI version with `supabase --version`.

## Agents

- `spec-verifier`: Verifies acceptance criteria of a spec file. Reviews implementation against each criterion, fixes code/spec issues found, and marks checkboxes. Uses Playwright MCP with vision to compare screenshots against references, and Context7 MCP to validate Next.js best practices.
- `db-migrator`: Detects, creates, and applies Supabase database migrations from specs. Scans `specs/database/` and all specs for DB changes, compares against existing migrations, generates missing migration files, applies them via MCP, and validates the result. Trigger with `/db-migrate`.
- `accessibility-checker`: Audita accesibilidad WCAG 2.2 AA de componentes TSX/HTML/CSS y aplica fixes automáticamente. Incluye verificación de contraste del design system. Trigger with `/a11y`.

## Spec Driven Development - Skills

- /spec Usaremos esta habilidad para crear las especificaciones.
- /spec-impl Usaremos esta skill para hacer las implementaciones.
- /verify-spec Usaremos este comando para verificar los criterios de aceptación de una spec.
- **Database specs**: Cualquier archivo de especificación relacionado con la base de datos debe guardarse en la carpeta `specs/database/`.

## Installed Skills

- **supabase**: Use for any Supabase-related task (database, auth, edge functions, realtime, storage, RLS, migrations, security audits). Loads comprehensive security guidelines, CLI/MCP usage, and best practices.
- **supabase-postgres-best-practices**: Use when writing, reviewing, or optimizing Postgres queries, schema designs, or database configurations. Covers query performance, connection management, security & RLS, schema design, concurrency, and advanced features.

## Reglas de código

- Usar código limpio, nombres, funciones, variables, etc. en inglés.
- **React DOM attributes use camelCase**: Always use React's camelCase versions of HTML attributes (e.g., `autoComplete`, `tabIndex`, `htmlFor`, `className`, `strokeWidth`, `aria-*` stays as-is). Never use lowercase HTML attribute names like `autocomplete`, `tabindex`, `for`, `class`, `strokewidth`.
