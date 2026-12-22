-- KAWN LIBRARY 0005: fixes for defects in 0001-0004. Additive; no user data is deleted.
-- Every defect below is reproduced by supabase/tests/01_workflow.sql and 02_security.sql.

-- ---------- 1. Field-protection trigger blocked the trusted server functions ----------
-- It tested auth.uid(), which is still the end user inside SECURITY DEFINER functions, so committee
-- claims/decisions raised, publishing failed, and ratings/read counts were silently reverted.
-- As SECURITY INVOKER, current_user is 'authenticated' only for direct API writes.
create or replace function protect_book_fields() returns trigger
language plpgsql security invoker set search_path = public as $$
begin
  new.updated_at := now();
  if current_user not in ('anon','authenticated') or is_admin() then return new; end if;
  new.author_id := old.author_id;
  new.is_featured := old.is_featured;
  new.is_editors_pick := old.is_editors_pick;
  new.is_book_of_week := old.is_book_of_week;
  new.read_count := old.read_count;
  new.rating_avg := old.rating_avg;
  new.rating_count := old.rating_count;
  new.published_at := old.published_at;
  if new.status is distinct from old.status then
    raise exception 'status_change_not_allowed' using errcode = '42501';
  end if;
  return new;
end $$;

-- A writer could insert a book that was already "featured" with a forged read count.
create or replace function force_draft_on_insert() returns trigger
language plpgsql security invoker set search_path = public as $$
begin
  if current_user in ('anon','authenticated') then
    new.read_count := 0; new.rating_avg := 0; new.rating_count := 0;
    if not is_admin() then
      new.status := 'draft'; new.published_at := null;
      new.is_featured := false; new.is_editors_pick := false; new.is_book_of_week := false;
    end if;
  end if;
  if new.status = 'published' and new.published_at is null then new.published_at := now(); end if;
  return new;
end $$;

create or replace function protect_profile_fields() returns trigger
language plpgsql security invoker set search_path = public as $$
begin
  if current_user in ('anon','authenticated') and not is_admin() then new.status := old.status; end if;
  new.updated_at := now();
  return new;
end $$;

-- Sign-up: accept the metadata keys sent by every app version and by Google (full_name/name/picture).
create or replace function handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
declare m jsonb := coalesce(new.raw_user_meta_data,'{}');
begin
  insert into profiles (id, display_name, avatar_url)
  values (new.id,
    left(coalesce(nullif(btrim(m->>'full_name'),''), nullif(btrim(m->>'display_name'),''), nullif(btrim(m->>'name'),''), split_part(new.email,'@',1), ''),100),
    coalesce(m->>'avatar_url', m->>'picture'))
  on conflict (id) do nothing;
  insert into user_roles (user_id, role) values (new.id, 'reader') on conflict do nothing;
  if 'writer' in (m->>'account_type', m->>'requested_role') then
    insert into user_roles (user_id, role) values (new.id, 'writer') on conflict do nothing;
  end if;
  return new;
end $$;

-- ---------- 2. FCM tokens were readable by everyone ----------
create table if not exists device_tokens (
  token text primary key check (length(token) between 20 and 4096),
  user_id uuid not null references profiles(id) on delete cascade,
  platform text not null default 'android' check (platform in ('android','ios','web')),
  updated_at timestamptz not null default now()
);
create index if not exists device_tokens_user_idx on device_tokens(user_id);
alter table device_tokens enable row level security;
revoke all on device_tokens from anon, authenticated;
insert into device_tokens(token, user_id)
  select fcm_token, id from profiles where length(fcm_token) >= 20 on conflict do nothing;

-- Column-level grants: fcm_token and account status are no longer public.
revoke select, insert, update, delete on profiles from anon, authenticated;
grant select (id, username, display_name, bio, avatar_url, cover_url, language, created_at) on profiles to anon, authenticated;
grant update (username, display_name, bio, avatar_url, cover_url, language) on profiles to authenticated;

create or replace function register_device(p_token text, p_platform text default 'android') returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'unauthorized' using errcode='42501'; end if;
  insert into device_tokens(token,user_id,platform) values (p_token, auth.uid(), p_platform)
    on conflict (token) do update set user_id = excluded.user_id, platform = excluded.platform, updated_at = now();
end $$;
create or replace function unregister_device(p_token text) returns void
language sql security definer set search_path = public as $$
  delete from device_tokens where token = p_token and user_id = auth.uid() $$;

