-- Tests of supabase/sql/notifications.sql on an empty local database, with
-- stand-ins for what Supabase provides:
--   createdb push_test && psql -d push_test -v ON_ERROR_STOP=1 -f supabase/test/notifications.sql
\set QUIET on
do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated; end if;
end $$;
create schema retrodex; create schema net; create schema vault;
create table retrodex.reports (id bigint generated always as identity primary key, received_at timestamptz default now(),
  install_id uuid, kind text, dedupe_key text, game_title text, game_folder text);
create table net._http_response (id bigint, status_code integer, content text, timed_out boolean);
create table net.calls (id bigint generated always as identity, url text, body jsonb, headers jsonb);
create function net.http_post(url text, body jsonb, params jsonb default '{}', headers jsonb default '{}', timeout_milliseconds integer default 1000)
  returns bigint language sql as $$ insert into net.calls (url, body, headers) values (url, body, headers) returning id $$;
create table vault.decrypted_secrets (name text, decrypted_secret text);
\ir ../sql/resolved.sql
\ir ../sql/notifications.sql
\ir ../sql/notifications.sql

create function pg_temp.is(what text, got anyelement, want anyelement) returns void language plpgsql as $$
begin if got is distinct from want then raise exception '%: got %, want %', what, got, want; end if; raise notice 'ok %', what; end $$;
-- Offset that makes it noon (or 3 at night) on this phone now.
create function pg_temp.at(h integer) returns integer language sql as
  $$ select ((h - extract(hour from now() at time zone 'utc')::integer + 36) % 24 - 12) * 60 $$;
