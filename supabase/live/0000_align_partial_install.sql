-- Bridges a database where only 0001 (plus an early "profiles" table) was applied to the state 0002 expects.
-- Found on the production project on 2026-12-22: 22 tables had RLS disabled and no permission helpers existed.
-- Run once, then 0002 -> 0006. Keeps every row and every existing column (profiles.role, preferred_language).

-- Snapshot first, in a schema the API does not expose.
create schema if not exists kawn_backup;
revoke all on schema kawn_backup from public, anon, authenticated;
do $$ declare t record; begin
  for t in select relname from pg_class where relnamespace='public'::regnamespace and relkind='r' loop
    execute format('create table kawn_backup.%I as table public.%I', t.relname||'_pre0002', t.relname);
  end loop;
end $$;
create table kawn_backup.definitions_pre0002 as
  select 'function' kind, p.proname::text as name, pg_get_functiondef(p.oid) as def from pg_proc p
    where p.pronamespace='public'::regnamespace and p.prokind='f' and not exists (select 1 from pg_depend d where d.objid=p.oid and d.deptype='e')
  union all select 'trigger', tgname::text, pg_get_triggerdef(oid) from pg_trigger where not tgisinternal and tgrelid in ('auth.users'::regclass)
  union all select 'policy', tablename||'.'||policyname, coalesce(cmd,'')||' using '||coalesce(qual,'')||' check '||coalesce(with_check,'') from pg_policies where schemaname='public';

alter table profiles
  add column if not exists username text unique check (username ~ '^[a-zA-Z0-9_]{3,30}$'),
  add column if not exists avatar_url text,
  add column if not exists cover_url text,
  add column if not exists language text not null default 'ar' check (language in ('ar','fr','en')),
  add column if not exists status account_status not null default 'active',
  add column if not exists fcm_token text;
update profiles set language = preferred_language where preferred_language in ('ar','fr','en');

drop policy if exists profiles_update_own on profiles;
drop policy if exists profiles_select_own on profiles;
drop trigger if exists on_auth_user_created_kawn on auth.users;

insert into profiles(id, display_name) select id, split_part(coalesce(email,''),'@',1) from auth.users on conflict do nothing;
insert into user_roles(user_id, role) select id, 'reader' from profiles on conflict do nothing;
insert into user_roles(user_id, role) select id, 'writer' from profiles where role = 'writer' on conflict do nothing;