-- ---------- 3. pgcrypto lives in "extensions" on Supabase ----------
alter function admin_create_committee_invite(text) set search_path = public, extensions;
alter function accept_committee_invite(text) set search_path = public, extensions;

-- ---------- 4. Workflow functions ----------
-- committee_decide only UPDATEd a review row nobody ever created, so the report was lost.
create index if not exists editorial_reviews_submission_idx on editorial_reviews(submission_id, reviewer_id);

create or replace function committee_claim_submission(p_submission_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare s book_submissions;
begin
  if not is_committee() then raise exception 'committee_only' using errcode='42501'; end if;
  select * into s from book_submissions where id = p_submission_id for update;
  if not found or s.status <> 'submitted' then raise exception 'not_awaiting_review'; end if;
  if s.submitted_by = auth.uid() then raise exception 'cannot_review_own_work' using errcode='42501'; end if;
  update book_submissions set status='under_review', assigned_to=auth.uid(), updated_at=now() where id=s.id;
  update books set status='under_review' where id = s.book_id;
end $$;

create or replace function committee_decide(p_submission_id uuid, p_decision review_decision, p_report text)
returns void language plpgsql security definer set search_path = public as $$
declare s book_submissions; new_status work_status; t text;
begin
  if not is_committee() then raise exception 'committee_only' using errcode='42501'; end if;
  select * into s from book_submissions where id = p_submission_id for update;
  if not found or s.status <> 'under_review' or s.assigned_to is distinct from auth.uid() then
    raise exception 'not_assigned_reviewer' using errcode='42501';
  end if;
  new_status := case p_decision when 'approve' then 'approved'::work_status
                                when 'reject' then 'rejected' else 'revision_required' end;
  update editorial_reviews set decision = p_decision, report = coalesce(p_report, report), updated_at = now()
    where submission_id = s.id and reviewer_id = auth.uid();
  if not found then
    insert into editorial_reviews(submission_id, reviewer_id, decision, report)
      values (s.id, auth.uid(), p_decision, coalesce(p_report,''));
  end if;
  update book_submissions set status = new_status, updated_at = now() where id = s.id;
  update books set status = new_status where id = s.book_id returning title into t;
  insert into notifications (user_id, type, title, body, data) values
    (s.submitted_by, 'review_'||p_decision::text, t, coalesce(p_report,''),
     jsonb_build_object('book_id', s.book_id, 'submission_id', s.id));
end $$;

create or replace function admin_set_account_status(p_user uuid, p_status account_status) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'admin_only' using errcode='42501'; end if;
  if p_user = auth.uid() then raise exception 'cannot_change_own_status'; end if;
  update profiles set status = p_status where id = p_user;
  if not found then raise exception 'user_not_found'; end if;
  if p_status <> 'active' then update committee_members set is_active=false where user_id = p_user; end if;
  insert into admin_audit_log (admin_id, action, target_type, target_id, details)
    values (auth.uid(),'set_status','user',p_user::text, jsonb_build_object('status',p_status));
end $$;

create or replace function admin_set_role(p_user uuid, p_role app_role, p_grant boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'admin_only' using errcode='42501'; end if;
  if p_user = auth.uid() and p_role = 'admin' and not p_grant then raise exception 'cannot_remove_own_admin'; end if;
  if p_grant then
    insert into user_roles (user_id, role, granted_by) values (p_user,p_role,auth.uid()) on conflict do nothing;
  else
    delete from user_roles where user_id = p_user and role = p_role;
  end if;
  if p_role = 'committee' then
    insert into committee_members(user_id,is_active) values (p_user,p_grant)
      on conflict (user_id) do update set is_active = p_grant;
  end if;
  insert into admin_audit_log (admin_id, action, target_type, target_id, details)
    values (auth.uid(),'set_role','user',p_user::text, jsonb_build_object('role',p_role,'grant',p_grant));
end $$;

-- ---------- 5. Over-permissive write paths ----------
-- Submissions/decisions go through the functions above only.
drop policy if exists submissions_insert on book_submissions;
drop policy if exists submissions_committee_update on book_submissions;
drop policy if exists reviews_ed_update on editorial_reviews;
drop policy if exists reviews_ed_write on editorial_reviews;
create policy reviews_ed_write on editorial_reviews for insert with check (
  is_committee() and reviewer_id = auth.uid() and decision is null
  and exists (select 1 from book_submissions s where s.id = submission_id and s.assigned_to = auth.uid() and s.status = 'under_review'));
create policy reviews_ed_update on editorial_reviews for update
  using (is_committee() and reviewer_id = auth.uid() and decision is null)
  with check (is_committee() and reviewer_id = auth.uid() and decision is null);

-- Recipients could rewrite a message's text; authors could un-hide moderated posts and comments.
revoke update on messages, posts, comments from anon, authenticated;
grant update (read_at) on messages to authenticated;
grant update (body, image_url, quote_book_id) on posts to authenticated;
grant update (body) on comments to authenticated;
create or replace function admin_set_hidden(p_type text, p_id uuid, p_hidden boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'admin_only' using errcode='42501'; end if;
  if p_type = 'post' then update posts set is_hidden = p_hidden where id = p_id;
  elsif p_type = 'comment' then update comments set is_hidden = p_hidden where id = p_id;
  elsif p_type = 'review' then update reviews set is_hidden = p_hidden where id = p_id;
  else raise exception 'invalid_type'; end if;
  insert into admin_audit_log(admin_id,action,target_type,target_id,details)
    values (auth.uid(),'set_hidden',p_type,p_id::text,jsonb_build_object('hidden',p_hidden));
end $$;

alter table reviews add column if not exists is_hidden boolean not null default false;
drop policy if exists reviews_read on reviews;
create policy reviews_read on reviews for select using (not is_hidden or user_id = auth.uid() or is_admin());
revoke insert, update on reviews from anon, authenticated;
grant insert (book_id, user_id, rating, body) on reviews to authenticated;
grant update (rating, body) on reviews to authenticated;
drop policy if exists reviews_update_own on reviews;
create policy reviews_update_own on reviews for update
  using (user_id = auth.uid() and is_active_user()) with check (user_id = auth.uid());

revoke insert, update on reports from anon, authenticated;
grant insert (reporter_id, target_type, target_id, reason) on reports to authenticated;
drop policy if exists reports_insert on reports;
create policy reports_insert on reports for insert with check (reporter_id = auth.uid() and is_active_user() and length(reason) between 3 and 1000);
alter table reports drop constraint if exists reports_target_type_check;
alter table reports add constraint reports_target_type_check
  check (target_type in ('post','comment','book','user','message','review'));

-- Audit rows are written by server functions/triggers only.
drop policy if exists audit_insert on admin_audit_log;

-- ---------- 6. Account deletion was impossible for anyone who had moderated or invited ----------
alter table user_roles drop constraint if exists user_roles_granted_by_fkey,
  add constraint user_roles_granted_by_fkey foreign key (granted_by) references profiles(id) on delete set null;
alter table reports drop constraint if exists reports_handled_by_fkey,
  add constraint reports_handled_by_fkey foreign key (handled_by) references profiles(id) on delete set null;
alter table invitations alter column invited_by drop not null,
  drop constraint if exists invitations_invited_by_fkey,
  add constraint invitations_invited_by_fkey foreign key (invited_by) references profiles(id) on delete set null,
  drop constraint if exists invitations_accepted_by_fkey,
  add constraint invitations_accepted_by_fkey foreign key (accepted_by) references profiles(id) on delete set null;
alter table book_submissions drop constraint if exists book_submissions_submitted_by_fkey,
  add constraint book_submissions_submitted_by_fkey foreign key (submitted_by) references profiles(id) on delete cascade,
  drop constraint if exists book_submissions_assigned_to_fkey,
  add constraint book_submissions_assigned_to_fkey foreign key (assigned_to) references profiles(id) on delete set null;
alter table editorial_reviews alter column reviewer_id drop not null,
  drop constraint if exists editorial_reviews_reviewer_id_fkey,
  add constraint editorial_reviews_reviewer_id_fkey foreign key (reviewer_id) references profiles(id) on delete set null;
alter table admin_audit_log drop constraint if exists admin_audit_log_admin_id_fkey,
  add constraint admin_audit_log_admin_id_fkey foreign key (admin_id) references profiles(id) on delete set null;

-- ---------- 7. Storage limits (any file type/size was accepted) ----------
update storage.buckets set file_size_limit = 5242880,
  allowed_mime_types = array['image/jpeg','image/png','image/webp'] where id in ('avatars','covers');
update storage.buckets set file_size_limit = 52428800,
  allowed_mime_types = array['application/pdf'] where id = 'book-files';
