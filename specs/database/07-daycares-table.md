# SPEC 07 — Daycares table with RLS and seed data

> **Status:** Implementado
> **Depends on:** None (primera tabla del esquema)
> **Date:** 2026-07-08
> **Objective:** Crear la tabla `daycares` con RLS, políticas restrictivas y datos semilla, aplicada en Supabase como primera migración del esquema.

## Scope

**In:**

- Crear tabla `daycares` con columnas `id` (uuid PK), `name` (text NOT NULL), `created_at` (timestamptz NOT NULL DEFAULT now()).
- Habilitar Row Level Security y crear 4 políticas: SELECT público, INSERT/UPDATE/DELETE bloqueados (`false`).
- Insertar 4 guarderías semilla de forma idempotente.
- Aplicar como migración Supabase (`apply_migration`).

**Out of scope (for future specs):**

- Columnas `address` y `updated_at` (no están en la referencia `db-schema`).
- Enums y resto de tablas (`users`, `rooms`, `children`, etc.).
- CRUD visual de daycares.
- Migrar los mocks existentes a datos reales.

## Data model

```sql
CREATE TABLE daycares (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
```

Posición sobre la migración anterior `001_create_daycares_table.sql`: quedaba obsoleta y no se aplicaba; eliminada del repo al reconciliar migraciones (SPEC 08).

## Implementation plan

1. Crear `supabase/migrations/20270101175324_01_create_daycares_table.sql` con tabla, RLS, políticas y seed idempotente.
2. Aplicar la migración con `apply_migration`.
3. Verificar con `list_tables` que la tabla y columnas existen y con `execute_sql` que hay 4 filas y RLS activo.
4. Revisar advisors de seguridad y performance.

## Acceptance criteria

- [x] La tabla `daycares` existe con `id`, `name`, `created_at`.
- [x] RLS está habilitado en `daycares`.
- [x] SELECT es público y INSERT/UPDATE/DELETE están bloqueados.
- [x] Existen 4 filas semilla incluyendo "Guardería Sala Soles".
- [x] La migración se aplicó sin errores.

## Decisions

- **Sí:** Alinear columnas a la referencia `db-schema` (`id`, `name`, `created_at`), sin `address` ni `updated_at`.
- **Sí:** Reutilizar SPEC 07 y crear migración nueva con timestamp; `001_create_daycares_table.sql` queda obsoleta sin tocar.
- **Sí:** SELECT público y escritura bloqueada (`false`); se abrirá cuando existan roles.
- **Sí:** Seed idempotente con `WHERE NOT EXISTS` (sin añadir `UNIQUE` a `name`).
- **No:** Crear enums u otras tablas en esta spec.

## Risks

| Risk | Mitigation |
| ---- | ---------- |
| Políticas de escritura `false` bloquean CRUD futuro | Se relajarán al introducir `users` y roles. |
| La migración antigua `001_...sql` seguía en el repo sin aplicar | Eliminada del repo al reconciliar migraciones (SPEC 08). |

## What is **not** in this spec

- Columnas `address` / `updated_at`.
- Otras tablas o enums.
- UI de gestión de daycares.
- Migración de mocks.

Cada uno de esos, si llega, va en su propia spec.
