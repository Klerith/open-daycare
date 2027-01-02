# SPEC 15 — Invitación de padres por correo con Resend y activación de cuenta

> **Estado:** Aprobado
> **Depende de:** SPEC 05 (modal vincular padre), SPEC 08 (users + helpers RLS), SPEC 10/14 (rooms y children), SPEC 13 (login y rutas), SPEC 11 (implementación previa que esta spec corrige y completa)
> **Fecha:** 2027-01-02
> **Objetivo:** Dejar operativo el flujo real de vincular un padre a un niño: generar una invitación, enviar el correo con Resend y permitir que el padre cree su cuenta con el código y la invitación.

## Scope

**In:**

- Aplicar en Supabase las tablas `invitations` y `parent_children` (no existen en remoto) con enum `invitation_status`, FKs, índices y RLS segura.
- Reconciliar migraciones locales: eliminar los dos archivos obsoletos de SPEC 11 (`20260709000000_11_create_invitations_and_parent_children.sql` y `20260709000001_11_fix_invitations_anonymous_read.sql`) y dejar un único archivo con el timestamp real de `apply_migration`.
- RLS sin lecturas anónimas: eliminar la necesidad de la policy `invitations_anonymous_read USING (true)`.
- Variables de entorno: añadir `RESEND_FROM_EMAIL` a `.env.template`; documentar `RESEND_API_KEY`, `RESEND_FROM_EMAIL` y `NEXT_PUBLIC_APP_URL`.
- Rehacer `app/_lib/email.ts` con el paquete `resend`: remitente desde `RESEND_FROM_EMAIL`, validación de `RESEND_API_KEY`, escapado de HTML y plantilla en español acorde al diseño de la app.
- Ajustar `app/_actions/invitations.ts`:
  - `createInvitation` devuelve `emailError` separado del código para no perder la invitación si falla el correo.
  - `validateInvitationCode` y `activateInvitation` leen las invitaciones con `createAdminClient()` (server-only).
  - `activateInvitation` valida código `pending` y vigente, comprueba que el email coincide con la invitación y crea el usuario con `role: 'parent'`, `full_name` y `daycare_id` derivado del niño.
  - Vincula en `parent_children`, marca la invitación como `accepted` con `accepted_at` e inicia sesión.
  - Limpia el usuario de Auth recién creado si falla la vinculación o la actualización de la invitación.
- Ajustar `components/kids/LinkParentModal.tsx` para mostrar éxito con el código y aviso si el correo no se pudo enviar.
- Mantener `/activate` (diseño de `referencias/pantallas/activar-cuenta.dc.html`) funcionando con el flujo de registro por código.

**Out of scope (para futuras specs):**

- Reenvío de invitaciones expiradas o UI para gestionar/revocar invitaciones.
- Prevención de invitaciones duplicadas para el mismo email y niño.
- Configuración de dominio verificado en Resend (se hace en su dashboard, fuera de código).
- Persistencia del checkbox de autorización de fotos (`photoConsent`).
- Flujo de "olvidé mi contraseña" para padres ya activados.
- Notificaciones push o SMS.
- Tests automatizados (el proyecto no tiene framework configurado).

## Data model

### Migración nueva (version real de `apply_migration`)

`relationship_type` ya existe desde SPEC 14; no se recrea.

```sql
CREATE TYPE invitation_status AS ENUM ('pending', 'accepted', 'expired', 'cancelled');

CREATE TABLE invitations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  child_id uuid NOT NULL REFERENCES children(id) ON DELETE CASCADE,
  invited_by uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  full_name text NOT NULL,
  email text NOT NULL,
  relationship relationship_type NOT NULL,
  code text UNIQUE NOT NULL,
  status invitation_status NOT NULL DEFAULT 'pending',
  expires_at timestamptz NOT NULL,
  accepted_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE invitations ENABLE ROW LEVEL SECURITY;
CREATE INDEX invitations_child_status_idx ON invitations (child_id, status);

CREATE TABLE parent_children (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  parent_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  child_id uuid NOT NULL REFERENCES children(id) ON DELETE CASCADE,
  relationship relationship_type NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (parent_id, child_id)
);

ALTER TABLE parent_children ENABLE ROW LEVEL SECURITY;
CREATE INDEX parent_children_child_id_idx ON parent_children (child_id);
```

