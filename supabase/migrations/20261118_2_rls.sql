-- PawID · Parte 2: Row Level Security (RLS)
--
-- Cierra las tablas: cada usuario solo ve y modifica sus propios datos,
-- `veterinarias` queda de solo lectura y cada usuario solo sube fotos en su
-- carpeta. Borra los hashes de contraseña antiguos (SHA-256).
--
-- IMPORTANTE: ejecutar DESPUÉS de la Parte 1 y cuando el sitio web ya use
-- Supabase Auth; si no, el login del sitio web deja de funcionar.
--
-- Cómo aplicarlo: Supabase → SQL Editor → pegar este archivo → Run.

-- ─── 1. Row Level Security ────────────────────────────────────────────────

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

-- ─── 2. Storage: fotos de mascotas ────────────────────────────────────────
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
