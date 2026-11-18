-- PawID · Vista Pública de Emergencia
-- Función que entrega SOLO los datos públicos de una mascota a partir de su
-- UUID (el que va en el código QR). Quien escanea el QR no necesita cuenta y
-- no puede leer la tabla `mascotas` directamente: solo puede llamar a esta
-- función, que no devuelve correo, usuario_id ni historial médico.
--
-- Cómo aplicarla: Supabase → SQL Editor → pegar este archivo → Run.

create or replace function public.ficha_publica(p_id uuid)
returns table (
  id               uuid,
  nombre           text,
  especie          text,
  raza             text,
  fecha_nacimiento text,
  peso_kg          numeric,
  vacunas          text,
  descripcion      text,
  foto_path        text,
  dueno_nombre     text,
  dueno_telefono   text
)
language sql
stable
security definer
set search_path = public
as $$
  select m.id,
         m.nombre::text,
         m.especie::text,
         m.raza::text,
         m.fecha_nacimiento::text,   -- yyyy-MM-dd (datos antiguos: dd/MM/yyyy o vacío)
         m.peso_kg::numeric,
         m.vacunas::text,
         left(m.descripcion::text, 300),
         m.foto_path::text,
         m.dueno_nombre::text,
         m.dueno_telefono::text
  from public.mascotas m
  where m.id = p_id;
$$;

-- Solo se permite ejecutar la función (no leer la tabla) a los visitantes.
revoke all on function public.ficha_publica(uuid) from public;
grant execute on function public.ficha_publica(uuid) to anon, authenticated;
