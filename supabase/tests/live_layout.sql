-- Reproduces the early "profiles" table found in production.
alter table profiles drop column username, drop column avatar_url, drop column cover_url, drop column language, drop column status, drop column fcm_token,
  add column role text not null default 'reader', add column preferred_language text not null default 'ar';
create or replace function handle_new_user() returns trigger language plpgsql security definer set search_path=public as $$ begin
  insert into profiles(id,display_name,role) values (new.id,coalesce(new.raw_user_meta_data->>'display_name',''),'reader'); return new; end $$;
create trigger on_auth_user_created_kawn after insert on auth.users for each row execute function handle_new_user();
alter table profiles enable row level security;
create policy profiles_update_own on profiles for update using (id = auth.uid());
create policy profiles_select_own on profiles for select using (id = auth.uid());
insert into auth.users(email,raw_user_meta_data) values ('old1@t','{"display_name":"قديم"}'),('old2@t','{}');
update profiles set preferred_language='fr', role='writer' where display_name='قديم';
