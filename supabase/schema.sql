-- Chess Platform database schema.
-- Run this single file in Supabase SQL Editor to create the full database.

create extension if not exists pgcrypto;

create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

create table if not exists public.users (
  id uuid primary key references auth.users(id) on delete cascade,
  email text unique,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.profiles (
  id uuid primary key references public.users(id) on delete cascade,
  username text unique not null,
  avatar_url text,
  wins integer not null default 0,
  losses integer not null default 0,
  draws integer not null default 0,
  match_history jsonb not null default '[]'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.user_settings (
  user_id uuid primary key references public.users(id) on delete cascade,
  settings jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.games (
  id uuid primary key default gen_random_uuid(),
  white_user_id uuid references public.users(id) on delete set null,
  black_user_id uuid references public.users(id) on delete set null,
  mode text not null default 'local',
  status text not null default 'active',
  result text,
  result_reason text,
  current_fen text not null,
  final_fen text,
  pgn text,
  time_control jsonb not null default '{}'::jsonb,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.moves (
  id bigserial primary key,
  game_id uuid not null references public.games(id) on delete cascade,
  move_number integer not null,
  color text not null check (color in ('w', 'b')),
  san text not null,
  lan text,
  from_square text not null,
  to_square text not null,
  promotion text,
  captured text,
  fen_after text not null,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  unique (game_id, move_number, color)
);

create table if not exists public.saved_games (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users(id) on delete cascade,
  game_id uuid references public.games(id) on delete cascade,
  title text not null,
  state jsonb not null,
  fen text not null,
  pgn text,
  auto_saved boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.game_statistics (
  user_id uuid primary key references public.users(id) on delete cascade,
  games_played integer not null default 0,
  wins integer not null default 0,
  losses integer not null default 0,
  draws integer not null default 0,
  current_streak integer not null default 0,
  longest_streak integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.leaderboard (
  user_id uuid primary key references public.users(id) on delete cascade,
  username text not null,
  avatar_url text,
  wins integer not null default 0,
  losses integer not null default 0,
  draws integer not null default 0,
  updated_at timestamptz not null default now()
);

alter table public.profiles drop column if exists rating;
alter table public.game_statistics drop column if exists rating;
alter table public.game_statistics drop column if exists best_rating;
alter table public.leaderboard drop column if exists rating;

create index if not exists games_players_idx on public.games (white_user_id, black_user_id);
create index if not exists games_status_idx on public.games (status);
create index if not exists moves_game_idx on public.moves (game_id, move_number);
create index if not exists saved_games_user_idx on public.saved_games (user_id, updated_at desc);
drop index if exists leaderboard_rating_idx;
create index if not exists leaderboard_results_idx on public.leaderboard (wins desc, draws desc, losses asc);

drop trigger if exists set_users_updated_at on public.users;
create trigger set_users_updated_at before update on public.users for each row execute function public.set_updated_at();

drop trigger if exists set_profiles_updated_at on public.profiles;
create trigger set_profiles_updated_at before update on public.profiles for each row execute function public.set_updated_at();

drop trigger if exists set_user_settings_updated_at on public.user_settings;
create trigger set_user_settings_updated_at before update on public.user_settings for each row execute function public.set_updated_at();

drop trigger if exists set_games_updated_at on public.games;
create trigger set_games_updated_at before update on public.games for each row execute function public.set_updated_at();

drop trigger if exists set_saved_games_updated_at on public.saved_games;
create trigger set_saved_games_updated_at before update on public.saved_games for each row execute function public.set_updated_at();

drop trigger if exists set_game_statistics_updated_at on public.game_statistics;
create trigger set_game_statistics_updated_at before update on public.game_statistics for each row execute function public.set_updated_at();

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  profile_name text;
begin
  profile_name := coalesce(new.raw_user_meta_data->>'username', split_part(new.email, '@', 1), 'player');

  insert into public.users (id, email)
  values (new.id, new.email)
  on conflict (id) do update set email = excluded.email;

  insert into public.profiles (id, username)
  values (new.id, profile_name)
  on conflict (id) do nothing;

  insert into public.user_settings (user_id, settings)
  values (new.id, '{}'::jsonb)
  on conflict (user_id) do nothing;

  insert into public.game_statistics (user_id)
  values (new.id)
  on conflict (user_id) do nothing;

  insert into public.leaderboard (user_id, username)
  values (new.id, profile_name)
  on conflict (user_id) do nothing;

  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
after insert on auth.users
for each row execute function public.handle_new_user();

insert into storage.buckets (id, name, public)
values ('avatars', 'avatars', true)
on conflict (id) do update set public = excluded.public;

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'games'
  ) then
    alter publication supabase_realtime add table public.games;
  end if;

  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'moves'
  ) then
    alter publication supabase_realtime add table public.moves;
  end if;

  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'saved_games'
  ) then
    alter publication supabase_realtime add table public.saved_games;
  end if;
end;
$$;

alter table public.users enable row level security;
alter table public.profiles enable row level security;
alter table public.user_settings enable row level security;
alter table public.games enable row level security;
alter table public.moves enable row level security;
alter table public.saved_games enable row level security;
alter table public.game_statistics enable row level security;
alter table public.leaderboard enable row level security;

drop policy if exists "Users read own row" on public.users;
create policy "Users read own row" on public.users for select using (auth.uid() = id);

drop policy if exists "Users update own row" on public.users;
create policy "Users update own row" on public.users for update using (auth.uid() = id) with check (auth.uid() = id);

drop policy if exists "Profiles are public" on public.profiles;
create policy "Profiles are public" on public.profiles for select using (true);

drop policy if exists "Users insert own profile" on public.profiles;
create policy "Users insert own profile" on public.profiles for insert with check (auth.uid() = id);

drop policy if exists "Users update own profile" on public.profiles;
create policy "Users update own profile" on public.profiles for update using (auth.uid() = id) with check (auth.uid() = id);

drop policy if exists "Users read own settings" on public.user_settings;
create policy "Users read own settings" on public.user_settings for select using (auth.uid() = user_id);

drop policy if exists "Users write own settings" on public.user_settings;
create policy "Users write own settings" on public.user_settings for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "Game participants read games" on public.games;
create policy "Game participants read games" on public.games
for select using (auth.uid() in (white_user_id, black_user_id) or status = 'public');

drop policy if exists "Game participants create games" on public.games;
create policy "Game participants create games" on public.games
for insert with check (auth.uid() in (white_user_id, black_user_id));

drop policy if exists "Game participants update games" on public.games;
create policy "Game participants update games" on public.games
for update using (auth.uid() in (white_user_id, black_user_id))
with check (auth.uid() in (white_user_id, black_user_id));

drop policy if exists "Game participants read moves" on public.moves;
create policy "Game participants read moves" on public.moves
for select using (
  exists (
    select 1 from public.games
    where games.id = moves.game_id
    and (auth.uid() in (games.white_user_id, games.black_user_id) or games.status = 'public')
  )
);

drop policy if exists "Game participants write moves" on public.moves;
create policy "Game participants write moves" on public.moves
for insert with check (
  exists (
    select 1 from public.games
    where games.id = moves.game_id
    and auth.uid() in (games.white_user_id, games.black_user_id)
  )
);

drop policy if exists "Users manage own saved games" on public.saved_games;
create policy "Users manage own saved games" on public.saved_games
for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "Users read own statistics" on public.game_statistics;
create policy "Users read own statistics" on public.game_statistics for select using (auth.uid() = user_id);

drop policy if exists "Users update own statistics" on public.game_statistics;
create policy "Users update own statistics" on public.game_statistics
for update using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "Leaderboard is public" on public.leaderboard;
create policy "Leaderboard is public" on public.leaderboard for select using (true);

drop policy if exists "Users update own leaderboard row" on public.leaderboard;
create policy "Users update own leaderboard row" on public.leaderboard
for update using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "Avatar images are public" on storage.objects;
create policy "Avatar images are public" on storage.objects
for select using (bucket_id = 'avatars');

drop policy if exists "Users upload own avatar" on storage.objects;
create policy "Users upload own avatar" on storage.objects
for insert with check (bucket_id = 'avatars' and auth.uid()::text = (storage.foldername(name))[1]);

drop policy if exists "Users update own avatar" on storage.objects;
create policy "Users update own avatar" on storage.objects
for update using (bucket_id = 'avatars' and auth.uid()::text = (storage.foldername(name))[1])
with check (bucket_id = 'avatars' and auth.uid()::text = (storage.foldername(name))[1]);
