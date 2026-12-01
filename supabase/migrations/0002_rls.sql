-- KAWN LIBRARY — المرحلة 1: الدوال المساعدة + سياسات RLS + المحفزات

-- ========== دوال الصلاحيات (security definer لتفادي التكرار اللانهائي في RLS) ==========
create or replace function has_role(r app_role) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from user_roles ur join profiles p on p.id = ur.user_id
    where ur.user_id = auth.uid() and ur.role = r and p.status = 'active'
  );
$$;

create or replace function is_admin() returns boolean
language sql stable security definer set search_path = public as $$ select has_role('admin') $$;

create or replace function is_committee() returns boolean
language sql stable security definer set search_path = public as $$
  select has_role('committee') and exists (
    select 1 from committee_members cm where cm.user_id = auth.uid() and cm.is_active)
$$;

create or replace function is_active_user() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles where id = auth.uid() and status = 'active')
$$;

create or replace function is_blocked_between(a uuid, b uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from blocks
    where (blocker_id = a and blocked_id = b) or (blocker_id = b and blocked_id = a))
$$;

-- ========== إنشاء الملف الشخصي تلقائياً عند التسجيل ==========
-- الدور الافتراضي reader. المستخدم لا يختار 'committee' أو 'admin' أبداً.
create or replace function handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
declare chosen text := coalesce(new.raw_user_meta_data->>'account_type','reader');
begin
  insert into profiles (id, display_name, avatar_url)
  values (new.id,
          coalesce(new.raw_user_meta_data->>'full_name', split_part(new.email,'@',1)),
          new.raw_user_meta_data->>'avatar_url');
  insert into user_roles (user_id, role) values (new.id, 'reader');
  if chosen = 'writer' then
    insert into user_roles (user_id, role) values (new.id, 'writer');
  end if;
  return new;
end $$;

create trigger on_auth_user_created after insert on auth.users
  for each row execute function handle_new_user();

-- ========== حماية الحقول الحساسة ==========
create or replace function protect_profile_fields() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() and auth.uid() is not null then
    new.status := old.status;
  end if;
  new.updated_at := now();
  return new;
end $$;
create trigger profiles_protect before update on profiles
  for each row execute function protect_profile_fields();

-- المستخدم العادي لا يغيّر علامات الإبراز ولا الإحصاءات ولا الحالة مباشرة
create or replace function protect_book_fields() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.updated_at := now();
  if auth.uid() is null or is_admin() then return new; end if;
  new.is_featured := old.is_featured;
  new.is_editors_pick := old.is_editors_pick;
  new.is_book_of_week := old.is_book_of_week;
  new.read_count := old.read_count;
  new.rating_avg := old.rating_avg;
  new.rating_count := old.rating_count;
  -- الكاتب لا ينقل حالته إلا بين draft/submitted (الباقي عبر لجنة/إدارة)
  if new.status is distinct from old.status then
    if not (old.status in ('draft','revision_required') and new.status in ('draft','submitted')) then
      raise exception 'غير مسموح بتغيير حالة العمل بهذه الطريقة';
    end if;
  end if;
  return new;
end $$;
create trigger books_protect before update on books
  for each row execute function protect_book_fields();

create or replace function force_draft_on_insert() returns trigger
language plpgsql as $$
begin
  if auth.uid() is not null and not is_admin() then new.status := 'draft'; end if;
  return new;
end $$;
create trigger books_force_draft before insert on books
  for each row execute function force_draft_on_insert();

-- تحديث متوسط التقييم
create or replace function refresh_rating() returns trigger
language plpgsql security definer set search_path = public as $$
declare bid uuid := coalesce(new.book_id, old.book_id);
begin
  update books set
    rating_avg = coalesce((select round(avg(rating)::numeric,2) from reviews where book_id = bid),0),
    rating_count = (select count(*) from reviews where book_id = bid)
  where id = bid;
  return null;
