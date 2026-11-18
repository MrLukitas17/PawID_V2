-- PawID · Autenticación con Supabase Auth y Row Level Security (RLS)
--
-- Qué hace este script:
--   1. Liga cada fila de `usuarios` con su cuenta de Supabase Auth (auth_id).
--   2. Crea la función `vincular_usuario`, que la app llama después de iniciar
--      sesión para obtener (o crear) el perfil del usuario.
--   3. Activa RLS en todas las tablas: cada usuario solo ve y modifica sus
--      propios datos. `veterinarias` queda de solo lectura.
--   4. Restringe la subida de fotos del bucket `mascotas-fotos` a la carpeta
--      de cada usuario.
--
-- IMPORTANTE: aplicar junto con la versión nueva de la app y del sitio web.
-- La versión anterior (login con la tabla `usuarios`) deja de funcionar.
--
-- Cómo aplicarlo: Supabase → SQL Editor → pegar este archivo → Run.

-- ─── 1. Vínculo usuarios ↔ auth.users ─────────────────────────────────────

alter table public.usuarios
  add column if not exists auth_id uuid unique references auth.users (id) on delete set null;

-- ─── 2. Funciones auxiliares ──────────────────────────────────────────────

-- id de `usuarios` del usuario que tiene la sesión iniciada (o null).
create or replace function public.mi_usuario_id()
returns uuid
language sql
stable
security definer
set search_path = public
as $$
  select u.id from public.usuarios u where u.auth_id = auth.uid() limit 1;
$$;

revoke all on function public.mi_usuario_id() from public;
grant execute on function public.mi_usuario_id() to authenticated;

-- Devuelve el perfil del usuario con sesión iniciada. Si no existe, lo crea.
-- Un correo = una cuenta: si ya existe un perfil con el mismo correo
-- (registrado con correo y contraseña o con Google), se liga a esa cuenta y
-- se conservan sus mascotas, historial y calendario, sin duplicar al
-- cliente (criterio de la historia "Inicio de sesión" del Jira). Solo se
-- liga si Supabase verificó el correo (confirmación por correo o Google).
create or replace function public.vincular_usuario(p_nombre text default '', p_foto text default '')
returns json
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid       uuid := auth.uid();
  v_email     text;
  v_proveedor text;
  v_nombre    text;
  v_confirm   timestamptz;
  v_id        uuid;
begin
  if v_uid is null then
    raise exception 'Sesión no iniciada';
  end if;

  select lower(a.email),
         coalesce(a.raw_app_meta_data ->> 'provider', 'email'),
         coalesce(nullif(trim(p_nombre), ''),
                  nullif(trim(a.raw_user_meta_data ->> 'nombre'), ''),
                  nullif(trim(a.raw_user_meta_data ->> 'full_name'), ''),
                  split_part(a.email, '@', 1)),
         a.email_confirmed_at
    into v_email, v_proveedor, v_nombre, v_confirm
    from auth.users a
   where a.id = v_uid;

  -- Las cuentas de Google llegan con el correo verificado; las de correo y
  -- contraseña quedan verificadas al crearse (Confirm email desactivado,
  -- según el BPMN "Crear Cuenta" del Eva 2).
  if v_confirm is null then
    raise exception 'Correo no verificado';
  end if;

  select u.id into v_id from public.usuarios u where u.auth_id = v_uid;

  if v_id is null then
    update public.usuarios u
       set auth_id = v_uid
     where u.id = (
       select u2.id from public.usuarios u2
        where lower(u2.email) = v_email
          and u2.auth_id is null
        order by u2.created_at
        limit 1)
    returning u.id into v_id;
  end if;

  if v_id is null then
    insert into public.usuarios (nombre, email, password, telefono, foto_path, proveedor, foto_google, auth_id)
    values (v_nombre, v_email, '', '', '', v_proveedor, coalesce(p_foto, ''), v_uid)
    returning id into v_id;
  end if;

  return (
    select json_build_object(
             'id', u.id,
             'nombre', u.nombre,
             'email', u.email,
             'telefono', u.telefono,
             'foto_path', u.foto_path)
      from public.usuarios u
     where u.id = v_id);
end;
$$;

