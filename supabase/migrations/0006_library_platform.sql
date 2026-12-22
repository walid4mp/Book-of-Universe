-- KAWN LIBRARY 0006: catalogue metadata, premium access, search, reading, notifications, admin.

-- ========== Catalogue ==========
create table if not exists authors (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(btrim(name)) between 1 and 200),
  bio text not null default '',
  photo_url text,
  created_at timestamptz not null default now()
);
alter table authors enable row level security;
create policy authors_read on authors for select using (true);
create policy authors_admin on authors for all using (is_admin()) with check (is_admin());

alter table books
  add column if not exists catalog_author_id uuid references authors(id) on delete set null,
  add column if not exists author_name text not null default '',
  add column if not exists publisher text not null default '',
  add column if not exists page_count integer check (page_count between 1 and 100000),
  add column if not exists format text not null default 'text' check (format in ('text','pdf')),
  add column if not exists file_path text,
  add column if not exists allow_download boolean not null default false,
  add column if not exists allow_copy boolean not null default false,
  add column if not exists rights text not null default 'all_rights_reserved'
    check (rights in ('all_rights_reserved','licensed','creative_commons','public_domain')),
  add column if not exists search_text text not null default '';

-- Arabic-aware folding: strips diacritics/tatweel and unifies alef, ya and ta-marbuta forms.
create or replace function normalize_search(t text) returns text
language sql immutable parallel safe set search_path = public as $$
  select translate(regexp_replace(lower(coalesce(t,'')), '[\u064B-\u0652\u0670\u0640]', '', 'g'),
    'أإآٱىةؤئàâäéèêëîïôöùûüç', 'اااايهويaaaeeeeiioouuuc') $$;

create or replace function books_derive() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.author_name := coalesce(
    (select name from authors where id = new.catalog_author_id),
    (select nullif(display_name,'') from profiles where id = new.author_id), '');
  new.search_text := normalize_search(new.title||' '||new.author_name||' '||new.publisher||' '||array_to_string(new.tags,' '));
  return new;
end $$;
drop trigger if exists books_z_derive on books;
create trigger books_z_derive before insert or update on books for each row execute function books_derive();
update books set updated_at = updated_at; -- backfill derived columns

create or replace function propagate_author_name() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_table_name = 'authors' then update books set updated_at = now() where catalog_author_id = new.id;
  else update books set updated_at = now() where author_id = new.id and catalog_author_id is null; end if;
  return null;
end $$;
create trigger authors_propagate after update of name on authors for each row
  when (old.name is distinct from new.name) execute function propagate_author_name();
create trigger profiles_propagate after update of display_name on profiles for each row
  when (old.display_name is distinct from new.display_name) execute function propagate_author_name();

create index if not exists books_search_trgm on books using gin (search_text gin_trgm_ops);
create index if not exists books_published_idx on books(published_at desc) where status='published';
create index if not exists books_popular_idx on books(read_count desc) where status='published';
create index if not exists books_rated_idx on books(rating_avg desc, rating_count desc) where status='published';
create index if not exists books_category_idx on books(category_id) where status='published';
create index if not exists books_catalog_author_idx on books(catalog_author_id);
create index if not exists reading_progress_recent_idx on reading_progress(user_id, updated_at desc);
create index if not exists bookmarks_user_book_idx on bookmarks(user_id, book_id);
create index if not exists library_items_book_idx on library_items(book_id);
create index if not exists reviews_user_idx on reviews(user_id);
create index if not exists notifications_user_idx on notifications(user_id, created_at desc);
create index if not exists submissions_book_idx on book_submissions(book_id);
create index if not exists submissions_status_idx on book_submissions(status, created_at);
create index if not exists follows_following_idx on follows(following_id);
create index if not exists reports_status_idx on reports(status, created_at desc);
create index if not exists audit_recent_idx on admin_audit_log(created_at desc);

-- PDF rows must point inside the uploader's own folder.
create or replace function check_book_file() returns trigger
language plpgsql security invoker set search_path = public as $$
begin
  if new.file_path is not null and current_user = 'authenticated' and not is_admin()
     and split_part(new.file_path,'/',1) <> auth.uid()::text then
    raise exception 'invalid_file_path' using errcode='42501';
  end if;
  return new;
