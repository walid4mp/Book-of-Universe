-- The team is told when something waits for it: a work sent for review, or a report.
create or replace function notify_team() returns trigger
language plpgsql security definer set search_path = public as $$
declare t text;
begin
  if tg_table_name = 'book_submissions' then
    select title into t from books where id = new.book_id;
    insert into notifications(user_id,type,title,body,data,dedupe_key)
      select distinct r.user_id,'new_submission',t,left(coalesce(new.author_note,''),300),
        jsonb_build_object('book_id',new.book_id,'submission_id',new.id),'submission:'||new.id
      from user_roles r where r.role in ('admin','committee') and r.user_id <> new.submitted_by on conflict do nothing;
  else
    insert into notifications(user_id,type,title,body,data,dedupe_key)
      select r.user_id,'new_report',left(new.reason,100),'',jsonb_build_object('report_id',new.id),'report:'||new.id
      from user_roles r where r.role = 'admin' and r.user_id <> new.reporter_id on conflict do nothing;
  end if;
  return null;
end $$;
revoke all on function notify_team() from public, anon, authenticated;
drop trigger if exists submissions_notify_team on book_submissions;
create trigger submissions_notify_team after insert on book_submissions for each row execute function notify_team();
drop trigger if exists reports_notify_team on reports;
create trigger reports_notify_team after insert on reports for each row execute function notify_team();

-- Works that were already waiting.
insert into notifications(user_id,type,title,body,data,dedupe_key)
  select distinct r.user_id,'new_submission',b.title,left(coalesce(s.author_note,''),300),
    jsonb_build_object('book_id',s.book_id,'submission_id',s.id),'submission:'||s.id
  from book_submissions s join books b on b.id = s.book_id join user_roles r on r.role in ('admin','committee') and r.user_id <> s.submitted_by
  where s.status = 'submitted' on conflict do nothing;

-- Subscription reminders and recommendations, every day at 09:00 UTC, without depending on the backend.
do $$ begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    create extension if not exists pg_cron;
    perform cron.schedule('kawn-daily-notifications', '0 9 * * *', 'select public.enqueue_daily_notifications()');
  end if;
end $$;
