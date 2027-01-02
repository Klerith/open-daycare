# SPEC 14 — Mantenimiento de niños: tablas rooms/children, RLS y alta desde /staff/kids

> **Estado:** Implementado
> **Depende de:** SPEC 07 (daycares), SPEC 08 (users + helpers RLS), SPEC 09/13 (auth y rutas), SPEC 10 (referencia de rooms/children)
> **Fecha:** 2027-01-02
> **Objetivo:** Materializar en Supabase las tablas `rooms` y `children` (no existían en remoto pese a SPEC 10), con RLS segura por guardería, seed de 3 salas por defecto (incluida Soles) sin niños, y dejar operativo el alta y listado real en `/staff/kids`.

## Scope

**In:**

- Enums `child_status` (`active`, `archived`) y `relationship_type` (`father`, `mother`, `guardian`).
- Tabla `rooms` con `UNIQUE (daycare_id, name)`, índice por `daycare_id` y RLS.
- Tabla `children` con índices, trigger `updated_at` (`private.set_updated_at()`) y RLS.
- Helper `private.room_in_current_daycare(uuid)` (`SECURITY DEFINER`) para validar la guardería a través de la sala.
- Políticas RLS: lectura para usuarios autenticados de la misma guardería; escritura (INSERT/UPDATE/DELETE) solo staff/admin **de la misma guardería**.
- Seed idempotente de 3 salas (`Soles`, `Estrellas`, `Arcoíris`) solo en `Guardería Sala Soles`. Sin niños seed.
- `/staff/kids`: listado real agrupado por sala (incluye salas con `0 niños`), buscador frontend y alta de niño.
- `/staff/kids/[id]`: perfil real con sala, edad, etiquetas de alergia y notas médicas.
- Sincronizar la migración local con el `version` aplicado en remoto.

**Out of scope:**

- Editar o archivar niños (borrado lógico) y gestión de salas desde la UI.
- `parent_children` e invitaciones.
- Subida de foto de perfil.

## Data model

### Migración `20270102080007_10_create_rooms_and_children.sql`

- `rooms`: `id uuid PK`, `daycare_id uuid FK → daycares`, `name text NOT NULL CHECK (no vacío)`, `created_at`, `UNIQUE (daycare_id, name)`.
- `children`: `id uuid PK`, `room_id uuid FK → rooms`, `full_name text NOT NULL CHECK (no vacío)`, `birth_date date`, `enrolled_at date`, `medical_notes text`, `allergy_tags text[] NOT NULL DEFAULT '{}'`, `photo_consent boolean DEFAULT true`, `status child_status DEFAULT 'active'`, `created_at`, `updated_at`.
- Índices: `rooms_daycare_id_idx (daycare_id)`, `children_room_status_idx (room_id, status)`.
- Trigger: `children_set_updated_at` → `private.set_updated_at()`.

### RLS

- `rooms`:
  - SELECT (`authenticated`): `daycare_id = private.current_user_daycare_id()`.
  - INSERT/UPDATE/DELETE (`authenticated`): `private.has_role(ARRAY['staff','admin'])` y misma guardería (UPDATE con `USING` y `WITH CHECK`).
- `children`:
  - SELECT (`authenticated`): `private.room_in_current_daycare(room_id)`.
  - INSERT/UPDATE/DELETE (`authenticated`): `private.has_role(ARRAY['staff','admin'])` y `private.room_in_current_daycare(room_id)`.
- `private.room_in_current_daycare(uuid)`: `SECURITY DEFINER`, `search_path = public`, `REVOKE ALL` de `PUBLIC, anon, authenticated`, `GRANT EXECUTE` a `authenticated`.

### Seed

```sql
INSERT INTO rooms (daycare_id, name)
SELECT d.id, v.name
FROM public.daycares d
CROSS JOIN (VALUES ('Soles'), ('Estrellas'), ('Arcoíris')) AS v(name)
WHERE d.name = 'Guardería Sala Soles'
ON CONFLICT (daycare_id, name) DO NOTHING;
```

### Tipos TypeScript

```ts
export interface Room { id: string; daycare_id: string; name: string; created_at: string; }
export interface Child {
  id: string; room_id: string; full_name: string;
  birth_date: string; enrolled_at: string;
  medical_notes: string | null; allergy_tags: string[];
  photo_consent: boolean; status: 'active' | 'archived';
  created_at: string; updated_at: string;
}
export interface ChildWithRoom extends Child { room_name: string | null; }
export interface RoomGroup { room: Room; children: Child[]; }
```

## Implementation plan

