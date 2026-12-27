-- How smooth the games are on the players' phones (src/lib/speed-report.ts).
-- To apply on the gram-the-gap project before an app that sends it is published.
-- Only sums: one row for each day, game, phone model and app version. A session
-- is added to its row and is not kept, and nothing tells whose it was.
create table if not exists retrodex.speed (
  day date not null default (now() at time zone 'utc')::date,
  game text not null,
  device text not null,
  app_version text not null,
  sessions integer not null default 0,
  -- Sessions under 30 frames per second.
  slow_sessions integer not null default 0,
  -- Frames per second that the game asks for.
  target integer not null default 0,
  frames bigint not null default 0,
  seconds double precision not null default 0,
  walk_frames bigint not null default 0,
  walk_seconds double precision not null default 0,
  battle_frames bigint not null default 0,
  battle_seconds double precision not null default 0,
  -- Frames that came late (a jerk), and pictures that stood still for a quarter of a second or more.
  late bigint not null default 0,
  stalls bigint not null default 0,
  primary key (day, game, device, app_version)
);
alter table retrodex.speed enable row level security;
revoke all on retrodex.speed from anon, authenticated;

create or replace function public.retrodex_speed(speed jsonb)
returns void language plpgsql security definer set search_path to '' as $$
declare
  v_game text := left(btrim(regexp_replace(speed->>'game', '[[:cntrl:]]', '', 'g')), 120);
  v_device text := left(btrim(regexp_replace(speed->>'device', '[[:cntrl:]]', '', 'g')), 80);
  v_version text := speed->>'app_version';
  v_today date := (now() at time zone 'utc')::date;
  n jsonb := '{}';
  k text;
begin
  if speed is null or jsonb_typeof(speed) <> 'object' or octet_length(speed::text) > 2000
     or coalesce(v_game, '') = '' or coalesce(v_device, '') = '' or coalesce(v_version, '') !~ '^\d{1,3}(\.\d{1,4}){1,3}$' then
    raise exception 'invalid speed';
  end if;
  foreach k in array array['target', 'frames', 'seconds', 'walk_frames', 'walk_seconds', 'battle_frames', 'battle_seconds', 'late', 'stalls'] loop
    if jsonb_typeof(speed->k) is distinct from 'number' or (speed->>k)::numeric not between 0 and 10000000 then
      raise exception 'invalid speed';
    end if;
  end loop;
  -- What no phone can do: a session of a day, more frames than its screen shows,
  -- parts larger than the whole.
  if (speed->>'seconds')::numeric not between 60 and 86400
     or (speed->>'target')::numeric not between 10 and 240
     or (speed->>'frames')::numeric > (speed->>'seconds')::numeric * 250
     or (speed->>'walk_frames')::numeric + (speed->>'battle_frames')::numeric > (speed->>'frames')::numeric
     or (speed->>'walk_seconds')::numeric + (speed->>'battle_seconds')::numeric > (speed->>'seconds')::numeric + 1
     or (speed->>'late')::numeric + (speed->>'stalls')::numeric > (speed->>'frames')::numeric then
    raise exception 'invalid speed';
  end if;
  -- The database is small and shared: at most 2000 new rows a day and 30 MB.
  -- Sessions of a row that is there already only change its sums.
  if not exists (select 1 from retrodex.speed s where s.day = v_today and s.game = v_game
                   and s.device = v_device and s.app_version = v_version)
     and (pg_catalog.pg_total_relation_size('retrodex.speed'::regclass) > 30 * 1024 * 1024
          or (select count(*) from retrodex.speed s where s.day = v_today) >= 2000) then
    return;
  end if;
  insert into retrodex.speed as s (day, game, device, app_version, sessions, slow_sessions, target,
    frames, seconds, walk_frames, walk_seconds, battle_frames, battle_seconds, late, stalls)
  values (v_today, v_game, v_device, v_version, 1,
    case when (speed->>'frames')::numeric < 30 * (speed->>'seconds')::numeric then 1 else 0 end,
    (speed->>'target')::numeric::integer,
    (speed->>'frames')::numeric::bigint, (speed->>'seconds')::numeric,
    (speed->>'walk_frames')::numeric::bigint, (speed->>'walk_seconds')::numeric,
    (speed->>'battle_frames')::numeric::bigint, (speed->>'battle_seconds')::numeric,
    (speed->>'late')::numeric::bigint, (speed->>'stalls')::numeric::bigint)
  on conflict on constraint speed_pkey do update set
    sessions = s.sessions + 1,
    slow_sessions = s.slow_sessions + excluded.slow_sessions,
    target = greatest(s.target, excluded.target),
    frames = s.frames + excluded.frames,
    seconds = s.seconds + excluded.seconds,
    walk_frames = s.walk_frames + excluded.walk_frames,
    walk_seconds = s.walk_seconds + excluded.walk_seconds,
    battle_frames = s.battle_frames + excluded.battle_frames,
    battle_seconds = s.battle_seconds + excluded.battle_seconds,
    late = s.late + excluded.late,
    stalls = s.stalls + excluded.stalls;
end;
$$;
revoke execute on function public.retrodex_speed(jsonb) from public;
grant execute on function public.retrodex_speed(jsonb) to anon, authenticated;

-- Kept for 90 days, like the error reports.
select cron.schedule('retrodex-speed-cleanup', '27 3 * * *',
  $$delete from retrodex.speed where day < (now() at time zone 'utc')::date - 90$$);
