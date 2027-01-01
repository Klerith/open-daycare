# SPEC 13 — Login real y protección de rutas

> **Estado:** Implementado
> **Depende de:** SPEC 03 (login visual), SPEC 08 (users table + enums), SPEC 09 (auth real, queda obsoleta con esta spec)
> **Fecha:** 2027-01-01
> **Objetivo:** Conectar el login de `app/(auth)/login/page.tsx` con Supabase Auth (email + contraseña), añadir logout y proteger todas las rutas con `proxy.ts` redirigiendo por rol tras iniciar sesión.

## Scope

**In:**

- Login funcional en `app/(auth)/login/page.tsx` (client component):
  - Inputs controlados de email y contraseña con `useState`.
  - Submit llama `supabase.auth.signInWithPassword({ email, password })` usando `createClient` de `@/utils/supabase/client`.
  - Estado de carga: botón deshabilitado con texto `Iniciando sesión...` mientras autentica.
  - Error visible inline (bajo el botón, con `role="alert"`) con el mensaje que devuelve Supabase.
  - Éxito: redirección a `/` con `window.location.href = '/'` para que `proxy.ts` resuelva el rol con la sesión fresca.
  - Sin cambios en el diseño visual de SPEC 03.
- Logout funcional en `components/shared/LogoutButton.tsx`: llama `supabase.auth.signOut()` y redirige a `/login`.
- Protección de rutas en `proxy.ts` (raíz del proyecto, convención de Next.js 16):
  - Reutiliza `createClient` de `utils/supabase/middleware.ts` (`@supabase/ssr`) para refrescar las cookies de sesión en cada request.
  - Comprueba la sesión con `supabase.auth.getUser()`.
  - Rutas públicas: `/login` y `/activate`. El resto son privadas por defecto.
  - Sin sesión en ruta privada → redirect a `/login`.
  - Con sesión en ruta pública → redirect a `/`.
  - Rol del usuario leído de `public.users` (`role`), con redirección por rol:
    - `/` → `/staff` si `staff` o `admin`; `/family` si `parent`.
    - `/staff/*` con rol `parent` → redirect a `/family`.
    - `/family/*` con rol `staff` o `admin` → redirect a `/staff`.
  - `matcher` excluye `api`, `_next/static`, `_next/image` y assets (`png`, `svg`, `ico`).
- Revisión con Context7 del patrón `@supabase/ssr` (login con password + cliente de middleware) y de la convención `proxy.ts` de Next.js 16, y corrección en la spec/código de cualquier desviación respecto a la documentación oficial.

**Out of scope (para futuras specs):**

- Flujo de "¿Olvidaste tu contraseña?" y ruta `/reset-password` (el enlace del login queda sin funcionalidad real).
- Activación real de cuenta en `/activate` (crear password y validar código de invitación).
- Registro público / signup.
- OAuth y login social.
- Botones `Personal` y `Familia` del login (siguen siendo decoración visual).
- Gestión de sesión avanzada (remember me, múltiples sesiones, expiración configurable).
- Tests automatizados (el proyecto no tiene framework de test).
- Cambios de esquema, RLS o tablas.

## Data model

Esta spec no introduce nuevas estructuras de datos. Reutiliza:

- `auth.users` de Supabase Auth: credenciales email + contraseña y sesión, gestionadas por Supabase.
- Tabla `public.users` (SPEC 08): columnas `id`, `daycare_id`, `role`, `status`. El `proxy.ts` solo lee `role`.
- Enum `user_role` (SPEC 08): `staff`, `parent`, `admin`. Determina el destino del redirect post-login y los guards por prefijo de ruta.
- Sesión en cookies HTTP gestionadas por `@supabase/ssr` a través de `utils/supabase/{client,middleware}.ts`.

Convención de rutas privadas por rol:

| Patrón de ruta | `staff` / `admin` | `parent`    |
| -------------- | ----------------- | ----------- |
| `/`            | `/staff`          | `/family`   |
| `/staff/*`     | permitido         | → `/family` |
| `/family/*`    | → `/staff`        | permitido   |

