#!/usr/bin/env bash
# Applies every migration to a throwaway database and runs the SQL tests.
# Usage: PGHOST=... PGUSER=postgres supabase/tests/run.sh
set -euo pipefail
cd "$(dirname "$0")"
base="kawn_test_$$"; db="$base"
createdb "$db"; trap 'dropdb --if-exists "$db"' EXIT
run() { psql -X -q -d "$db" -v ON_ERROR_STOP=1 "$@"; }
export PGOPTIONS='-c client_min_messages=warning'
run -f bootstrap.sql
for f in ../migrations/*.sql; do echo "migrate $(basename "$f")"; run -1 -f "$f" >/dev/null; done
run -f helpers.sql >/dev/null
for f in [0-9]*.sql; do run -1 -f "$f" >/dev/null; echo "ok $f"; done
echo "rollback 0007 restores the exact policies, then re-apply"
state() { psql -X -At -d "$db" -c "select md5(string_agg(concat_ws('|',tablename,policyname,qual,with_check),E'\\n' order by tablename,policyname)) from pg_policies where schemaname='public'"; }
optimized=$(state)
run -1 -f ../rollback/0007_down.sql; plain=$(state)
run -1 -f ../migrations/0007_performance.sql; [ "$(state)" = "$optimized" ]; [ "$plain" != "$optimized" ]
run -1 -f ../migrations/0007_performance.sql; [ "$(state)" = "$optimized" ] # running it twice changes nothing
run -1 -f ../rollback/0007_down.sql; [ "$(state)" = "$plain" ]
run -c "delete from reports where target_type='ai'" # 0005 predates this kind of report
run -1 -f ../rollback/0009_down.sql >/dev/null
run -1 -f ../rollback/0008_down.sql >/dev/null
echo "rollback 0008 + 0006, then re-apply 0005 - 0009"
run -1 -f ../rollback/0006_down.sql >/dev/null
for f in ../migrations/0005*.sql ../migrations/0006*.sql ../migrations/0007*.sql ../migrations/0008*.sql ../migrations/0009*.sql; do run -1 -f "$f" >/dev/null; done

# Same end state from the partially installed production layout.
live="${base}_live"; createdb "$live"; trap 'dropdb --if-exists "$base"; dropdb --if-exists "$live"' EXIT
db="$live"
run -f bootstrap.sql; run -1 -f ../migrations/0001_schema.sql >/dev/null; run -f live_layout.sql >/dev/null
for f in ../live/0000*.sql ../migrations/000[2-9]*.sql; do echo "live: $(basename "$f")"; run -1 -f "$f" >/dev/null; done
run -c "do \$\$ begin
  if (select count(*) from profiles) <> 2 or (select count(*) from user_roles) <> 3 or (select language from profiles where display_name='قديم') <> 'fr'
    then raise exception 'existing users were not preserved'; end if;
  if exists (select 1 from pg_class where relnamespace='public'::regnamespace and relkind='r' and not relrowsecurity)
    then raise exception 'a table is missing RLS'; end if; end \$\$"
run -f helpers.sql >/dev/null 2>&1 || { echo "helpers failed on live layout"; exit 1; }
run -1 -f 01_workflow.sql >/dev/null; echo "ok workflow on live layout"
echo "all SQL tests passed"
