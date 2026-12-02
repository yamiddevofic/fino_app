-- Fip, el chat con IA: mensajes que manda cada cuenta por dia, para limitar
-- el gasto en la IA. Solo la funcion fip-chat (con la clave de servicio) lee
-- y escribe aqui: la tabla no tiene politicas para los usuarios.
create table public.ai_chat_usage (
  user_id uuid not null references auth.users (id) on delete cascade,
  day date not null,
  messages integer not null default 0 check (messages >= 0),
  primary key (user_id, day)
);

alter table public.ai_chat_usage enable row level security;

-- Cuenta un mensaje del dia (hora de Colombia) si no se paso de p_limit.
-- Devuelve los mensajes usados hoy, o null si ya se llego al limite.
create function public.use_fip_message(p_user uuid, p_limit integer)
returns integer
language sql
set search_path = ''
as $$
  insert into public.ai_chat_usage as u (user_id, day, messages)
  values (p_user, (now() at time zone 'America/Bogota')::date, 1)
  on conflict (user_id, day) do update
    set messages = u.messages + 1
    where u.messages < p_limit
  returning messages;
$$;

revoke execute on function public.use_fip_message(uuid, integer)
  from public, anon, authenticated;
