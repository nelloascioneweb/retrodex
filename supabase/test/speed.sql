-- Tests of supabase/sql/speed.sql on an empty local database, with a stand-in
-- for what Supabase provides:
--   createdb speed_test && psql -d speed_test -v ON_ERROR_STOP=1 -f supabase/test/speed.sql
\set QUIET on
do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated; end if;
end $$;
create schema retrodex; create schema cron;
create table cron.job (jobname text primary key, schedule text, command text);
create function cron.schedule(text, text, text) returns void language sql as
  $$ insert into cron.job values ($1, $2, $3) on conflict (jobname) do update set command = excluded.command $$;
\ir ../sql/speed.sql
\ir ../sql/speed.sql

create function pg_temp.is(what text, got anyelement, want anyelement) returns void language plpgsql as $$
begin if got is distinct from want then raise exception '%: got %, want %', what, got, want; end if; raise notice 'ok %', what; end $$;
create function pg_temp.play(extra jsonb default '{}') returns void language sql as $$
  select public.retrodex_speed('{"game":"Opalo","device":"OPPO CPH2659","app_version":"0.2.23","target":40,"frames":4000,"seconds":100.0,
    "walk_frames":2000,"walk_seconds":50.0,"battle_frames":400,"battle_seconds":20.0,"late":7,"stalls":2}'::jsonb || extra) $$;
create function pg_temp.refused(extra jsonb) returns boolean language plpgsql as $$
begin perform pg_temp.play(extra); return false; exception when raise_exception then return true; end $$;

set role anon;
do $$ begin
  perform public.retrodex_speed('{"game":"Opalo","device":"OPPO CPH2659","app_version":"0.2.23","target":40,"frames":4000,"seconds":100.0,
    "walk_frames":2000,"walk_seconds":50.0,"battle_frames":400,"battle_seconds":20.0,"late":7,"stalls":2}');
  begin perform 1 from retrodex.speed; raise exception 'the app can read the table';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.play('{"frames":2500}');
select pg_temp.is('two sessions, one row', (select count(*) from retrodex.speed), 1::bigint);
select pg_temp.is('sums', (select array[sessions, slow_sessions, frames, seconds, walk_frames, battle_frames, late, stalls]::numeric[] from retrodex.speed),
  array[2, 1, 6500, 200, 4000, 800, 14, 4]::numeric[]);
select pg_temp.play('{"device":"iPhone13,3"}');
select pg_temp.is('another phone, another row', (select count(*) from retrodex.speed), 2::bigint);
select pg_temp.is('refused: ' || x::text, pg_temp.refused(x), true) from unnest(array[
  '{"seconds":10}', '{"seconds":1e9}', '{"frames":1000000}', '{"frames":"4000"}', '{"frames":null}', '{"late":-1}', '{"target":0}',
  '{"battle_frames":3000}', '{"walk_seconds":90}', '{"game":""}', '{"game":null}', '{"device":"  "}', '{"app_version":"x; drop"}', '{"app_version":null}',
  '{"stalls":[1]}']::jsonb[]) x;
select pg_temp.is('refused: too long', pg_temp.refused(jsonb_build_object('note', repeat('x', 3000))), true);
select pg_temp.is('no other key is stored', (select count(*) from information_schema.columns where table_schema = 'retrodex' and table_name = 'speed'), 15::bigint);
insert into retrodex.speed (game, device, app_version) select 'g' || n, 'd', '1.0' from generate_series(1, 2000) n;
select pg_temp.play('{"game":"One too many"}');
select pg_temp.is('no new rows past the limit', (select count(*) from retrodex.speed where game = 'One too many'), 0::bigint);
select pg_temp.play();
select pg_temp.is('the rows that are there go on', (select sessions from retrodex.speed where game = 'Opalo' and device like 'OPPO%'), 3);
insert into retrodex.speed (day, game, device, app_version) values (current_date - 100, 'old', 'd', '1.0');
do $$ begin execute (select command from cron.job where jobname = 'retrodex-speed-cleanup'); end $$;
select pg_temp.is('old days go', (select count(*) from retrodex.speed where game = 'old'), 0::bigint);
