-- Reverts 0006. DROPS the data stored in the tables/columns 0006 added: export them first.
-- Afterwards re-run 0005 (idempotent) to restore the previous function versions.
drop trigger if exists books_z_derive on books; drop trigger if exists books_check_file on books;
drop trigger if exists books_notify_insert on books; drop trigger if exists books_notify_update on books;
drop trigger if exists authors_propagate on authors; drop trigger if exists profiles_propagate on profiles;
drop trigger if exists chapters_words on chapters;
do $$ declare t text; begin foreach t in array array['books','categories','authors','app_settings'] loop
  execute format('drop trigger if exists %I on %I', t||'_audit', t); end loop; end $$;
drop policy if exists chapters_read on chapters; drop policy if exists chapters_admin on chapters; drop policy if exists books_admin_insert on books;
drop policy if exists storage_own_update on storage.objects; drop policy if exists storage_own_delete on storage.objects;
drop policy if exists subscriptions_admin_read on user_subscriptions; drop policy if exists plans_admin_read on subscription_plans;
drop function if exists books_derive, propagate_author_name, check_book_file, chapters_count_words, notify_book_published, audit_admin_change,
  book_file_locked, book_chapters, search_books, home_feed, recommended_books, save_progress, reading_stats, my_account, become_writer,
  my_notifications(int,int) cascade;
drop function if exists unread_notifications, mark_notifications_read, enqueue_daily_notifications, refund_ai_quota, admin_stats, admin_list_users,
  admin_list_submissions, admin_grant_subscription, admin_revoke_grant, admin_send_notification, admin_handle_report,
  is_preview_chapter, can_read_book, has_premium, normalize_search;
drop table if exists notification_reads, subscription_payments, reading_days;
drop index if exists notifications_dedupe_idx, books_search_trgm;
alter table notifications drop column if exists dedupe_key, drop column if exists pushed_at;
alter table profiles drop column if exists notify_new_books, drop column if exists notify_recommendations, drop column if exists notify_offers;
alter table bookmarks drop column if exists page, drop column if exists kind;
alter table reading_progress drop column if exists page, drop column if exists finished_at;
alter table books drop column if exists catalog_author_id, drop column if exists author_name, drop column if exists publisher, drop column if exists page_count,
  drop column if exists format, drop column if exists file_path, drop column if exists allow_download, drop column if exists allow_copy,
  drop column if exists rights, drop column if exists search_text;
drop table if exists authors;
delete from app_settings where key in ('maintenance','min_version','registration_open');
-- Full text stays private to published/own books, as in 0002.
create policy chapters_read on chapters for select using (exists (select 1 from books b where b.id = book_id and (
  (b.status = 'published' and b.is_free) or b.author_id = auth.uid() or is_admin()
  or (is_committee() and b.status in ('submitted','under_review','revision_required','approved')))));
create policy storage_own_update on storage.objects for update to authenticated using ((storage.foldername(name))[1] = auth.uid()::text);
create policy storage_own_delete on storage.objects for delete to authenticated using ((storage.foldername(name))[1] = auth.uid()::text);
