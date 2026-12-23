-- "Problem fixed" notices (thread "Avvisare gli utenti dei problemi risolti").
-- When a report is marked as resolved, the phone that sent it shows a notice
-- the next time Retrodex opens. The phone only asks with its random
-- installation id (the same one it already sends with reports).

alter table retrodex.reports
  add column if not exists resolved_at timestamptz,
  -- Short description of the fix in the app's languages: {"it":"…","en":"…","es":"…","fr":"…"}
  add column if not exists resolved_note jsonb,
  -- Set when the fix needs a new app version (APK/Play/TestFlight), e.g. '0.2.17'.
  -- Empty: the fix is an over-the-air update.
  add column if not exists fixed_in_version text,
  -- When the phone showed the notice (so it is shown once).
  add column if not exists notified_at timestamptz;

create index if not exists reports_resolved_install
  on retrodex.reports (install_id) where resolved_at is not null and notified_at is null;

-- For the developers (service role / SQL editor only): marks a report and
-- every other unresolved report with the same error (same dedupe_key, so
-- also from other phones) as resolved. Reports written by the player
-- (kind user_report) all share one dedupe_key, so only that one is marked. Returns how many rows changed.
--   select retrodex.resolve(35, '{"it":"…","en":"…","es":"…","fr":"…"}');
--   select retrodex.resolve(35, '{"it":"…",…}', '0.2.17');  -- needs a new APK
create or replace function retrodex.resolve(report_id bigint, note jsonb, fixed_in text default null)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  k text;
  kd text;
  n integer;
begin
  if note is null or jsonb_typeof(note) <> 'object' then
    raise exception 'note must be {"it":…,"en":…,"es":…,"fr":…}';
  end if;
  select r.dedupe_key, r.kind into k, kd from retrodex.reports r where r.id = report_id;
  if not found then
    raise exception 'report % not found', report_id;
  end if;
  -- Reports written by the player all share one dedupe_key: only this one.
  if kd = 'user_report' then
    k := null;
  end if;
  update retrodex.reports r
     set resolved_at = now(), resolved_note = note, fixed_in_version = nullif(fixed_in, '')
   where r.resolved_at is null
     and (r.id = report_id or (k is not null and r.dedupe_key = k));
  get diagnostics n = row_count;
  return n;
end;
$$;
revoke execute on function retrodex.resolve(bigint, jsonb, text) from public, anon, authenticated;

-- Called by the app: the resolved reports of this installation not shown yet
-- (last 60 days, at most 20). A note with "partial": true is news on the
-- report, not a fix (e.g. a closing we could not reproduce): only apps that
-- say so with news (from 23/12) get it, older ones would call it "fixed".
--   select retrodex.resolve(96, '{"partial":true,"it":"…","en":"…","es":"…","fr":"…"}');
drop function if exists public.retrodex_resolved(uuid);
create or replace function public.retrodex_resolved(install_id uuid, news boolean default false)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(x order by x.resolved_at), '[]'::jsonb)
  from (
    select r.id, r.game_title, r.game_folder, r.resolved_note as note,
           r.fixed_in_version as fixed_in, r.resolved_at, r.kind
      from retrodex.reports r
     where r.install_id = retrodex_resolved.install_id
       and r.resolved_at > now() - interval '60 days'
       and r.notified_at is null
       and (retrodex_resolved.news or coalesce(r.resolved_note->>'partial', '') <> 'true')
     order by r.resolved_at desc
     limit 20
  ) x;
$$;

-- Called by the app once the notice was closed.
create or replace function public.retrodex_resolved_seen(install_id uuid, ids bigint[])
returns void
language sql
security definer
set search_path = ''
as $$
  update retrodex.reports r
     set notified_at = now()
   where r.install_id = retrodex_resolved_seen.install_id
     and r.id = any (retrodex_resolved_seen.ids)
     and r.resolved_at is not null
     and r.notified_at is null;
$$;

revoke execute on function public.retrodex_resolved(uuid, boolean), public.retrodex_resolved_seen(uuid, bigint[]) from public;
grant execute on function public.retrodex_resolved(uuid, boolean), public.retrodex_resolved_seen(uuid, bigint[]) to anon, authenticated;
