-- Performance only: who may read or write what does not change. No data is touched.

-- 1. In row policies, evaluate the caller once per query instead of once per row.
do $$
declare p record; q text; c text;
  function_calls constant text := '(auth\.uid|is_admin|is_committee|is_active_user)\(\)';
begin
  for p in select tablename, policyname, qual, with_check from pg_policies
           where schemaname = 'public' and coalesce(qual,'') || coalesce(with_check,'') ~ function_calls
             and coalesce(qual,'') || coalesce(with_check,'') !~ 'SELECT (auth\.uid|is_admin|is_committee|is_active_user)\(\)' loop
    q := regexp_replace(p.qual, function_calls, '(select \1())', 'g');
    c := regexp_replace(p.with_check, function_calls, '(select \1())', 'g');
    execute format('alter policy %I on public.%I', p.policyname, p.tablename)
      || coalesce(' using (' || q || ')', '') || coalesce(' with check (' || c || ')', '');
  end loop;
end $$;

-- 2. Index every foreign key that has none (joins, and cascades when an account or book is deleted).
do $$
declare f record;
begin
  for f in
    select c.conrelid::regclass as tbl, r.relname, string_agg(quote_ident(a.attname), ', ' order by k.ord) as cols,
           string_agg(a.attname, '_' order by k.ord) as suffix
    from pg_constraint c join pg_class r on r.oid = c.conrelid
    cross join unnest(c.conkey) with ordinality k(att, ord)
    join pg_attribute a on a.attrelid = c.conrelid and a.attnum = k.att
    where c.contype = 'f' and c.connamespace = 'public'::regnamespace
      and not exists (select 1 from pg_index i where i.indrelid = c.conrelid and i.indpred is null
                      and (i.indkey::int2[])[0:cardinality(c.conkey) - 1] = c.conkey)
    group by c.oid, c.conrelid, r.relname
  loop
    execute format('create index if not exists %I on %s (%s)', left(f.relname || '_' || f.suffix, 56) || '_fk_idx', f.tbl, f.cols);
  end loop;
end $$;