### RLS

- `invitations`:
  - SELECT (`authenticated`): `private.has_role(ARRAY['staff','admin']::user_role[])` y el niño pertenece a la guardería del usuario (`EXISTS` sobre `children` + `private.room_in_current_daycare(room_id)`).
  - INSERT (`authenticated`): staff/admin, misma guardería y `invited_by = (SELECT auth.uid())`.
  - UPDATE (`authenticated`): staff/admin y misma guardería, con `USING` y `WITH CHECK`.
  - DELETE (`authenticated`): staff/admin y misma guardería.
  - Sin policies para `anon`.
- `parent_children`:
  - SELECT (`authenticated`): `parent_id = (SELECT auth.uid())` o staff/admin de la guardería del niño.
  - INSERT/UPDATE/DELETE (`authenticated`): staff/admin de la guardería del niño (UPDATE con `USING` y `WITH CHECK`).
  - Sin policies para `anon`.
- La activación (usuario aún sin sesión) no usa RLS: lee y escribe con `createAdminClient()` desde server actions.

### Tipos TypeScript (existentes en `app/_actions/invitations.ts`)

```ts
interface Invitation {
  id: string;
  child_id: string;
  invited_by: string;
  full_name: string;
  email: string;
  relationship: 'father' | 'mother' | 'guardian';
  code: string;
  status: 'pending' | 'accepted' | 'expired' | 'cancelled';
  expires_at: string;
  accepted_at: string | null;
  created_at: string;
}

interface ParentChild {
  id: string;
  parent_id: string;
  child_id: string;
  relationship: 'father' | 'mother' | 'guardian';
  created_at: string;
}
```

### Variables de entorno

| Variable              | Obligatoria | Descripción                                              | Ejemplo                                  |
| --------------------- | ----------- | -------------------------------------------------------- | ---------------------------------------- |
| `RESEND_API_KEY`      | Sí          | API key de Resend                                        | `re_xxx`                                 |
| `RESEND_FROM_EMAIL`   | Sí          | Remitente verificado; fallback `onboarding@resend.dev`   | `OpenDayCare <invitaciones@miapp.com>`   |
| `NEXT_PUBLIC_APP_URL` | Sí          | URL base para construir `/activate?code=...`             | `http://localhost:3000`                  |

### Contrato del correo (`sendInvitationEmail`)

- From: `process.env.RESEND_FROM_EMAIL ?? 'OpenDayCare <onboarding@resend.dev>'`.
- To: email de la invitación.
- Subject: `Te invitaron a seguir a {childName} en OpenDayCare`.
- HTML escapado para `childName`, `staffName` y `code`.
- Incluye: nombre del niño, nombre del staff, código de invitación destacado y botón/enlace `${NEXT_PUBLIC_APP_URL}/activate?code=${code}`.
- Paleta: fondo `#F6ECDF`, tarjeta `#FBF4EC`, tarjeta de código `#FBF1D6` con borde discontinuo `#E6D08A` y código `#8A7234`, botón `#EE8164`.
- Devuelve `{ error: string | null }`; si falta `RESEND_API_KEY`, devuelve error claro sin lanzar excepción.

### Contrato de server actions

- `createInvitation(...)` → `{ code, expiresAt, error, emailError }`. `error` solo para fallos de validación/BD; `emailError` para fallos de Resend.
- `validateInvitationCode(code)` → valida con admin client; devuelve `valid`, `invitation`, `childName`, `roomName`, `error`.
- `activateInvitation({ code, email, password, fullName })` → `{ error: string | null }`. Rechaza email distinto al de la invitación, código usado/expirado o email ya registrado en Auth.

## Implementation plan