## Implementation plan

Requisito previo: `.env.local` con `NEXT_PUBLIC_SUPABASE_URL` y `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY`, y el usuario de desarrollo `fernando@google.com` / `Abc123456@` ya sembrado (SPEC 08).

1. **Validar el patrón con Context7.** Consultar la documentación oficial de `@supabase/ssr` para Next.js (login con `signInWithPassword` y refresco de sesión en proxy) y la de Next.js 16 para `proxy.ts`. Anotar desviaciones del código actual. No hay cambios de código en este paso.
2. **Login funcional en `app/(auth)/login/page.tsx`.** Añadir `'use client'` y estado `email`, `password`, `loading`, `error`. `onSubmit` llama `createClient()` de `@/utils/supabase/client` y `signInWithPassword`. Muestra `Iniciando sesión...` y deshabilita el botón mientras carga. Error inline bajo el botón con `role="alert"`. En éxito, `window.location.href = '/'`. Mantener el diseño de SPEC 03.
   _Prueba: `npm run dev`, entrar en `/login`, credenciales correctas → redirige a `/`; incorrectas → mensaje de error visible._
3. **Logout funcional en `components/shared/LogoutButton.tsx`.** Componente cliente que llama `supabase.auth.signOut()` y redirige a `/login`. Debe ser el único botón de logout del sidebar.
   _Prueba: con sesión iniciada, pulsar logout → vuelve a `/login`._
4. **Guard de sesión en `proxy.ts`.** Crear `proxy.ts` en la raíz con `createClient` de `utils/supabase/middleware.ts`, `supabase.auth.getUser()` y `publicRoutes = ['/login', '/activate']`. Sin sesión en ruta privada → `/login`. Con sesión en ruta pública → `/`. Exportar `config.matcher` excluyendo `api`, `_next/static`, `_next/image` y `png|svg|ico`.
   _Prueba: sin sesión, `/staff` → `/login`; con sesión, `/login` → `/`._
5. **Redirección por rol en `proxy.ts`.** Leer `role` de `public.users` por `user.id`. Mapear `/` a `/staff` o `/family` y aplicar los guards de prefijo `/staff/*` y `/family/*` según la tabla del data model.
   _Prueba: login como staff → `/staff`; acceso manual a `/family` → vuelve a `/staff`._
6. **Cierre estático.** Aplicar las desviaciones detectadas en el paso 1 y ejecutar `npm run lint` y `npx tsc --noEmit`.

## Acceptance criteria

- [ ] El formulario de `/login` acepta email y contraseña y llama a `supabase.auth.signInWithPassword()` usando `createClient` de `@/utils/supabase/client`.
- [ ] Credenciales correctas (`fernando@google.com` / `Abc123456@`) inician sesión y terminan en `/staff`.
- [ ] Credenciales incorrectas muestran un mensaje de error visible bajo el botón (`role="alert"`).
- [ ] Durante la autenticación el botón muestra `Iniciando sesión...` y está deshabilitado.
- [ ] Los botones `Personal` y `Familia` no cambian estado ni navegan.
- [ ] El enlace `¿Olvidaste tu contraseña?` no dispara ningún flujo.
- [ ] El botón de logout cierra la sesión y redirige a `/login`.
- [ ] Sin sesión, acceder a `/staff`, `/family` o `/staff/kids` redirige a `/login`.
- [ ] Con sesión, acceder a `/login` o `/activate` redirige a `/`.
- [ ] Un usuario `staff` o `admin` que entra en `/` termina en `/staff`.
- [ ] Un usuario `parent` que entra en `/` termina en `/family`.
- [ ] Un usuario `parent` que entra en `/staff/*` es redirigido a `/family`.
- [ ] Un usuario `staff` o `admin` que entra en `/family/*` es redirigido a `/staff`.
- [ ] `proxy.ts` existe en la raíz, exporta `proxy` y su `config.matcher` excluye `api`, `_next/static`, `_next/image` y assets `png|svg|ico`.
- [ ] Recargar cualquier página privada con sesión activa mantiene la sesión (cookies refrescadas).
- [ ] `npm run lint` pasa sin errores.
- [ ] `npx tsc --noEmit` pasa sin errores.
- [ ] No hay errores en la consola del navegador en `/login`, `/staff` ni `/family`.