end $$;
create trigger books_check_file before insert or update of file_path on books for each row execute function check_book_file();

-- word_count was never populated.
create or replace function chapters_count_words() returns trigger language plpgsql set search_path = public as $$
begin
  new.word_count := coalesce(array_length(regexp_split_to_array(btrim(new.content), '\s+'),1),0);
  if btrim(new.content) = '' then new.word_count := 0; end if;
  new.updated_at := now();
  return new;
end $$;
create trigger chapters_words before insert or update on chapters for each row execute function chapters_count_words();

-- ========== Premium access ==========
create or replace function has_premium(p_user uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from user_subscriptions where user_id = p_user
    and status in ('active','grace_period','canceled') and expires_at is not null and expires_at > now()
    or user_id = p_user and status = 'active' and provider = 'admin_grant' and expires_at is null) $$;
revoke all on function has_premium(uuid) from public, anon, authenticated;
grant execute on function has_premium(uuid) to service_role;

-- Full access: author, staff, free published books, or premium subscribers.
create or replace function can_read_book(p_book_id uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from books b where b.id = p_book_id and (
    b.author_id = auth.uid() or is_admin()
    or (is_committee() and b.status in ('submitted','under_review','revision_required','approved'))
    or (b.status = 'published' and (b.is_free or has_premium(auth.uid()))))) $$;

-- First chapter is the free preview of a premium book.
create or replace function is_preview_chapter(p_book_id uuid, p_position int) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from books where id = p_book_id and status = 'published')
     and p_position = (select min(position) from chapters where book_id = p_book_id) $$;

-- 0002 exposed the full text of paid books to anonymous visitors.
drop policy if exists chapters_read on chapters;
create policy chapters_read on chapters for select using (can_read_book(book_id) or is_preview_chapter(book_id, position));

-- Table of contents without the text, so locked chapters can be listed.
create or replace function book_chapters(p_book_id uuid)
returns table(id uuid, "position" int, title text, word_count int, is_locked boolean)
language sql stable security definer set search_path = public as $$
  select c.id, c.position, c.title, c.word_count,
    not (can_read_book(p_book_id) or c.position = min(c.position) over ())
  from chapters c join books b on b.id = c.book_id
  where c.book_id = p_book_id and (b.status = 'published' or can_read_book(p_book_id))
  order by c.position $$;

-- Once a work leaves the author's hands, its content is frozen: otherwise the reviewed text could be swapped.
create or replace function protect_book_fields() returns trigger
language plpgsql security invoker set search_path = public as $$
begin
  new.updated_at := now();
  if current_user not in ('anon','authenticated') then return new; end if;
  if is_admin() then
    if new.status = 'published' and new.published_at is null then new.published_at := now(); end if;
    return new;
  end if;
  new.author_id := old.author_id;
  new.is_featured := old.is_featured;
  new.is_editors_pick := old.is_editors_pick;
  new.is_book_of_week := old.is_book_of_week;
  new.read_count := old.read_count;
  new.rating_avg := old.rating_avg;
  new.rating_count := old.rating_count;
  new.published_at := old.published_at;
  new.catalog_author_id := old.catalog_author_id;
  if new.status is distinct from old.status then
    raise exception 'status_change_not_allowed' using errcode = '42501';
  end if;
  if old.status not in ('draft','revision_required') and
     (new.title, new.description, new.cover_url, new.format, new.file_path, new.rights, new.language, new.category_id, new.is_free)
     is distinct from
     (old.title, old.description, old.cover_url, old.format, old.file_path, old.rights, old.language, old.category_id, old.is_free) then
    raise exception 'book_locked_after_submission' using errcode = '42501';
  end if;
  return new;
end $$;