1. Crear la migración nueva con `apply_migration` (enum, tablas, índices, RLS) y guardar el archivo local en `supabase/migrations/` con el `version` exacto devuelto; eliminar los dos archivos obsoletos de SPEC 11. Verificar con `list_tables` y `list_migrations` que las tablas y la versión coinciden.
2. Añadir `RESEND_FROM_EMAIL` a `.env.template`. Documentar las tres variables en el README. Manual: copiar `.env.template` a `.env.local` y rellenar valores reales.
3. Reescribir `app/_lib/email.ts` con `Resend` instanciado dentro de la función, remitente por env, escapado HTML y plantilla con la paleta de la app. Manual: invocar con datos de prueba y revisar el HTML generado.
4. Refactorizar `validateInvitationCode` y `activateInvitation` en `app/_actions/invitations.ts` para usar `createAdminClient()`, derivar `daycare_id` desde `children → rooms → daycares` y limpiar el usuario de Auth si falla un paso posterior.
5. Actualizar `createInvitation` para devolver `emailError` separado de `error` sin perder el código generado.
6. Ajustar `components/kids/LinkParentModal.tsx` para mostrar la pantalla de éxito con el código y, si `emailError` existe, un aviso de que el correo no se pudo enviar y que comparta el código manualmente.
7. Ajustar `app/(auth)/activate/page.tsx` solo si es necesario para reflejar los nuevos errores de `activateInvitation` (email no coincide, cuenta ya existente) manteniendo el diseño de `activar-cuenta.dc.html`.

## Acceptance criteria

- [x] El enum `invitation_status` existe en Supabase con valores `pending`, `accepted`, `expired`, `cancelled`.
- [x] Las tablas `invitations` y `parent_children` existen en Supabase con RLS habilitada y `UNIQUE (parent_id, child_id)`.
- [x] Existen los índices `invitations_child_status_idx` y `parent_children_child_id_idx`.
- [x] `pg_policies` no contiene ninguna policy de `invitations` o `parent_children` para `anon`.
- [x] Las policies de escritura de `invitations` y `parent_children` permiten solo `staff`/`admin` de la guardería del niño y usan `USING` + `WITH CHECK` en `UPDATE`.
- [x] Los archivos obsoletos `20260709000000_11_create_invitations_and_parent_children.sql` y `20260709000001_11_fix_invitations_anonymous_read.sql` ya no existen en `supabase/migrations/`.
- [x] La versión del archivo local de la migración nueva coincide con la registrada en `supabase_migrations.schema_migrations`.
- [x] `.env.template` incluye `RESEND_API_KEY`, `RESEND_FROM_EMAIL` y `NEXT_PUBLIC_APP_URL`.
- [x] `sendInvitationEmail` usa `RESEND_FROM_EMAIL` como remitente y devuelve error claro si falta `RESEND_API_KEY`.
- [x] El HTML del correo escapa `childName`, `staffName` y `code`, incluye el código, el nombre del niño, el nombre del staff y el enlace `${NEXT_PUBLIC_APP_URL}/activate?code=...`.
- [x] El correo usa la paleta de la app (`#F6ECDF`, `#FBF4EC`, `#FBF1D6`, `#EE8164`).
- [x] `createInvitation` inserta la invitación con `expires_at` a 7 días y devuelve `code` incluso si Resend falla, con `emailError` informado.
- [x] El modal muestra el código tras crear la invitación y muestra aviso de fallo de correo si `emailError` no es nulo.
- [x] `validateInvitationCode` funciona sin sesión y sin policies anónimas, rechazando códigos inexistentes, usados o expirados.
- [x] `activateInvitation` rechaza un email distinto al de la invitación.
- [x] `activateInvitation` crea el usuario en Auth con `role: 'parent'`, `full_name` y `daycare_id` igual al de la guardería del niño.
- [x] `activateInvitation` inserta una fila en `parent_children` y marca la invitación como `accepted` con `accepted_at`.
- [x] Si falla la vinculación o la actualización de la invitación, el usuario de Auth recién creado no queda huérfano.
- [ ] Tras activar, el padre queda con sesión activa y al entrar en `/` es redirigido a `/family` y ve el feed de su hijo.
  - ⚠️ No verificable en ejecución: no existe `.env.local` con las claves de Supabase/Resend y la BD no tiene niños para probar el flujo E2E.