end $$;
create trigger reviews_refresh after insert or update or delete on reviews
  for each row execute function refresh_rating();

-- ========== تفعيل RLS على كل الجداول ==========
do $$ declare t text; begin
  foreach t in array array['profiles','user_roles','categories','books','chapters',
   'reading_progress','bookmarks','library_items','reviews','posts','post_likes','comments',
   'follows','blocks','messages','notifications','reports','committee_members','invitations',
   'book_submissions','editorial_reviews','admin_audit_log','app_settings']
  loop execute format('alter table %I enable row level security', t); end loop;
end $$;

-- ========== السياسات ==========
-- profiles
create policy profiles_read on profiles for select using (true);
create policy profiles_update_own on profiles for update using (id = auth.uid()) with check (id = auth.uid());
create policy profiles_admin_update on profiles for update using (is_admin());

-- user_roles: قراءة الذات أو الإدارة. لا كتابة من العميل إطلاقاً (service_role / دوال فقط)
create policy roles_read on user_roles for select using (user_id = auth.uid() or is_admin());

-- categories / settings
create policy categories_read on categories for select using (true);
create policy categories_admin on categories for all using (is_admin()) with check (is_admin());
create policy settings_read on app_settings for select using (true);
create policy settings_admin on app_settings for all using (is_admin()) with check (is_admin());

-- books
create policy books_read on books for select using (
  status = 'published' or author_id = auth.uid() or is_admin()
  or (is_committee() and status in ('submitted','under_review','revision_required','approved')));
create policy books_insert on books for insert with check (
  author_id = auth.uid() and has_role('writer') and is_active_user());
create policy books_update_own on books for update
  using (author_id = auth.uid() and has_role('writer'))
  with check (author_id = auth.uid());
create policy books_delete_own on books for delete using (author_id = auth.uid() or is_admin());
create policy books_admin_update on books for update using (is_admin());

-- chapters: تتبع رؤية الكتاب
create policy chapters_read on chapters for select using (
  exists (select 1 from books b where b.id = book_id and (
    b.status = 'published' or b.author_id = auth.uid() or is_admin()
    or (is_committee() and b.status in ('submitted','under_review','revision_required','approved')))));
create policy chapters_write_own on chapters for all
  using (exists (select 1 from books b where b.id = book_id and b.author_id = auth.uid()
                 and b.status in ('draft','revision_required')))
  with check (exists (select 1 from books b where b.id = book_id and b.author_id = auth.uid()
                 and b.status in ('draft','revision_required')));
-- ملاحظة: اللجنة لا تملك سياسة كتابة على chapters => لا تعدّل النص الأصلي مباشرة.

-- بيانات القارئ الخاصة
create policy progress_own on reading_progress for all using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy bookmarks_own on bookmarks for all using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy library_own on library_items for all using (user_id = auth.uid()) with check (user_id = auth.uid());

-- reviews
create policy reviews_read on reviews for select using (true);
create policy reviews_insert on reviews for insert with check (
  user_id = auth.uid() and is_active_user()
  and exists (select 1 from books b where b.id = book_id and b.status = 'published'));
create policy reviews_update_own on reviews for update using (user_id = auth.uid());
create policy reviews_delete on reviews for delete using (user_id = auth.uid() or is_admin());

-- posts / likes / comments
create policy posts_read on posts for select using (
  (not is_hidden and not is_blocked_between(user_id, auth.uid())) or user_id = auth.uid() or is_admin());
create policy posts_insert on posts for insert with check (user_id = auth.uid() and is_active_user());
create policy posts_update_own on posts for update using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy posts_delete on posts for delete using (user_id = auth.uid() or is_admin());
create policy posts_admin_update on posts for update using (is_admin());

create policy likes_read on post_likes for select using (true);
create policy likes_own on post_likes for all using (user_id = auth.uid()) with check (user_id = auth.uid());

