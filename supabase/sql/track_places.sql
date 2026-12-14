-- Named places for Live Tracking (shops, warehouse, places visited often).
-- A STOP within radius_m of a place shows the place's name. Admins only.
create table if not exists public.track_places (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) between 1 and 80),
  lat double precision not null check (lat between -90 and 90),
  lng double precision not null check (lng between -180 and 180),
  radius_m integer not null default 80 check (radius_m between 20 and 1000),
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.track_places enable row level security;

drop policy if exists "track_places admin all" on public.track_places;
create policy "track_places admin all" on public.track_places
  for all using (public.emp_is_admin()) with check (public.emp_is_admin());

grant select, insert, update, delete on public.track_places to authenticated;

-- Place type (icon in reports).
alter table public.track_places add column if not exists kind text not null default 'shop'
  check (kind in ('shop','warehouse','customer','fuel','other'));