create function pg_temp.phone(n integer, extra jsonb default '{}') returns void language sql as $$
  select public.retrodex_push_set(('00000000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid,
    jsonb_build_object('token', 'ExponentPushToken[phone-number-' || n || ']', 'language', 'it', 'utc_offset', pg_temp.at(12),
      'app_version', '0.2.20', 'store', 'github', 'reports', true, 'versions', true) || extra) $$;
create function pg_temp.id(n integer) returns uuid language sql as $$ select ('00000000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid $$;
create function pg_temp.report(n integer, k text default 'user_report') returns bigint language sql as
  $$ insert into retrodex.reports (install_id, kind, dedupe_key) values (pg_temp.id(n), k, k) returning id $$;
create function pg_temp.later() returns void language sql as $$
  update retrodex.reports set resolved_at = resolved_at - interval '11 minutes' where resolved_at > now() - interval '10 minutes' $$;

-- 1 fixed, 2 night, 3 said no, 4 automatic error, 5 partial news, 6 needs a new version, 7 notice already read
select pg_temp.phone(1), pg_temp.phone(2, jsonb_build_object('utc_offset', pg_temp.at(3))), pg_temp.phone(3, '{"reports":false}'),
  pg_temp.phone(4), pg_temp.phone(5, '{"language":"fr"}'), pg_temp.phone(6), pg_temp.phone(7, '{"language":"xx"}') \g /dev/null
select pg_temp.report(1), pg_temp.report(1), pg_temp.report(2), pg_temp.report(3), pg_temp.report(4, 'ruby'),
  pg_temp.report(5), pg_temp.report(6), pg_temp.report(7) \g /dev/null
select pg_temp.is('open report', public.retrodex_has_open_report(pg_temp.id(1)), true);
select pg_temp.is('no open report', public.retrodex_has_open_report(pg_temp.id(4)), false);
select pg_temp.report(30, 'cloud.signIn'), pg_temp.report(30, 'updates.apk') \g /dev/null
select pg_temp.is('waits for a report', public.retrodex_waiting(pg_temp.id(1)), 'report');
select pg_temp.is('waits for an error', public.retrodex_waiting(pg_temp.id(4)), 'error');
select pg_temp.is('sign-in and updates are not a game', public.retrodex_waiting(pg_temp.id(30)), null::text);
delete from retrodex.reports where install_id = pg_temp.id(30);
select retrodex.resolve(id, case when install_id = pg_temp.id(5) then '{"partial":true,"it":"x"}' else '{"it":"x"}' end::jsonb,
  case when install_id = pg_temp.id(6) then '0.2.21' end) from retrodex.reports \g /dev/null
select pg_temp.is('waits for a notice not read', public.retrodex_waiting(pg_temp.id(1)), 'error');
update retrodex.reports set notified_at = now() where install_id = pg_temp.id(7);
select pg_temp.is('nothing after the notice', public.retrodex_waiting(pg_temp.id(7)), null::text);
insert into vault.decrypted_secrets values ('retrodex_expo_push', 'secret');

select retrodex.push_tick() \g /dev/null
select pg_temp.is('ten minutes to change your mind', (select count(*) from net.calls), 0::bigint);
select pg_temp.later() \g /dev/null
select retrodex.push_tick() \g /dev/null
select pg_temp.is('one request', (select count(*) from net.calls), 1::bigint);
select pg_temp.is('four phones, two problems in one', (select jsonb_array_length(body) from net.calls), 4);
select pg_temp.is('texts', (select string_agg(x->>'title', '|' order by x->>'to') from net.calls, jsonb_array_elements(body) x),
  'Problema risolto!|Problema risolto!|Du nouveau sur ton signalement|Problema risolto!');
select pg_temp.is('an error nobody wrote about', (select body->1->>'body' like '%un problema che hai avuto%' from net.calls), true);
select pg_temp.is('asks to update', (select body->3->>'body' like '%nuova versione%' from net.calls), true);
select retrodex.push_tick() \g /dev/null
select pg_temp.is('never twice', (select count(*) from net.calls), 1::bigint);

insert into net._http_response values (99, 200, '<html>another function', false);
-- Expo answers: 5 no longer has the app.
insert into net._http_response values (1, 200, '{"data":[{"status":"ok","id":"t1"},{"status":"ok","id":"t4"},{"status":"error","message":"gone","details":{"error":"DeviceNotRegistered"}},{"status":"ok","id":"t6"}]}', false);
update retrodex.push_devices set seen_at = seen_at - interval '1 hour';
select retrodex.push_tick() \g /dev/null
select pg_temp.is('sent', (select string_agg(state, ',' order by install_id) from retrodex.push_sends), 'sent,sent,failed,sent');
select pg_temp.is('phone without the app forgotten', (select count(*) from retrodex.push_devices where install_id = pg_temp.id(5)), 0::bigint);
update retrodex.push_sends set changed_at = now() - interval '20 minutes' where state = 'sent';
select retrodex.push_tick() \g /dev/null
select pg_temp.is('asks for receipts', (select body from net.calls where id = 2), '{"ids":["t1","t4","t6"]}'::jsonb);
insert into net._http_response values (2, 200, '{"data":{"t1":{"status":"ok"},"t4":{"status":"ok"},"t6":{"status":"ok"}}}', false);
select retrodex.push_tick() \g /dev/null
select pg_temp.is('delivered', (select count(*) from retrodex.push_sends where state = 'delivered'), 3::bigint);

-- Morning for phone 2, but Expo is down: again, then the player reads the notice.
update retrodex.push_devices set utc_offset = pg_temp.at(12) where install_id = pg_temp.id(2);
select retrodex.push_tick() \g /dev/null
select pg_temp.is('sent in the morning', (select count(*) from net.calls), 3::bigint);
insert into net._http_response values (3, 503, 'down', false);
select retrodex.push_tick() \g /dev/null
select pg_temp.is('tried again', (select tries from retrodex.push_sends where install_id = pg_temp.id(2)), 2);
insert into net._http_response values (4, 503, 'down', false);
update retrodex.reports set notified_at = now() where install_id = pg_temp.id(2);
select retrodex.push_tick() \g /dev/null
select pg_temp.is('not sent once read', (select count(*) from net.calls), 4::bigint);

-- Ready before the yes: told all the same. Closed without a note: never.
select pg_temp.report(13, 'import'), pg_temp.report(14, 'ruby') \g /dev/null
update retrodex.reports set resolved_at = now() - interval '9 days', resolved_note = case when install_id = pg_temp.id(13) then '{"partial":true,"it":"x"}'::jsonb end
  where install_id in (pg_temp.id(13), pg_temp.id(14));
select pg_temp.phone(13, '{"versions":false}'), pg_temp.phone(14, '{"versions":false}') \g /dev/null
select retrodex.push_tick() \g /dev/null
select pg_temp.is('ready before the yes', (select string_agg((x->>'title') || (x->>'to'), '|') from net.calls, jsonb_array_elements(body) x where id = 5),
  'Novità da RetrodexExponentPushToken[phone-number-13]');

-- A new version: only older apps of that store that want it, once.
select pg_temp.phone(8, '{"store":"play"}'), pg_temp.phone(9, '{"app_version":"0.2.21"}'), pg_temp.phone(10, '{"versions":false}'),
  pg_temp.phone(11, '{"app_version":"0.2.9"}') \g /dev/null
select pg_temp.is('phones told', retrodex.announce_version('0.2.21', 'github', '{"it":"a","en":"b","es":"c","fr":"d"}'), 7);
select retrodex.push_tick(), retrodex.push_tick() \g /dev/null
select pg_temp.is('version sent once', (select jsonb_array_length(body) from net.calls where id = 6), 7);
select pg_temp.is('no second request', (select count(*) from net.calls), 6::bigint);
do $$ begin perform retrodex.announce_version('0.2.22', 'github', '{"it":"a","en":"b","es":"c","fr":"d"}');
  raise exception 'announced twice'; exception when others then
  if sqlerrm not like '%last 7 days%' then raise; end if; raise notice 'ok one a week'; end $$;

-- The app can only touch its own phone.
do $$ begin perform pg_temp.phone(12, '{"token":"https://evil"}'); raise exception 'accepted';
  exception when others then if sqlerrm <> 'bad device' then raise; end if; raise notice 'ok bad token'; end $$;
select pg_temp.phone(1, '{"reports":false,"versions":false}') \g /dev/null
select pg_temp.is('turned off: deleted', (select count(*) from retrodex.push_devices where install_id = pg_temp.id(1)), 0::bigint);
select pg_temp.is('turned off: nothing left in the list sent', (select count(*) from retrodex.push_sends where install_id = pg_temp.id(1)), 0::bigint);
select pg_temp.phone(20, '{"token":"ExponentPushToken[phone-number-3]"}') \g /dev/null
select pg_temp.is('installed again', (select count(*) from retrodex.push_devices where install_id = pg_temp.id(3)), 0::bigint);
grant usage on schema retrodex to anon;
set role anon;
do $$ declare q text; begin
  foreach q in array array['select * from retrodex.push_devices', 'select * from retrodex.push_sends', 'select retrodex.push_tick()',
    $q$select retrodex.announce_version('9.9.9','github','{}')$q$, $q$insert into retrodex.push_versions values ('9.9.9','github','{}')$q$] loop
    begin execute q; raise exception 'allowed: %', q; exception when insufficient_privilege then raise notice 'ok refused: %', q; end;
  end loop; end $$;
