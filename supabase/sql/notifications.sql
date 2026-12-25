-- Notifications on the phone (from 0.2.20): every notice of the app about a
-- problem of this player, written by them or sent by the app by itself
-- (resolved.sql), and "a new version is out". On the live project since 25/12/2026.
--
-- Who gets them: only phones whose player said yes in the app. The phone is
-- known by its random installation id, the same one of its reports.
-- Who sends them: only this database (pg_cron), with texts written here. The
-- app can only add, change or remove its own phone.
-- Needs: pg_cron, pg_net, and the Expo access token in the vault as
-- 'retrodex_expo_push' (never in this repository). Without it nothing is sent.

create table if not exists retrodex.push_devices (
  install_id uuid primary key,
  token text not null unique,
  language text not null default 'en',
  -- Minutes from UTC: nothing is sent at night.
  utc_offset integer not null default 60,
  app_version text not null,
  -- Where the app comes from: a version reaches GitHub and Google Play at different times.
  store text not null check (store in ('github', 'play', 'ios')),
  wants_reports boolean not null,
  wants_versions boolean not null,
  -- No longer read: notices that were ready before the yes are told too.
  reports_since timestamptz not null default now(),
  created_at timestamptz not null default now(),
  seen_at timestamptz not null default now()
);

create table if not exists retrodex.push_versions (
  version text not null,
  store text not null check (store in ('github', 'play')),
  note jsonb not null,
  announced_at timestamptz not null default now(),
  primary key (version, store)
);

create table if not exists retrodex.push_sends (
  id bigint generated always as identity primary key,
  install_id uuid not null,
  token text not null,
  kind text not null check (kind in ('reports', 'version')),
  version text,
  report_ids bigint[],
  message jsonb not null,
  -- queued → sending → sent (Expo took it) → delivered (Google/Apple took it), or failed
  state text not null default 'queued',
  tries integer not null default 0,
  -- The request to Expo, and the place of this message in it.
  request_id bigint,
  place integer,
  ticket text,
  error text,
  created_at timestamptz not null default now(),
  changed_at timestamptz not null default now()
);
create unique index if not exists push_sends_one_per_version
  on retrodex.push_sends (install_id, version) where kind = 'version';
create index if not exists push_sends_state on retrodex.push_sends (state, changed_at);

create table if not exists retrodex.push_receipts (
  request_id bigint primary key,
  asked_at timestamptz not null default now()
);

alter table retrodex.reports add column if not exists pushed_at timestamptz;

alter table retrodex.push_devices enable row level security;
alter table retrodex.push_versions enable row level security;
alter table retrodex.push_sends enable row level security;
alter table retrodex.push_receipts enable row level security;
revoke all on retrodex.push_devices, retrodex.push_versions, retrodex.push_sends, retrodex.push_receipts
  from public, anon, authenticated;

-- ---------- Called by the app ----------