create or replace function book_file_locked(p_path text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from books where file_path = p_path and status not in ('draft','revision_required')) $$;
drop policy if exists storage_own_update on storage.objects;
create policy storage_own_update on storage.objects for update to authenticated
  using ((storage.foldername(name))[1] = auth.uid()::text and (bucket_id <> 'book-files' or is_admin() or not book_file_locked(name)))
  with check (bucket_id in ('avatars','covers','book-files') and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists storage_own_delete on storage.objects;
create policy storage_own_delete on storage.objects for delete to authenticated
  using ((storage.foldername(name))[1] = auth.uid()::text and (bucket_id <> 'book-files' or is_admin() or not book_file_locked(name)));

create policy books_admin_insert on books for insert with check (is_admin() and author_id = auth.uid());
create policy chapters_admin on chapters for all using (is_admin()) with check (is_admin());

create or replace function submit_book_for_review(p_book_id uuid, p_note text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare b books; sid uuid;
begin
  if not is_active_user() then raise exception 'unauthorized' using errcode='42501'; end if;
  select * into b from books where id = p_book_id and author_id = auth.uid() for update;
  if not found then raise exception 'book_not_found'; end if;
  if b.status not in ('draft','revision_required') then raise exception 'invalid_status'; end if;
  if b.format = 'pdf' and b.file_path is null then raise exception 'file_required'; end if;
  if b.format = 'text' and not exists (select 1 from chapters where book_id = p_book_id and btrim(content) <> '') then
    raise exception 'chapter_required'; end if;
  update books set status = 'submitted' where id = p_book_id;
  insert into book_submissions (book_id, submitted_by, author_note) values (p_book_id, auth.uid(), p_note) returning id into sid;
  return sid;
end $$;

-- ========== Search ==========
create or replace function search_books(p_query text default '', p_category int default null, p_language text default null,
  p_free boolean default null, p_format text default null, p_sort text default 'relevance', p_limit int default 20, p_offset int default 0)
returns setof books language sql stable security invoker set search_path = public as $$
  with q as (select normalize_search(btrim(p_query)) as t)
  select b.* from books b, q
  where b.status = 'published'
    and (q.t = '' or b.search_text like '%'||replace(replace(replace(q.t,'\','\\'),'%','\%'),'_','\_')||'%' or b.search_text %> q.t)
    and (p_category is null or b.category_id = p_category)
    and (p_language is null or b.language = p_language)
    and (p_free is null or b.is_free = p_free)
    and (p_format is null or b.format = p_format)
  order by
    case when p_sort = 'relevance' and q.t <> '' then word_similarity(q.t, b.search_text) end desc nulls last,
    case when p_sort = 'rating' then b.rating_avg end desc nulls last,
    case when p_sort = 'rating' then b.rating_count end desc nulls last,
    case when p_sort in ('popular','relevance') then b.read_count end desc nulls last,
    case when p_sort = 'title' then b.title end asc nulls last,
    b.published_at desc nulls last, b.id
  limit least(greatest(p_limit,1),50) offset greatest(p_offset,0) $$;

-- Personalised by the categories/authors the reader saved or read; falls back to popular titles.
create or replace function recommended_books(p_limit int default 12) returns setof books
language sql stable security invoker set search_path = public as $$
  with mine as (
    select book_id, 1 as w from reading_progress where user_id = auth.uid()
    union all select book_id, 2 from library_items where user_id = auth.uid() and is_favorite
    union all select book_id, rating - 2 from reviews where user_id = auth.uid()),
  cat as (select b.category_id, sum(m.w) s from mine m join books b on b.id = m.book_id group by 1),
  aut as (select b.author_name, sum(m.w) s from mine m join books b on b.id = m.book_id group by 1)
  select b.* from books b left join cat on cat.category_id = b.category_id left join aut on aut.author_name = b.author_name
  where b.status = 'published' and b.author_id is distinct from auth.uid()
    and not exists (select 1 from mine where mine.book_id = b.id)
  order by coalesce(cat.s,0) + 2*coalesce(aut.s,0) desc, b.rating_avg desc, b.read_count desc, b.id
  limit least(greatest(p_limit,1),50) $$;

create or replace function home_feed() returns jsonb
language sql stable security invoker set search_path = public as $$
  select jsonb_build_object(
    'featured',   (select coalesce(jsonb_agg(x),'[]') from (select * from books where status='published' and (is_featured or is_editors_pick or is_book_of_week) order by is_book_of_week desc, published_at desc limit 10) x),
    'most_read',  (select coalesce(jsonb_agg(x),'[]') from (select * from books where status='published' and read_count > 0 order by read_count desc limit 12) x),
    'newest',     (select coalesce(jsonb_agg(x),'[]') from (select * from books where status='published' order by published_at desc nulls last limit 12) x),
    'top_rated',  (select coalesce(jsonb_agg(x),'[]') from (select * from books where status='published' and rating_count > 0 order by rating_avg desc, rating_count desc limit 12) x),
    'free',       (select coalesce(jsonb_agg(x),'[]') from (select * from books where status='published' and is_free order by published_at desc nulls last limit 12) x),
    'premium',    (select coalesce(jsonb_agg(x),'[]') from (select * from books where status='published' and not is_free order by published_at desc nulls last limit 12) x),
    'recommended',(select coalesce(jsonb_agg(x),'[]') from recommended_books(12) x),
    'continue',   (select coalesce(jsonb_agg(jsonb_build_object('book',to_jsonb(b),'progress',to_jsonb(p)) order by p.updated_at desc),'[]')
                   from (select * from reading_progress where user_id = auth.uid() and percent < 100 order by updated_at desc limit 5) p
                   join books b on b.id = p.book_id),
    'categories', (select coalesce(jsonb_agg(c order by c.sort_order),'[]') from categories c where c.is_active)) $$;

-- ========== Reading ==========
alter table reading_progress add column if not exists page int, add column if not exists finished_at timestamptz;
alter table bookmarks add column if not exists page int,
  add column if not exists kind text not null default 'bookmark' check (kind in ('bookmark','note','highlight'));

create table if not exists reading_days (
  user_id uuid not null references profiles(id) on delete cascade,
  book_id uuid not null references books(id) on delete cascade,
  day date not null default current_date,
  primary key (user_id, book_id, day)
);
create index if not exists reading_days_day_idx on reading_days(day);
create index if not exists reading_days_book_idx on reading_days(book_id);
alter table reading_days enable row level security;
create policy reading_days_read on reading_days for select using (user_id = auth.uid() or is_admin());
revoke insert, update, delete on reading_days from anon, authenticated;

-- Saves progress and counts at most one read per user, per book, per day.
create or replace function save_progress(p_book_id uuid, p_chapter_id uuid default null, p_page int default null,
  p_offset int default 0, p_percent numeric default 0) returns void
language plpgsql security definer set search_path = public as $$
declare pct numeric := least(greatest(coalesce(p_percent,0),0),100); n int;
begin
  if not is_active_user() then raise exception 'unauthorized' using errcode='42501'; end if;
  if not exists (select 1 from books where id = p_book_id and (status='published' or author_id = auth.uid() or is_admin())) then
    raise exception 'book_not_found'; end if;
  if p_chapter_id is not null and not exists (select 1 from chapters where id = p_chapter_id and book_id = p_book_id) then
    raise exception 'chapter_mismatch'; end if;
  insert into reading_progress(user_id,book_id,chapter_id,page,char_offset,percent,updated_at,finished_at)
    values (auth.uid(),p_book_id,p_chapter_id,p_page,greatest(coalesce(p_offset,0),0),pct,now(),case when pct >= 100 then now() end)
    on conflict (user_id,book_id) do update set chapter_id=excluded.chapter_id, page=excluded.page, char_offset=excluded.char_offset,
      percent=excluded.percent, updated_at=now(), finished_at=coalesce(reading_progress.finished_at, excluded.finished_at);
  insert into reading_days(user_id,book_id) values (auth.uid(),p_book_id) on conflict do nothing;
  get diagnostics n = row_count;
  if n > 0 then update books set read_count = read_count + 1 where id = p_book_id and status='published' and author_id <> auth.uid(); end if;
end $$;
-- The old counter could be called in a loop by anyone.
revoke execute on function increment_read_count(uuid) from public, anon, authenticated;

create or replace function reading_stats() returns jsonb
language sql stable security invoker set search_path = public as $$
  select jsonb_build_object(
    'started', (select count(*) from reading_progress where user_id = auth.uid()),
    'finished', (select count(*) from reading_progress where user_id = auth.uid() and finished_at is not null),
    'favorites', (select count(*) from library_items where user_id = auth.uid() and is_favorite),
    'notes', (select count(*) from bookmarks where user_id = auth.uid() and kind <> 'bookmark'),
    'days_30', (select count(distinct day) from reading_days where user_id = auth.uid() and day > current_date - 30)) $$;

-- ========== Account ==========
alter table profiles add column if not exists notify_new_books boolean not null default true,
  add column if not exists notify_recommendations boolean not null default true,
  add column if not exists notify_offers boolean not null default true;
grant update (notify_new_books, notify_recommendations, notify_offers) on profiles to authenticated;

create or replace function my_account() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('id',p.id,'display_name',p.display_name,'username',p.username,'bio',p.bio,'avatar_url',p.avatar_url,
    'language',p.language,'status',p.status,'created_at',p.created_at,
    'notify_new_books',p.notify_new_books,'notify_recommendations',p.notify_recommendations,'notify_offers',p.notify_offers,
    'roles',(select coalesce(jsonb_agg(role),'[]') from user_roles where user_id = p.id),
    'is_premium', has_premium(p.id))
  from profiles p where p.id = auth.uid() $$;

-- A reader may opt in to writing; every work still needs committee approval.
create or replace function become_writer() returns void
language plpgsql security definer set search_path = public as $$
begin
  if not is_active_user() then raise exception 'unauthorized' using errcode='42501'; end if;
  insert into user_roles(user_id,role) values (auth.uid(),'writer') on conflict do nothing;
end $$;

-- ========== Notifications ==========
alter table notifications add column if not exists dedupe_key text, add column if not exists pushed_at timestamptz;
create unique index if not exists notifications_dedupe_idx on notifications(coalesce(user_id,'00000000-0000-0000-0000-000000000000'::uuid), dedupe_key) where dedupe_key is not null;
create table if not exists notification_reads (
  notification_id uuid not null references notifications(id) on delete cascade,
  user_id uuid not null references profiles(id) on delete cascade,
  read_at timestamptz not null default now(),
  primary key (notification_id, user_id)
);
create index if not exists notification_reads_user_idx on notification_reads(user_id);
alter table notification_reads enable row level security;
revoke all on notification_reads from anon, authenticated;
revoke update on notifications from anon, authenticated;

create or replace function my_notifications(p_limit int default 30, p_offset int default 0)
returns table(id uuid, type text, title text, body text, data jsonb, created_at timestamptz, is_read boolean)
language sql stable security definer set search_path = public as $$
  select n.id,n.type,n.title,n.body,n.data,n.created_at,
    n.read_at is not null and n.user_id is not null or exists (select 1 from notification_reads r where r.notification_id=n.id and r.user_id=auth.uid())
  from notifications n join profiles p on p.id = auth.uid()
  where n.user_id = auth.uid() or (n.user_id is null and n.created_at >= p.created_at and (n.type <> 'offer' or p.notify_offers))
  order by n.created_at desc limit least(greatest(p_limit,1),100) offset greatest(p_offset,0) $$;
create or replace function unread_notifications() returns int
language sql stable security definer set search_path = public as $$
  select count(*)::int from my_notifications(100,0) where not is_read $$;
create or replace function mark_notifications_read(p_ids uuid[] default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  insert into notification_reads(notification_id,user_id)
    select n.id, auth.uid() from my_notifications(100,0) n where not n.is_read and (p_ids is null or n.id = any(p_ids))
    on conflict do nothing;
end $$;

-- New releases go to the author's followers and to readers of that category (once per book).
create or replace function notify_book_published() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into notifications(user_id,type,title,body,data,dedupe_key)
    select distinct u.uid,'new_book',new.title,new.author_name,jsonb_build_object('book_id',new.id),'new_book:'||new.id
    from (select follower_id uid from follows where following_id = new.author_id
          union select l.user_id from library_items l join books b on b.id=l.book_id where b.category_id=new.category_id and l.is_favorite) u
    join profiles p on p.id=u.uid and p.status='active' and p.notify_new_books
    where u.uid <> new.author_id
    on conflict do nothing;
  return null;
end $$;
create trigger books_notify_insert after insert on books for each row when (new.status='published') execute function notify_book_published();
create trigger books_notify_update after update of status on books for each row
  when (new.status='published' and old.status is distinct from 'published') execute function notify_book_published();

-- Called by the backend's daily job. Dedupe keys make repeated runs harmless.
create or replace function enqueue_daily_notifications() returns int
language plpgsql security definer set search_path = public as $$
declare n int; m int;
begin
  insert into notifications(user_id,type,title,body,data,dedupe_key)
    select s.user_id,'subscription_expiring','KAWN Premium',to_char(s.expires_at,'YYYY-MM-DD'),
      jsonb_build_object('expires_at',s.expires_at),'expiring:'||s.id||':'||s.expires_at::date
    from user_subscriptions s where s.status in ('active','grace_period','canceled') and not s.auto_renewing
      and s.expires_at between now() and now() + interval '3 days' on conflict do nothing;
  get diagnostics n = row_count;
  insert into notifications(user_id,type,title,body,data,dedupe_key)
    select s.user_id,'subscription_expired','KAWN Premium',to_char(s.expires_at,'YYYY-MM-DD'),
      jsonb_build_object('expires_at',s.expires_at),'expired:'||s.id||':'||s.expires_at::date
    from user_subscriptions s where s.expires_at between now() - interval '2 days' and now() and not has_premium(s.user_id)
      and not s.auto_renewing on conflict do nothing;
  get diagnostics m = row_count; n := n + m;
  -- one recommendation per reader per week
  insert into notifications(user_id,type,title,body,data,dedupe_key)
    select p.id,'recommendation',r.title,r.author_name,jsonb_build_object('book_id',r.id),'rec:'||to_char(now(),'IYYY-IW')
    from profiles p cross join lateral (
      select b.* from books b where b.status='published' and b.author_id <> p.id
        and b.category_id in (select x.category_id from reading_progress rp join books x on x.id=rp.book_id where rp.user_id=p.id)
        and not exists (select 1 from reading_progress rp where rp.user_id=p.id and rp.book_id=b.id)
      order by b.rating_avg desc, b.read_count desc limit 1) r
    where p.status='active' and p.notify_recommendations on conflict do nothing;
  get diagnostics m = row_count;
  return n + m;
end $$;

-- ========== Subscriptions ==========
create table if not exists subscription_payments (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references profiles(id) on delete set null,
  subscription_id uuid references user_subscriptions(id) on delete set null,
  order_id text not null unique,
  product_id text not null,
  amount_micros bigint not null default 0,
  currency text not null default '',
  is_test boolean not null default false,
  paid_at timestamptz not null default now()
);
create index if not exists subscription_payments_user_idx on subscription_payments(user_id, paid_at desc);
alter table subscription_payments enable row level security;
create policy payments_read on subscription_payments for select using (user_id = auth.uid() or is_admin());
revoke insert, update, delete on subscription_payments from anon, authenticated;
create policy subscriptions_admin_read on user_subscriptions for select to authenticated using (is_admin());
create policy plans_admin_read on subscription_plans for select to authenticated using (is_admin());

create or replace function consume_ai_quota(p_user_id uuid)
returns table(allowed boolean, used integer, quota integer, plan_id text, period text)
language plpgsql security definer set search_path = public, pg_temp as $$
declare v_plan text; v_quota int; v_period text; v_used int;
begin
  perform pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));
  select s.plan_id, p.ai_monthly_limit into v_plan, v_quota
    from user_subscriptions s join subscription_plans p on p.id=s.plan_id
    where s.user_id=p_user_id and (s.status in ('active','grace_period','canceled') and s.expires_at > now()
      or s.status='active' and s.provider='admin_grant' and s.expires_at is null)
    order by p.ai_monthly_limit desc limit 1;
  if v_plan is null then
    v_plan := 'free'; v_period := 'day';
    select free_ai_daily_limit into v_quota from monetization_settings where id;
    v_quota := coalesce(v_quota,10);
    select coalesce(sum(request_count),0)::int into v_used from ai_usage_daily where user_id=p_user_id and usage_date=current_date;
  else
    v_period := 'month';
    select coalesce(sum(request_count),0)::int into v_used from ai_usage_daily
      where user_id=p_user_id and usage_date >= date_trunc('month',current_date)::date;
  end if;
  if v_used >= v_quota then return query select false,v_used,v_quota,v_plan,v_period; return; end if;
  insert into ai_usage_daily as d (user_id,usage_date,request_count) values(p_user_id,current_date,1)
    on conflict on constraint ai_usage_daily_pkey do update set request_count=d.request_count+1;
  return query select true,v_used+1,v_quota,v_plan,v_period;
end $$;
-- A failed AI call must not cost the user a request.
create or replace function refund_ai_quota(p_user_id uuid) returns void
language sql security definer set search_path = public as $$
  update ai_usage_daily set request_count = greatest(request_count-1,0) where user_id=p_user_id and usage_date=current_date $$;

-- ========== Administration ==========
insert into app_settings(key,value) values
  ('maintenance','{"enabled":false,"message":""}'), ('min_version','{"android":1}'), ('registration_open','true')
  on conflict do nothing;

create or replace function audit_admin_change() returns trigger
language plpgsql security definer set search_path = public as $$
declare o jsonb := case when tg_op <> 'INSERT' then to_jsonb(old) end; n jsonb := case when tg_op <> 'DELETE' then to_jsonb(new) end;
begin
  if auth.uid() is null or not is_admin() or pg_trigger_depth() > 1 then return null; end if;
  if tg_op = 'UPDATE' and (o - 'updated_at' - 'read_count') = (n - 'updated_at' - 'read_count') then return null; end if;
  insert into admin_audit_log(admin_id,action,target_type,target_id,details)
    values (auth.uid(), lower(tg_op), tg_table_name, coalesce(n->>'id',o->>'id',n->>'key',o->>'key'),
      jsonb_build_object('name', coalesce(n->>'title',o->>'title',n->>'name',o->>'name',n->>'slug',o->>'slug')));
  return null;
end $$;
do $$ declare t text; begin
  foreach t in array array['books','categories','authors','app_settings'] loop
    execute format('create trigger %I after insert or update or delete on %I for each row execute function audit_admin_change()', t||'_audit', t);
  end loop; end $$;

create or replace function admin_stats() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'admin_only' using errcode='42501'; end if;
  return jsonb_build_object(
    'users', (select count(*) from profiles),
    'users_30d', (select count(*) from profiles where created_at > now() - interval '30 days'),
    'active_readers_7d', (select count(distinct user_id) from reading_days where day > current_date - 7),
    'books', (select count(*) from books), 'books_published', (select count(*) from books where status='published'),
    'books_pending', (select count(*) from books where status in ('submitted','under_review','approved')),
    'reads', (select coalesce(sum(read_count),0) from books),
    'subscriptions_active', (select count(distinct user_id) from user_subscriptions where has_premium(user_id)),
    'reports_open', (select count(*) from reports where status in ('open','reviewing')),
    'ai_requests_30d', (select coalesce(sum(request_count),0) from ai_usage_daily where usage_date > current_date - 30),
    'revenue', (select coalesce(jsonb_agg(r),'[]') from (select currency, round(sum(amount_micros)/1000000.0,2) total,
        round(coalesce(sum(amount_micros) filter (where paid_at > now()-interval '30 days'),0)/1000000.0,2) last_30d
        from subscription_payments where not is_test group by currency order by 2 desc) r),
    'reads_by_day', (select jsonb_agg(jsonb_build_object('day',d::date,'reads',(select count(*) from reading_days where day=d::date)) order by d)
        from generate_series(current_date-13,current_date,'1 day') d),
    'signups_by_day', (select jsonb_agg(jsonb_build_object('day',d::date,'count',(select count(*) from profiles where created_at >= d and created_at < d + interval '1 day')) order by d)
        from generate_series(current_date-13,current_date,'1 day') d),
    'top_books', (select coalesce(jsonb_agg(t),'[]') from (select id,title,author_name,read_count,rating_avg from books where status='published' order by read_count desc limit 5) t));
end $$;

create or replace function admin_list_users(p_query text default '', p_limit int default 30, p_offset int default 0)
returns table(id uuid, email text, display_name text, avatar_url text, status account_status, roles app_role[], is_premium boolean, created_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'admin_only' using errcode='42501'; end if;
  return query select p.id,u.email::text,p.display_name,p.avatar_url,p.status,
      array(select r.role from user_roles r where r.user_id=p.id order by r.role), has_premium(p.id), p.created_at
    from profiles p join auth.users u on u.id=p.id
    where btrim(p_query)='' or strpos(lower(u.email), lower(btrim(p_query))) > 0 or strpos(lower(p.display_name), lower(btrim(p_query))) > 0
    order by p.created_at desc limit least(greatest(p_limit,1),100) offset greatest(p_offset,0);
end $$;

create or replace function admin_list_submissions() returns table(id uuid, book_id uuid, title text, author_name text, cover_url text,
  status work_status, author_note text, assigned_to uuid, created_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  if not (is_admin() or is_committee()) then raise exception 'committee_only' using errcode='42501'; end if;
  return query select s.id,s.book_id,b.title,b.author_name,b.cover_url,s.status,s.author_note,s.assigned_to,s.created_at
    from book_submissions s join books b on b.id=s.book_id
    where s.status in ('submitted','under_review') order by s.created_at limit 200;
end $$;

create or replace function admin_grant_subscription(p_user uuid, p_plan text, p_days int) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'admin_only' using errcode='42501'; end if;
  if p_days not between 1 and 3660 then raise exception 'invalid_days'; end if;
  if not exists (select 1 from subscription_plans where id = p_plan and id <> 'free') then raise exception 'invalid_plan'; end if;
  insert into user_subscriptions(user_id,plan_id,provider,product_id,status,started_at,expires_at)
    values (p_user,p_plan,'admin_grant',p_plan,'active',now(),now()+make_interval(days=>p_days));
  insert into admin_audit_log(admin_id,action,target_type,target_id,details)
    values (auth.uid(),'grant_subscription','user',p_user::text,jsonb_build_object('plan',p_plan,'days',p_days));
end $$;
-- Revokes admin grants only; store subscriptions are cancelled/refunded in Google Play.
create or replace function admin_revoke_grant(p_subscription uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'admin_only' using errcode='42501'; end if;
  update user_subscriptions set status='revoked', updated_at=now() where id=p_subscription and provider='admin_grant';
  if not found then raise exception 'not_an_admin_grant'; end if;
  insert into admin_audit_log(admin_id,action,target_type,target_id) values (auth.uid(),'revoke_subscription','subscription',p_subscription::text);
end $$;

create or replace function admin_send_notification(p_title text, p_body text, p_type text default 'announcement', p_user uuid default null, p_book uuid default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare nid uuid;
begin
  if not is_admin() then raise exception 'admin_only' using errcode='42501'; end if;
  if p_type not in ('announcement','offer','app_update','new_book') then raise exception 'invalid_type'; end if;
  if length(btrim(p_title)) not between 1 and 120 or length(p_body) > 500 then raise exception 'invalid_text'; end if;
  insert into notifications(user_id,type,title,body,data) values (p_user,p_type,btrim(p_title),p_body,
    case when p_book is null then '{}'::jsonb else jsonb_build_object('book_id',p_book) end) returning id into nid;
  insert into admin_audit_log(admin_id,action,target_type,target_id) values (auth.uid(),'send_notification','notification',nid::text);
  return nid;
end $$;

create or replace function admin_handle_report(p_id uuid, p_status report_status) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'admin_only' using errcode='42501'; end if;
  update reports set status=p_status, handled_by=auth.uid() where id=p_id;
  if not found then raise exception 'report_not_found'; end if;
  insert into admin_audit_log(admin_id,action,target_type,target_id,details)
    values (auth.uid(),'handle_report','report',p_id::text,jsonb_build_object('status',p_status));
end $$;

-- ========== Function privileges: nothing is callable by default ==========
do $$ declare f record; begin
  for f in select p.oid::regprocedure sig, p.proname from pg_proc p where p.pronamespace='public'::regnamespace
    and p.prorettype <> 'trigger'::regtype and not exists (select 1 from pg_depend d where d.objid=p.oid and d.deptype='e')
  loop
    execute format('revoke execute on function %s from public, anon, authenticated', f.sig);
    execute format('grant execute on function %s to service_role', f.sig);
    -- helpers used inside RLS policies, plus public catalogue reads
    if f.proname in ('has_role','is_admin','is_committee','is_active_user','is_blocked_between','can_read_book','is_preview_chapter','book_file_locked',
        'normalize_search','book_chapters','search_books','recommended_books','home_feed') then
      execute format('grant execute on function %s to anon, authenticated', f.sig);
    elsif f.proname not in ('bootstrap_first_admin','increment_read_count','has_premium','consume_ai_quota','refund_ai_quota','enqueue_daily_notifications') then
      execute format('grant execute on function %s to authenticated', f.sig);
    end if;
  end loop; end $$;
