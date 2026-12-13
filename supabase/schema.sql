-- MOSS backend schema for Supabase.
-- Run in the Supabase SQL editor (or `supabase db push`), then run seed.sql.
-- Also enable Authentication → Sign In / Providers → "Allow anonymous sign-ins":
-- the app signs in anonymously until account screens are added.

-- Trail catalog: public, read-only for the app. Edit trails here and the app
-- picks them up on its next sync (and keeps them cached for offline use).
create table if not exists public.trails (
  id                    text primary key,
  name                  text not null,
  summary               text not null default '',
  region                text,
  distance_meters       double precision not null,
  estimated_minutes     integer not null,
  elevation_gain_meters double precision not null default 0,
  difficulty            text not null default 'moderate' check (difficulty in ('easy', 'moderate', 'hard')),
  image_url             text,
  is_featured           boolean not null default false,
  sort_order            integer not null default 0,
  -- [{"lat": 37.89, "lon": -122.57}, ...]
  route                 jsonb not null,
  -- [{"id", "title", "prompt", "detail", "symbol", "imageURL", "latitude", "longitude", "order"}, ...]
  waypoints             jsonb not null default '[]'::jsonb,
  updated_at            timestamptz not null default now()
);

-- Null where there is no elevation data.
alter table public.trails alter column elevation_gain_meters drop not null;

alter table public.trails enable row level security;

drop policy if exists "Trails are public" on public.trails;
create policy "Trails are public" on public.trails
  for select using (true);

-- Walks recorded on devices. Each user only sees their own.
create table if not exists public.walks (
  id                    uuid primary key,
  user_id               uuid not null default auth.uid() references auth.users (id) on delete cascade,
  -- No foreign key: walks may reference trails bundled in the app.
  trail_id              text not null,
  trail_name            text not null,
  started_at            timestamptz not null,
  ended_at              timestamptz,
  distance_meters       double precision not null default 0,
  duration_seconds      double precision not null default 0,
  elevation_gain_meters double precision not null default 0,
  reached_waypoint_ids  text[] not null default '{}',
  -- [{"lat", "lon", "alt", "t", "acc"}, ...]
  track                 jsonb not null default '[]'::jsonb,
  is_completed          boolean not null default false,
  updated_at            timestamptz not null default now()
);

alter table public.walks add column if not exists notes text not null default '';

create index if not exists walks_user_started_idx on public.walks (user_id, started_at desc);

alter table public.walks enable row level security;

drop policy if exists "Users manage their own walks" on public.walks;
create policy "Users manage their own walks" on public.walks
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

-- Photos taken during walks; the image itself lives in the walk-photos bucket
-- at <user id>/<walk id>/<photo id>.jpg.
create table if not exists public.walk_photos (
  id           uuid primary key,
  user_id      uuid not null default auth.uid() references auth.users (id) on delete cascade,
  walk_id      uuid not null references public.walks (id) on delete cascade,
  waypoint_id  text,
  storage_path text not null,
  taken_at     timestamptz not null,
  latitude     double precision,
  longitude    double precision
);

create index if not exists walk_photos_walk_idx on public.walk_photos (walk_id);

alter table public.walk_photos enable row level security;

drop policy if exists "Users manage their own photos" on public.walk_photos;
create policy "Users manage their own photos" on public.walk_photos
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

-- Private storage bucket; users can only touch files under their own user id.
insert into storage.buckets (id, name, public)
values ('walk-photos', 'walk-photos', false)
on conflict (id) do nothing;

drop policy if exists "Users read their own walk photos" on storage.objects;
create policy "Users read their own walk photos" on storage.objects
  for select using (bucket_id = 'walk-photos' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "Users upload their own walk photos" on storage.objects;
create policy "Users upload their own walk photos" on storage.objects
  for insert with check (bucket_id = 'walk-photos' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "Users update their own walk photos" on storage.objects;
create policy "Users update their own walk photos" on storage.objects
  for update using (bucket_id = 'walk-photos' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "Users delete their own walk photos" on storage.objects;
create policy "Users delete their own walk photos" on storage.objects
  for delete using (bucket_id = 'walk-photos' and (storage.foldername(name))[1] = auth.uid()::text);
