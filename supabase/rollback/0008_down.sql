-- Reverts 0008. Notifications already sent are kept.
drop trigger if exists submissions_notify_team on book_submissions;
drop trigger if exists reports_notify_team on reports;
drop function if exists notify_team();
do $$ begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule(jobid) from cron.job where jobname = 'kawn-daily-notifications';
  end if;
end $$;