## Decisions

- **Sí:** SPEC 13 describe el estado objetivo del login y SPEC 09 pasa a `Obsolete`. El código de SPEC 09 ya está en `main`; mantener dos specs vigentes del mismo tema genera dudas en la siguiente implementación.
- **Sí:** `proxy.ts` en la raíz en lugar de `middleware.ts`. Next.js 16 renombró la convención; la función exportada es `proxy`.
- **Sí:** Sesión con `supabase.auth.getUser()` y no `getSession()`. `getUser()` valida el token contra Supabase y es lo que recomienda `@supabase/ssr`.
- **Sí:** Rutas privadas por defecto y lista explícita de públicas (`/login`, `/activate`). Evita que una ruta nueva quede expuesta por olvido.
- **Sí:** Rol leído de `public.users.role` y no de `user_metadata`. `user_metadata` es editable por el usuario; `public.users` es la fuente de verdad de SPEC 08.
- **Sí:** Redirección por rol en el proxy (`/` → `/staff` o `/family`, guards de prefijo). Mantiene el comportamiento ya acordado en `openspec/changes/archive/2026-07-14-staff-family-separation/role-based-routing`.
- **Sí:** `window.location.href = '/'` tras login en vez de `router.push()`. Fuerza una petición nueva para que el proxy lea la sesión recién creada.
- **Sí:** Reutilizar `createClient` de `utils/supabase/middleware.ts`. Centraliza el manejo de cookies de `@supabase/ssr`.
- **Sí:** Error de login inline bajo el botón. Simple, sin toast ni modal.
- **No:** `router.push('/')` tras login. Puede dejar estado de sesión obsoleto en el cliente.
- **No:** Redirigir por rol dentro de la página de login. El proxy ya resuelve el destino con una sola fuente de verdad.
- **No:** Flujo de reset de contraseña. Va en su propia spec.
- **No:** Guardas de rol dentro de cada layout o page. Duplicaría la lógica del proxy.

## Risks

| Risk                                                                                         | Mitigation                                                                                                                          |
| -------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------- |
| Usuario autenticado sin fila en `public.users` (o `role` nulo) cae en `/` sin destino         | El proxy redirige `/` a `/login` y cierra la sesión cuando el rol no está definido.                                                 |
| Bucle de redirects si la sesión está corrupta o el token expiró                              | `getUser()` devuelve `null` y el proxy redirige a `/login`; `@supabase/ssr` limpia las cookies inválidas.                           |
| Query a `public.users` en cada request encarece el proxy                                     | Es una consulta por PK; aceptable para el volumen actual. Si molesta, mover `role` a `app_metadata` en otra spec.                   |
| Assets de `/public` con extensiones no listadas (`jpg`, `webp`, `woff2`) pasan por el proxy   | Ampliar la regex del `matcher` con las extensiones que se vayan añadiendo.                                                          |
| Sin `.env.local` el login falla con error de red genérico                                    | Documentar las variables en `.env.template` y exigirlas como requisito previo en la implementación.                                 |

## What is **not** in this spec

- Flujo de "¿Olvidaste tu contraseña?" y ruta `/reset-password`.
- Activación real de cuenta en `/activate` (crear password y validar código de invitación).
- Registro público / signup.
- OAuth y login social.
- Botones `Personal` y `Familia` funcionales.
- Gestión de sesión avanzada (remember me, múltiples sesiones, expiración configurable).
- Tests automatizados.
- Cambios de esquema, RLS o tablas.

Cada uno de esos, si llega, va en su propia spec.