create policy comments_read on comments for select using (
  (not is_hidden and not is_blocked_between(user_id, auth.uid())) or user_id = auth.uid() or is_admin());
create policy comments_insert on comments for insert with check (user_id = auth.uid() and is_active_user());
create policy comments_update_own on comments for update using (user_id = auth.uid());
create policy comments_delete on comments for delete using (user_id = auth.uid() or is_admin());
create policy comments_admin_update on comments for update using (is_admin());

-- follows / blocks
create policy follows_read on follows for select using (true);
create policy follows_own on follows for all using (follower_id = auth.uid()) with check (follower_id = auth.uid());
create policy blocks_own on blocks for all using (blocker_id = auth.uid()) with check (blocker_id = auth.uid());

-- messages: خاصة بين الطرفين فقط
create policy messages_read on messages for select using (sender_id = auth.uid() or recipient_id = auth.uid());
create policy messages_send on messages for insert with check (
  sender_id = auth.uid() and is_active_user() and not is_blocked_between(sender_id, recipient_id));
create policy messages_mark_read on messages for update using (recipient_id = auth.uid());

-- notifications: المستخدم يقرأ إشعاراته والعامة ويعلّمها مقروءة. الإنشاء من الخادم/الإدارة فقط.
create policy notif_read on notifications for select using (user_id = auth.uid() or user_id is null);
create policy notif_update_own on notifications for update using (user_id = auth.uid());
create policy notif_admin on notifications for all using (is_admin()) with check (is_admin());

-- reports
create policy reports_insert on reports for insert with check (reporter_id = auth.uid());
create policy reports_read on reports for select using (reporter_id = auth.uid() or is_admin());
create policy reports_admin on reports for update using (is_admin());

-- committee
create policy committee_read on committee_members for select using (user_id = auth.uid() or is_admin());
create policy committee_admin on committee_members for all using (is_admin()) with check (is_admin());
create policy invitations_admin on invitations for all using (is_admin()) with check (is_admin());

create policy submissions_read on book_submissions for select using (
  submitted_by = auth.uid() or is_committee() or is_admin());
create policy submissions_insert on book_submissions for insert with check (
  submitted_by = auth.uid()
  and exists (select 1 from books b where b.id = book_id and b.author_id = auth.uid()));
create policy submissions_committee_update on book_submissions for update using (is_committee() or is_admin());

create policy reviews_ed_read on editorial_reviews for select using (
  is_committee() or is_admin()
  or exists (select 1 from book_submissions s where s.id = submission_id and s.submitted_by = auth.uid()));
create policy reviews_ed_write on editorial_reviews for insert with check (
  is_committee() and reviewer_id = auth.uid());
create policy reviews_ed_update on editorial_reviews for update using (
  is_committee() and reviewer_id = auth.uid());

-- سجل الإدارة: قراءة للمدير فقط، ولا أحد يعدّل أو يحذف من العميل
create policy audit_read on admin_audit_log for select using (is_admin());
create policy audit_insert on admin_audit_log for insert with check (is_admin() and admin_id = auth.uid());

-- ========== التخزين ==========
insert into storage.buckets (id, name, public) values
  ('avatars','avatars',true), ('covers','covers',true), ('book-files','book-files',false)
on conflict do nothing;

create policy storage_public_read on storage.objects for select
  using (bucket_id in ('avatars','covers'));
create policy storage_own_write on storage.objects for insert to authenticated
  with check (bucket_id in ('avatars','covers','book-files') and (storage.foldername(name))[1] = auth.uid()::text);
create policy storage_own_update on storage.objects for update to authenticated
  using ((storage.foldername(name))[1] = auth.uid()::text);
create policy storage_own_delete on storage.objects for delete to authenticated
  using ((storage.foldername(name))[1] = auth.uid()::text);
create policy storage_bookfiles_read on storage.objects for select to authenticated
  using (bucket_id = 'book-files' and ((storage.foldername(name))[1] = auth.uid()::text or is_admin()));