revoke all on function public.vincular_usuario(text, text) from public;
grant execute on function public.vincular_usuario(text, text) to authenticated;

-- ¿Existe una cuenta con este correo? La usan el registro ("Correo ya en
-- uso") y el BPMN "Cambiar Contraseña" ("correo no encontrado"). Solo
-- responde verdadero o falso; no entrega ningún dato de la cuenta.
create or replace function public.correo_registrado(p_email text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from auth.users a where lower(a.email) = lower(trim(p_email))
  );
$$;

revoke all on function public.correo_registrado(text) from public;
grant execute on function public.correo_registrado(text) to anon, authenticated;

-- ─── 3. Row Level Security ────────────────────────────────────────────────

-- Se eliminan las políticas anteriores de estas tablas para que no quede
-- ninguna regla permisiva (las políticas de Postgres se suman con OR).
do $$
declare r record;
begin
  for r in
    select tablename, policyname from pg_policies
     where schemaname = 'public'
       and tablename in ('usuarios', 'mascotas', 'historial_medico', 'calendario', 'veterinarias')
  loop
    execute format('drop policy %I on public.%I', r.policyname, r.tablename);
  end loop;
end $$;

alter table public.usuarios         enable row level security;
alter table public.mascotas         enable row level security;
alter table public.historial_medico enable row level security;
alter table public.calendario       enable row level security;
alter table public.veterinarias     enable row level security;

-- usuarios: cada uno lee y edita solo su perfil (la creación la hace vincular_usuario).
create policy usuarios_select_propio on public.usuarios
  for select to authenticated using (auth_id = auth.uid());
create policy usuarios_update_propio on public.usuarios
  for update to authenticated using (auth_id = auth.uid()) with check (auth_id = auth.uid());

-- mascotas, historial_medico y calendario: solo los datos del propio usuario.
create policy mascotas_propias on public.mascotas
  for all to authenticated
  using (usuario_id::text = public.mi_usuario_id()::text)
  with check (usuario_id::text = public.mi_usuario_id()::text);

create policy historial_propio on public.historial_medico
  for all to authenticated
  using (usuario_id::text = public.mi_usuario_id()::text)
  with check (usuario_id::text = public.mi_usuario_id()::text);

create policy calendario_propio on public.calendario
  for all to authenticated
  using (usuario_id::text = public.mi_usuario_id()::text)
  with check (usuario_id::text = public.mi_usuario_id()::text);

-- veterinarias: caché pública de OpenStreetMap, solo lectura.
create policy veterinarias_lectura on public.veterinarias
  for select to anon, authenticated using (true);

-- La columna password ya no se usa: Supabase Auth guarda las contraseñas.
-- Se borran los hashes antiguos (SHA-256 sin sal).
update public.usuarios set password = '' where password <> '';

-- ─── 4. Storage: fotos de mascotas ────────────────────────────────────────
-- El bucket sigue siendo público para LEER (la Vista Pública de Emergencia
-- muestra la foto), pero cada usuario solo sube, cambia o borra archivos
-- dentro de su carpeta: mascotas-fotos/<id de usuario>/...

drop policy if exists pawid_fotos_select on storage.objects;
drop policy if exists pawid_fotos_insert on storage.objects;
drop policy if exists pawid_fotos_update on storage.objects;
drop policy if exists pawid_fotos_delete on storage.objects;

-- (la subida usa upsert, que también necesita poder leer el archivo propio)
create policy pawid_fotos_select on storage.objects
  for select to authenticated
  using (bucket_id = 'mascotas-fotos'
         and (storage.foldername(name))[1] = public.mi_usuario_id()::text);

create policy pawid_fotos_insert on storage.objects
  for insert to authenticated
  with check (bucket_id = 'mascotas-fotos'
              and (storage.foldername(name))[1] = public.mi_usuario_id()::text);

create policy pawid_fotos_update on storage.objects
  for update to authenticated
  using (bucket_id = 'mascotas-fotos'
         and (storage.foldername(name))[1] = public.mi_usuario_id()::text);

create policy pawid_fotos_delete on storage.objects
  for delete to authenticated
  using (bucket_id = 'mascotas-fotos'
         and (storage.foldername(name))[1] = public.mi_usuario_id()::text);