-- Saves what this phone wants (at every start, so token, language and version
-- stay right). Both off: everything about the phone is deleted.
create or replace function public.retrodex_push_set(install_id uuid, device jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  t text := device->>'token';
  reports boolean := coalesce((device->>'reports')::boolean, false);
  versions boolean := coalesce((device->>'versions')::boolean, false);
  lang text := case when device->>'language' in ('it', 'en', 'es', 'fr') then device->>'language' else 'en' end;
  minutes integer := greatest(-720, least(840, coalesce((device->>'utc_offset')::integer, 60)));
begin
  if retrodex_push_set.install_id is null then return; end if;
  if not reports and not versions then
    delete from retrodex.push_devices d where d.install_id = retrodex_push_set.install_id;
    -- The token is in the list of the notifications sent too.
    delete from retrodex.push_sends s where s.install_id = retrodex_push_set.install_id;
    return;
  end if;
  if t is null or t !~ '^Expo(nent)?PushToken\[[A-Za-z0-9_-]{10,80}\]$'
     or coalesce(device->>'app_version', '') !~ '^\d{1,4}\.\d{1,4}\.\d{1,4}$'
     or coalesce(device->>'store', '') not in ('github', 'play', 'ios') then
    raise exception 'bad device';
  end if;
  if not exists (select 1 from retrodex.push_devices d where d.install_id = retrodex_push_set.install_id)
     and (select count(*) from retrodex.push_devices d where d.created_at > now() - interval '1 hour') >= 500 then
    return; -- someone is filling the table: try again at the next start
  end if;
  -- The app was installed again on the same phone: only the newest counts.
  delete from retrodex.push_devices d where d.token = t and d.install_id <> retrodex_push_set.install_id;
  insert into retrodex.push_devices as d
    (install_id, token, language, utc_offset, app_version, store, wants_reports, wants_versions)
  values (retrodex_push_set.install_id, t, lang, minutes, device->>'app_version', device->>'store', reports, versions)
  on conflict on constraint push_devices_pkey do update
    set token = excluded.token, language = excluded.language, utc_offset = excluded.utc_offset,
        app_version = excluded.app_version, store = excluded.store,
        wants_reports = excluded.wants_reports, wants_versions = excluded.wants_versions, seen_at = now();
end;
$$;

-- What this phone may hear about: 'report' (the player wrote one, still open),
-- 'error' (sent by the app by itself, still open, or a notice not read yet) or
-- null. The app then asks once whether the player wants the notification.
create or replace function public.retrodex_waiting(install_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case when bool_or(r.kind = 'user_report' and r.resolved_at is null) then 'report'
              when count(*) > 0 then 'error' end
    from retrodex.reports r
   where r.install_id = retrodex_waiting.install_id
     -- Sign-in and update troubles are not about a game.
     and r.kind !~ '^(cloud|updates)'
     and (r.resolved_at is null
          or (r.notified_at is null and r.resolved_note is not null and r.resolved_at > now() - interval '60 days'));
$$;

-- The same question of 0.2.20 and 0.2.21 as they were published: only reports written by the player.
create or replace function public.retrodex_has_open_report(install_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from retrodex.reports r
     where r.install_id = retrodex_has_open_report.install_id
       and r.kind = 'user_report' and r.resolved_at is null);
$$;

revoke execute on function public.retrodex_push_set(uuid, jsonb), public.retrodex_has_open_report(uuid), public.retrodex_waiting(uuid) from public;
grant execute on function public.retrodex_push_set(uuid, jsonb), public.retrodex_has_open_report(uuid), public.retrodex_waiting(uuid) to anon, authenticated;

-- ---------- For the developers ----------

create or replace function retrodex.version_number(version text)
returns integer[]
language sql
immutable
set search_path = ''
as $$ select case when version ~ '^\d{1,4}(\.\d{1,4}){2}$' then string_to_array(version, '.')::integer[] end; $$;

-- Announces a version already published, on one store at a time:
--   select retrodex.announce_version('0.2.21', 'github', '{"it":"…","en":"…","es":"…","fr":"…"}');
-- One a week at most for each store. Returns how many phones will get it.
create or replace function retrodex.announce_version(version text, store text, note jsonb)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  n integer;
begin
  if retrodex.version_number(announce_version.version) is null then raise exception 'bad version'; end if;
  if not coalesce(note ?& array['it', 'en', 'es', 'fr'], false) then
    raise exception 'note must be {"it":…,"en":…,"es":…,"fr":…}';
  end if;
  if exists (select 1 from retrodex.push_versions v
              where v.store = announce_version.store and v.announced_at > now() - interval '7 days') then
    raise exception 'a version was already announced on % in the last 7 days', announce_version.store;
  end if;
  insert into retrodex.push_versions (version, store, note)
  values (announce_version.version, announce_version.store, announce_version.note);
  select count(*) into n from retrodex.push_devices d
   where d.wants_versions and d.store = announce_version.store
     and retrodex.version_number(d.app_version) < retrodex.version_number(announce_version.version);
  return n;
end;
$$;

-- Title and text of a notification. The game's name is not in it: it can be
-- read on a locked phone and goes through Expo, Google and Apple.
-- The "error" ones are for problems the player did not write about.
create or replace function retrodex.push_text(what text, language text)
returns jsonb
language sql
immutable
set search_path = ''
as $$
  select '{
    "fixed": {
      "it": ["Problema risolto!", "Abbiamo sistemato il problema che ci avevi segnalato. Tocca per vedere cosa è cambiato."],
      "en": ["Problem fixed!", "We fixed the problem you reported. Tap to see what changed."],
      "es": ["¡Problema resuelto!", "Hemos arreglado el problema del que nos avisaste. Toca para ver qué ha cambiado."],
      "fr": ["Problème résolu !", "Nous avons corrigé le problème que tu nous avais signalé. Touche pour voir ce qui a changé."]},
    "news": {
      "it": ["Novità sulla tua segnalazione", "Abbiamo fatto una modifica per il problema che ci avevi segnalato. Tocca per leggere."],
      "en": ["News on your report", "We made a change for the problem you reported. Tap to read."],
      "es": ["Novedades sobre tu reporte", "Hemos hecho un cambio para el problema del que nos avisaste. Toca para leerlo."],
      "fr": ["Du nouveau sur ton signalement", "Nous avons fait un changement pour le problème que tu nous avais signalé. Touche pour lire."]},
    "update": {
      "it": ["Problema risolto!", "Il problema che ci avevi segnalato è risolto nella nuova versione. Tocca per aggiornare."],
      "en": ["Problem fixed!", "The problem you reported is fixed in the new version. Tap to update."],
      "es": ["¡Problema resuelto!", "El problema del que nos avisaste está resuelto en la nueva versión. Toca para actualizar."],
      "fr": ["Problème résolu !", "Le problème que tu nous avais signalé est corrigé dans la nouvelle version. Touche pour mettre à jour."]},
    "error fixed": {
      "it": ["Problema risolto!", "Abbiamo sistemato un problema che hai avuto in Retrodex. Tocca per vedere cosa è cambiato."],
      "en": ["Problem fixed!", "We fixed a problem you had in Retrodex. Tap to see what changed."],
      "es": ["¡Problema resuelto!", "Hemos arreglado un problema que tuviste en Retrodex. Toca para ver qué ha cambiado."],
      "fr": ["Problème résolu !", "Nous avons corrigé un problème que tu as eu dans Retrodex. Touche pour voir ce qui a changé."]},
    "error news": {
      "it": ["Novità da Retrodex", "Ci sono novità su un problema che hai avuto. Tocca per leggere."],
      "en": ["News from Retrodex", "There is news on a problem you had. Tap to read."],
      "es": ["Novedades de Retrodex", "Hay novedades sobre un problema que tuviste. Toca para leerlas."],
      "fr": ["Du nouveau dans Retrodex", "Il y a du nouveau sur un problème que tu as eu. Touche pour lire."]},
    "error update": {
      "it": ["Problema risolto!", "Un problema che hai avuto in Retrodex è risolto nella nuova versione. Tocca per aggiornare."],
      "en": ["Problem fixed!", "A problem you had in Retrodex is fixed in the new version. Tap to update."],
      "es": ["¡Problema resuelto!", "Un problema que tuviste en Retrodex está resuelto en la nueva versión. Toca para actualizar."],
      "fr": ["Problème résolu !", "Un problème que tu as eu dans Retrodex est corrigé dans la nouvelle version. Touche pour mettre à jour."]},
    "version": {
      "it": ["È uscita Retrodex {v}", ""],
      "en": ["Retrodex {v} is out", ""],
      "es": ["Ha salido Retrodex {v}", ""],
      "fr": ["Retrodex {v} est sortie", ""]}
  }'::jsonb -> what -> language;
$$;

-- ---------- The sender (every 5 minutes) ----------

-- "data" of an answer. Other parts of the project use pg_net too, so an answer can be anything.
create or replace function retrodex.push_data(content text, kind text)
returns jsonb
language plpgsql
immutable
set search_path = ''
as $$
declare
  data jsonb;
begin
  data := content::jsonb -> 'data';
  return case when jsonb_typeof(data) = kind then data end;
exception when others then
  return null;
end;
$$;

-- 1. Reads Expo's answers. A phone that no longer has the app is forgotten.
create or replace function retrodex.push_answers()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- Tickets: one per message, in the order they were sent.
  update retrodex.push_sends s
     set state = case when a.item->>'status' = 'ok' then 'sent' else 'failed' end,
         ticket = a.item->>'id',
         error = coalesce(a.item->'details'->>'error', a.item->>'message'),
         changed_at = now()
    from (select r.id, retrodex.push_data(r.content, 'array') as data from net._http_response r
           where r.status_code = 200 and not coalesce(r.timed_out, false)
             and r.id in (select q.request_id from retrodex.push_sends q where q.state = 'sending')) r
   cross join lateral (select r.data->s2.place as item, s2.id from retrodex.push_sends s2
                        where s2.state = 'sending' and s2.request_id = r.id) a
   where s.id = a.id and a.item is not null;

  -- Refused as a whole and surely not sent: again later, three times at most.
  update retrodex.push_sends s
     set state = case when (r.status_code = 429 or r.status_code >= 500) and s.tries < 3 then 'queued' else 'failed' end,
         error = 'HTTP ' || r.status_code, changed_at = now()
    from net._http_response r
   where s.state = 'sending' and s.request_id = r.id and r.status_code <> 200;

  -- No answer: it may have been sent, and twice is worse than never (the notice in the app remains).
  update retrodex.push_sends s
     set state = 'failed', error = 'no answer', changed_at = now()
   where s.state = 'sending' and s.changed_at < now() - interval '30 minutes';

  -- Receipts: {"data": {"<ticket>": {"status": …}}}
  update retrodex.push_sends s
     set state = case when x.value->>'status' = 'ok' then 'delivered' else 'failed' end,
         error = coalesce(x.value->'details'->>'error', x.value->>'message'), changed_at = now()
    from retrodex.push_receipts p
    join net._http_response r on r.id = p.request_id and r.status_code = 200
   cross join lateral jsonb_each(coalesce(retrodex.push_data(r.content, 'object'), '{}')) x
   where s.state = 'sent' and s.ticket = x.key;
  delete from retrodex.push_receipts p
   where p.asked_at < now() - interval '1 hour'
      or exists (select 1 from net._http_response r where r.id = p.request_id);

  delete from retrodex.push_devices d
   using retrodex.push_sends s
   where s.token = d.token and s.state = 'failed' and s.error = 'DeviceNotRegistered' and s.changed_at > d.seen_at;
end;
$$;

-- 2. Puts in the queue what is new. One notification for all the problems of a phone.
create or replace function retrodex.push_queue()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  with due as (
    select d.install_id, d.token, d.language, array_agg(r.id order by r.id) as ids,
           case when bool_or(r.kind = 'user_report') then '' else 'error ' end ||
           case
             when bool_or(r.resolved_note->>'partial' = 'true') then 'news'
             when bool_or(retrodex.version_number(r.fixed_in_version) > retrodex.version_number(d.app_version)) then 'update'
             else 'fixed'
           end as what
      from retrodex.push_devices d
      join retrodex.reports r on r.install_id = d.install_id
     where d.wants_reports
       and extract(hour from (now() at time zone 'utc') + d.utc_offset * interval '1 minute') between 9 and 20
       -- What the app itself would show (retrodex_resolved). Closed without a note: nobody is told.
       and r.resolved_note is not null
       and r.notified_at is null and r.pushed_at is null
       and r.resolved_at > now() - interval '60 days'
       -- Ten minutes to correct a note, or to close a report without telling anyone.
       and r.resolved_at < now() - interval '10 minutes'
     group by d.install_id, d.token, d.language
  ), marked as (
    update retrodex.reports r set pushed_at = now() from due where r.id = any (due.ids)
  )
  insert into retrodex.push_sends (install_id, token, kind, report_ids, message)
  select due.install_id, due.token, 'reports', due.ids,
         jsonb_build_object('to', due.token, 'title', t.x->>0, 'body', t.x->>1, 'channelId', 'reports',
                            'tag', 'reports', 'sound', 'default', 'ttl', 259200,
                            'data', jsonb_build_object('open', 'reports'))
    from due cross join lateral (select retrodex.push_text(due.what, due.language) as x) t;

  insert into retrodex.push_sends (install_id, token, kind, version, message)
  select d.install_id, d.token, 'version', v.version,
         jsonb_build_object('to', d.token,
                            'title', replace(retrodex.push_text('version', d.language)->>0, '{v}', v.version),
                            'body', v.note->>d.language, 'channelId', 'versions',
                            'tag', 'version', 'ttl', 259200, 'data', jsonb_build_object('open', 'version'))
    from retrodex.push_versions v
    join retrodex.push_devices d on d.store = v.store and d.wants_versions
   where v.announced_at > now() - interval '3 days'
     and retrodex.version_number(d.app_version) < retrodex.version_number(v.version)
     and extract(hour from (now() at time zone 'utc') + d.utc_offset * interval '1 minute') between 9 and 20
  on conflict do nothing;
end;
$$;

-- 3. Sends the queue, at most 100 messages for each request (Expo's limit).
create or replace function retrodex.push_send()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  key text;
  h jsonb;
  batch bigint[];
  tickets jsonb;
  request bigint;
begin
  select s.decrypted_secret into key from vault.decrypted_secrets s where s.name = 'retrodex_expo_push';
  if key is null then return; end if;
  h := jsonb_build_object('Content-Type', 'application/json', 'Accept', 'application/json', 'Authorization', 'Bearer ' || key);

  -- The player read the notice, or turned notifications off, while it was waiting.
  delete from retrodex.push_sends s
   where s.state = 'queued'
     and (not exists (select 1 from retrodex.push_devices d where d.install_id = s.install_id and d.token = s.token
                        and case s.kind when 'reports' then d.wants_reports else d.wants_versions end)
          or (s.kind = 'reports' and not exists (select 1 from retrodex.reports r
                where r.id = any (s.report_ids) and r.notified_at is null)));

  for i in 1..10 loop
    select array_agg(q.id order by q.id) into batch
      from (select s.id from retrodex.push_sends s where s.state = 'queued' order by s.id limit 100) q;
    exit when batch is null;
    select net.http_post(url := 'https://exp.host/--/api/v2/push/send', headers := h, timeout_milliseconds := 20000,
                         body := (select jsonb_agg(s.message order by s.id) from retrodex.push_sends s where s.id = any (batch)))
      into request;
    update retrodex.push_sends s
       set state = 'sending', tries = s.tries + 1, request_id = request,
           place = array_position(batch, s.id) - 1, changed_at = now()
     where s.id = any (batch);
  end loop;

  -- What happened to the ones sent 15 minutes ago (Expo keeps it for a day).
  if not exists (select 1 from retrodex.push_receipts) then
    select jsonb_agg(q.ticket) into tickets
      from (select s.ticket from retrodex.push_sends s
             where s.state = 'sent' and s.ticket is not null
               and s.changed_at between now() - interval '1 day' and now() - interval '15 minutes'
             order by s.id limit 1000) q;
    if tickets is not null then
      insert into retrodex.push_receipts (request_id)
      select net.http_post(url := 'https://exp.host/--/api/v2/push/getReceipts', headers := h,
                           timeout_milliseconds := 20000, body := jsonb_build_object('ids', tickets));
    end if;
  end if;
end;
$$;

create or replace function retrodex.push_tick()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not pg_try_advisory_xact_lock(hashtext('retrodex.push_tick')) then return; end if;
  perform retrodex.push_answers();
  perform retrodex.push_queue();
  perform retrodex.push_send();
  -- Nothing is kept longer than it is useful.
  delete from retrodex.push_sends s where s.created_at < now() - interval '30 days';
  delete from retrodex.push_devices d where d.seen_at < now() - interval '180 days';
end;
$$;

revoke execute on function
  retrodex.version_number(text), retrodex.announce_version(text, text, jsonb), retrodex.push_text(text, text),
  retrodex.push_data(text, text), retrodex.push_answers(), retrodex.push_queue(), retrodex.push_send(), retrodex.push_tick()
  from public, anon, authenticated;

-- Turned on last, after a test on a real phone:
--   select cron.schedule('retrodex-push', '*/5 * * * *', 'select retrodex.push_tick()');
