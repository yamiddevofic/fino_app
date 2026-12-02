-- Suscripciones y topes de gasto por categoria. Cada elemento es un
-- documento JSON pequeno: la app lo guarda primero en el dispositivo y lo
-- sincroniza igual que los registros (updated_at como cursor, deleted_at
-- para los borrados).
create table public.user_items (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  kind text not null check (kind in ('subscription', 'budget')),
  id text not null check (char_length(id) between 1 and 64),
  data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  primary key (user_id, kind, id)
);

create index user_items_user_updated_idx on public.user_items (user_id, updated_at);

create trigger user_items_touch before insert or update on public.user_items
  for each row execute function public.touch_updated_at();

alter table public.user_items enable row level security;

create policy "Cada usuario ve sus elementos" on public.user_items
  for select to authenticated using ((select auth.uid()) = user_id);
create policy "Cada usuario crea sus elementos" on public.user_items
  for insert to authenticated with check ((select auth.uid()) = user_id);
create policy "Cada usuario edita sus elementos" on public.user_items
  for update to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
