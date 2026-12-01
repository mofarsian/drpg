-- DRPG upgrade for a project set up with the earlier versions.
-- Safe to run more than once: it drops and recreates its own policies and functions, and never touches your data.
-- (It replaces the open policies on the seat table, so run it while nobody is mid-match.)

create table if not exists drpg_rooms (code text primary key, host_uid uuid not null, created_at timestamptz default now());
alter table drpg_log add column if not exists uid uuid default auth.uid();
alter table drpg_seats add column if not exists uid uuid default auth.uid();
do $$ begin
  alter table drpg_log add constraint drpg_log_msg_size check (pg_column_size(msg) < 20000) not valid;
exception when duplicate_object then null; end $$;

create table if not exists drpg_matches (code text, seed bigint, winner text, tick int, players jsonb, verified_at timestamptz default now(), primary key (code, seed));
create table if not exists drpg_stats (
  user_id uuid primary key references auth.users(id) on delete cascade,
  played int not null default 0, wins int not null default 0, kills int not null default 0, deaths int not null default 0,
  assists int not null default 0, dealt int not null default 0, healed int not null default 0, taken int not null default 0,
  mvps int not null default 0, heroes jsonb not null default '{}', updated_at timestamptz default now());

alter table drpg_rooms enable row level security;
alter table drpg_matches enable row level security;
alter table drpg_stats enable row level security;

drop policy if exists "log add" on drpg_log;
drop policy if exists "seats all" on drpg_seats;
drop policy if exists "rooms read" on drpg_rooms;
drop policy if exists "seats read" on drpg_seats;
drop policy if exists "matches read" on drpg_matches;
drop policy if exists "stats read" on drpg_stats;
create policy "rooms read" on drpg_rooms for select to authenticated using (true);
create policy "log add" on drpg_log for insert to authenticated with check (uid = auth.uid());
create policy "seats read" on drpg_seats for select to authenticated using (true);
create policy "matches read" on drpg_matches for select to authenticated using (true);
create policy "stats read" on drpg_stats for select to authenticated using (true);

revoke insert, update, delete on drpg_seats from authenticated;
grant select on drpg_rooms, drpg_seats, drpg_matches, drpg_stats to authenticated;

drop function if exists drpg_room_seats(text);
drop function if exists drpg_claim_seat(text, text, text);
drop function if exists drpg_release_seat(text, text);
drop function if exists drpg_beat(text, text, text);
drop function if exists drpg_apply_match(text, bigint, text, int, jsonb);
drop function if exists drpg_cleanup();

-- who is sitting where, with each seat's age measured on the database clock (so wrong local clocks cannot matter)
create function drpg_room_seats(p_code text) returns table(role text, client text, age_s double precision)
  language sql stable as $$ select role, client, extract(epoch from now() - updated_at) from drpg_seats where code = p_code $$;

-- take a seat. A0 is the host seat and creates the room; a seat whose owner has gone quiet for 35 s can be taken over.
create function drpg_claim_seat(p_code text, p_role text, p_client text) returns boolean
  language plpgsql security definer set search_path = public as $$
declare cur drpg_seats;
begin
  if auth.uid() is null or p_role !~ '^[AB][0-4]$' or p_code !~ '^[A-Z2-9]{5}$' then return false; end if;
  if p_role = 'A0' then
    insert into drpg_rooms(code, host_uid) values (p_code, auth.uid()) on conflict do nothing;
    if not exists (select 1 from drpg_rooms where code = p_code and host_uid = auth.uid()) then return false; end if;
  elsif not exists (select 1 from drpg_rooms where code = p_code) then
    return false;
  end if;
  select * into cur from drpg_seats where code = p_code and role = p_role;
  if not found then
    insert into drpg_seats(code, role, client, uid) values (p_code, p_role, p_client, auth.uid()) on conflict do nothing;
    return exists (select 1 from drpg_seats where code = p_code and role = p_role and client = p_client and uid = auth.uid());
  elsif cur.client = p_client and cur.uid = auth.uid() then
    update drpg_seats set updated_at = now() where code = p_code and role = p_role;
    return true;
  elsif p_role <> 'A0' and now() - cur.updated_at > interval '35 seconds' then
    update drpg_seats set client = p_client, uid = auth.uid(), updated_at = now() where code = p_code and role = p_role and client = cur.client;
    return exists (select 1 from drpg_seats where code = p_code and role = p_role and client = p_client and uid = auth.uid());
  end if;
  return false;
end $$;

create function drpg_release_seat(p_code text, p_role text) returns void
  language sql security definer set search_path = public as $$ delete from drpg_seats where code = p_code and role = p_role and uid = auth.uid() $$;
create function drpg_beat(p_code text, p_role text, p_client text) returns void
  language sql security definer set search_path = public as $$ update drpg_seats set updated_at = now() where code = p_code and role = p_role and client = p_client and uid = auth.uid() $$;
grant execute on function drpg_room_seats, drpg_claim_seat, drpg_release_seat, drpg_beat to authenticated;

-- records a verified match and updates every player's stats, once per match. Only the verify-match function may call it.
create function drpg_apply_match(p_code text, p_seed bigint, p_winner text, p_tick int, p_players jsonb) returns boolean
  language plpgsql security definer set search_path = public as $$
declare pl jsonb; h record; n int;
begin
  insert into drpg_matches(code, seed, winner, tick, players) values (p_code, p_seed, p_winner, p_tick, p_players) on conflict do nothing;
  get diagnostics n = row_count;
  if n = 0 then return false; end if;
  for pl in select * from jsonb_array_elements(p_players) loop
    insert into drpg_stats(user_id) values ((pl->>'uid')::uuid) on conflict do nothing;
    update drpg_stats set
      played = played + 1, wins = wins + coalesce((pl->>'win')::int, 0), kills = kills + coalesce((pl->>'kills')::int, 0),
      deaths = deaths + coalesce((pl->>'deaths')::int, 0), assists = assists + coalesce((pl->>'assists')::int, 0),
      dealt = dealt + coalesce((pl->>'dealt')::int, 0), healed = healed + coalesce((pl->>'healed')::int, 0),
      taken = taken + coalesce((pl->>'taken')::int, 0), mvps = mvps + coalesce((pl->>'mvp')::int, 0), updated_at = now()
    where user_id = (pl->>'uid')::uuid;
    for h in select key, value from jsonb_each(coalesce(pl->'heroes', '{}'::jsonb)) loop
      update drpg_stats set heroes = jsonb_set(heroes, array[h.key], jsonb_build_object(
        'played', coalesce((heroes->h.key->>'played')::int, 0) + coalesce((h.value->>'played')::int, 0),
        'wins', coalesce((heroes->h.key->>'wins')::int, 0) + coalesce((h.value->>'wins')::int, 0)), true)
      where user_id = (pl->>'uid')::uuid;
    end loop;
  end loop;
  return true;
end $$;
revoke all on function drpg_apply_match from public, anon, authenticated;
grant execute on function drpg_apply_match to service_role;

-- housekeeping: removes rooms, seats and messages older than a day (verified matches and stats are kept)
create function drpg_cleanup() returns void
  language sql security definer set search_path = public as $$
  delete from drpg_log where code in (select code from drpg_rooms where created_at < now() - interval '1 day') or created_at < now() - interval '2 days';
  delete from drpg_seats where code in (select code from drpg_rooms where created_at < now() - interval '1 day') or updated_at < now() - interval '1 day';
  delete from drpg_rooms where created_at < now() - interval '1 day';
$$;
revoke all on function drpg_cleanup from public, anon, authenticated;
