-- Informe mensual con IA: uno por cuenta y por mes. Solo la funcion
-- monthly-report (con la clave de servicio) escribe aqui, asi que el limite
-- no se puede saltar desde la app.
create table public.ai_reports (
  user_id uuid not null references auth.users (id) on delete cascade,
  month text not null check (month ~ '^\d{4}-\d{2}$'),
  status text not null default 'pending' check (status in ('pending', 'ready')),
  html text,
  model text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (user_id, month)
);

create trigger ai_reports_touch before insert or update on public.ai_reports
  for each row execute function public.touch_updated_at();

alter table public.ai_reports enable row level security;

create policy "Cada usuario ve sus informes" on public.ai_reports
  for select to authenticated using ((select auth.uid()) = user_id);