1. **Migración.** Aplicar vía `apply_migration` enums, tablas, helper, políticas RLS, índices, trigger y seed; guardar el archivo local con el mismo `version`.
2. **Capa de datos (`app/_actions/children.ts`).**
   - `getChildrenGroupedByRoom()`: una consulta a `rooms` y otra a `children` activos, agrupación en memoria (sin N+1).
   - `getChildById(id)`: selección con `rooms(name)` para incluir `room_name`.
   - `createChild(input)`: valida usuario, rol staff/admin, guardería, nombre, fechas ISO (`birth_date` no futura, `enrolled_at >= birth_date`) y que la sala pertenezca a su guardería; normaliza `allergy_tags`; revalida `/staff/kids`.
3. **Pantalla `/staff/kids`.**
   - Server component `app/staff/kids/page.tsx`: comprueba sesión y carga `getChildrenGroupedByRoom()`.
   - `components/kids/KidsPageClient.tsx`: muestra todas las salas con contador real (incluido `0 niños`), estado vacío por sala y búsqueda por nombre normalizada (sin acentos); tras crear llama a `router.refresh()`.
4. **Modal de alta (`components/kids/AddKidModal.tsx`).**
   - Errores generales en bloque propio, no en el campo fecha.
   - Valida fecha completa, válida y no futura; `enrolled_at` = hoy.
   - Alergias: etiquetas separadas por coma; conocidas se mapean (`maní`→`peanut`, `lactosa`→`lactose`, `gluten`→`gluten`), desconocidas se guardan como slug (`frutos secos`→`frutos_secos`).
   - `photo_consent` por defecto `true`.
5. **Tarjeta y perfil.**
   - `components/kids/KidCard.tsx`: pinta todas las etiquetas de alergia con color asociado.
   - `app/staff/kids/[id]/page.tsx`: usa `room_name`, muestra el aviso de alergias/notas si existe al menos uno y lista las etiquetas.
6. **Limpieza.** `app/_lib/kid-utils.ts`: normalización de etiquetas, helpers `ddmmyyyyToISO` y `getTodayISO`, eliminación de duplicados.
7. **Verificación.** `npx tsc --noEmit`, `npm run lint` y prueba de RLS con rol `authenticated`.

## Acceptance criteria

- [x] Existen los enums `child_status` y `relationship_type`.
- [x] Existen las tablas `rooms` y `children` con RLS habilitado e índices.
- [x] `rooms` tiene 3 salas (`Soles`, `Estrellas`, `Arcoíris`) en Guardería Sala Soles y `children` está vacía.
- [x] RLS permite leer solo filas de la misma guardería.
- [x] RLS solo permite escribir a staff/admin de la misma guardería; un `room_id` ajeno se rechaza.
- [x] `createChild` valida en servidor y no confía en datos del cliente.
- [x] `/staff/kids` muestra las salas reales con contador (incluidas vacías) y busca por nombre.
- [x] Crear un niño lo inserta en `children`, refresca la lista y aparece en su sala.
- [x] `/staff/kids/[id]` muestra datos reales, edad, sala, etiquetas de alergia y notas.
- [x] `npx tsc --noEmit` y `npm run lint` pasan sin errores.
- [ ] Prueba visual/manual en navegador con `npm run dev` (pendiente de variables de entorno locales).

## Decisions

- **Sí:** restringir la escritura a la misma guardería mediante `private.room_in_current_daycare`; el SQL de SPEC 10 solo comprobaba el rol.
- **Sí:** `SECURITY DEFINER` en `private` con `REVOKE`/`GRANT` explícitos, según las reglas del proyecto.
- **Sí:** `allergy_tags NOT NULL DEFAULT '{}'` para simplificar la API aunque el diccionario lo dejaba nullable.
- **Sí:** conservar etiquetas de alergia desconocidas como slug en vez de descartarlas.
- **Sí:** mostrar salas vacías en `/staff/kids` para que se vean las 3 salas por defecto.
- **Sí:** `UNIQUE (daycare_id, name)` para que el seed sea idempotente con `ON CONFLICT`.
- **No:** editar/archivar niños ni gestionar salas en esta iteración.

## Risks

| Risk | Mitigation |
| --- | --- |
| `getTodayISO()` usa zona horaria local del servidor | Almacenamiento en `date` sin hora; aceptable para el caso de uso. |
| `UNIQUE (daycare_id, name)` impide salas con el mismo nombre en una guardería | Suficiente para el volumen actual; si se necesita, añadir sufijo o jerarquía en otra spec. |
| Consultas de `children` usan RLS con helper `SECURITY DEFINER` | Volumen bajo (<200 niños por guardería); helper `STABLE` y con `search_path` fijo. |