- [ ] `ParentsSection` muestra al padre con su nombre real (`full_name`) tras la activación.
  - ⚠️ Revisión estática correcta (join a `users` y `daycare_id` del padre), pero falta prueba E2E con `.env.local` y un niño real.
- [x] `npm run lint` pasa sin errores.
- [x] `npx tsc --noEmit` pasa sin errores.
- [ ] No hay errores en la consola del navegador al completar el flujo.
  - ⚠️ No verificable en ejecución sin `.env.local` y datos de prueba.

## Decisions

- **Yes:** remitente configurable con `RESEND_FROM_EMAIL` y fallback a `onboarding@resend.dev`. Permite desarrollo y dominio propio en producción sin tocar código.
- **Yes:** reconciliar migraciones eliminando los archivos obsoletos de SPEC 11. El repositorio no debe tener versiones que no coinciden con `schema_migrations`.
- **Yes:** plantilla de correo con la paleta y estructura visual de la app. Coherencia de marca y mejor percepción del correo.
- **Yes:** lecturas de invitaciones en la activación con `createAdminClient()`. Evita exponer la tabla `invitations` a `anon`; el código de 5 caracteres sigue siendo el secreto.
- **Yes:** derivar `daycare_id` del niño al crear el usuario padre. Sin él, las RLS de `children`/`users` impiden ver el feed y rompen el listado de padres del staff.
- **Yes:** devolver `emailError` separado del código. La invitación ya existe en BD aunque falle Resend; el staff puede compartir el código manualmente.
- **Yes:** escapar HTML en la plantilla. Los nombres los introduce el staff y no deben interpretarse como HTML.
- **Yes:** limpiar el usuario de Auth si falla un paso posterior. Evita cuentas huérfanas que bloqueen un reintento con el mismo email.
- **No:** policy `invitations_anonymous_read USING (true)`. Filtra emails, nombres y códigos de todas las invitaciones.
- **No:** dominio verificado configurado desde código. Es configuración del dashboard de Resend.
- **No:** UI de reenvío/revocación de invitaciones. Va en spec futura.
- **No:** persistir `photoConsent`. No hay columna definida para ello y queda fuera de alcance.

## Risks

| Risk                                                                 | Mitigation                                                                                              |
| -------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------- |
| Resend en modo test solo entrega al email dueño de la cuenta         | Configurar dominio verificado en Resend y usar ese remitente en `RESEND_FROM_EMAIL`; documentarlo.      |
| Falta `RESEND_API_KEY` o `NEXT_PUBLIC_APP_URL` en local              | Validar en `sendInvitationEmail` y devolver error claro; el modal muestra el código como respaldo.      |
| Email ya registrado en Supabase Auth al activar                      | Detectar el error de `createUser` y devolver mensaje claro para que el padre inicie sesión.             |
| Fallo a mitad de la activación deja usuario creado                   | Borrar el usuario de Auth con `admin.deleteUser` si falla `parent_children` o la actualización.         |
| Dos invitaciones simultáneas con el mismo código                    | Constraint `UNIQUE` en `code`; `generateUniqueCode` reintenta antes de insertar.                        |
| Código de invitación puede ser enumerado                            | Código de 5 caracteres alfanuméricos sin caracteres confusos; validación server-side y expiración de 7 días. |

## What is **not** in this spec

- Reenvío de invitaciones expiradas o revocación desde la UI.
- Prevención de invitaciones duplicadas para el mismo email y niño.
- Configuración del dominio de Resend desde código.
- Persistencia del consentimiento de fotos.
- Flujo de "olvidé mi contraseña".
- Notificaciones push o SMS.
- Tests automatizados.

Cada uno de esos, si llega, va en su propia spec.
