-- PawID · Parte 1: autenticación con Supabase Auth
--
-- Agrega lo que necesita el login nuevo de la app. NO cambia permisos ni
-- afecta al sitio web: solo agrega la columna auth_id (vacía) y cuatro
-- funciones nuevas. Se puede ejecutar antes de adaptar el sitio web.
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

-- ¿El usuario con sesión iniciada ya tenía perfil? La usa "Crear cuenta con
-- Google": según el BPMN "Crear Cuenta" (Eva 2), si la cuenta ya existe se
-- informa al usuario en vez de entrar.
create or replace function public.tiene_perfil()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.usuarios u
     where u.auth_id = auth.uid()
        or lower(u.email) = (select lower(a.email) from auth.users a where a.id = auth.uid())
  );
$$;

revoke all on function public.tiene_perfil() from public;
grant execute on function public.tiene_perfil() to authenticated;
