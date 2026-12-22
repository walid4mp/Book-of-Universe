-- as_user('a') = admin, b = writer, c = committee, d = free reader, e = premium reader
create or replace function uid_of(u text) returns uuid language sql immutable as $$ select ('00000000-0000-0000-0000-00000000000'||u)::uuid $$;
create or replace function as_user(u text) returns void language plpgsql as $$ begin
  perform set_config('request.jwt.claim.sub', case when u='anon' then '' else uid_of(u)::text end, false);
  perform set_config('role', case when u='anon' then 'anon' else 'authenticated' end, false); end $$;
create or replace function ok(cond boolean, label text) returns void language plpgsql as $$ begin
  if cond is not true then raise exception 'FAILED: %', label; end if; end $$;
create or replace function denied(q text, label text, expect text default null) returns void language plpgsql as $$
begin
  begin execute q; exception when others then
    if expect is not null and sqlerrm not like '%'||expect||'%' then raise exception 'FAILED: % (unexpected error: %)', label, sqlerrm; end if;
    return; end;
  raise exception 'FAILED (was allowed): %', label; end $$;
grant execute on function uid_of(text), as_user(text), ok(boolean,text), denied(text,text,text) to public;
insert into auth.users(id,email,raw_user_meta_data) values
  (uid_of('a'),'admin@t','{"full_name":"Admin"}'),(uid_of('b'),'w@t','{"account_type":"writer","full_name":"أحمد الكاتب"}'),
  (uid_of('c'),'com@t','{}'),(uid_of('d'),'r@t','{"account_type":"admin"}'),(uid_of('e'),'p@t','{}');
select bootstrap_first_admin('admin@t');
