-- Reverts 0007. Loses no data.
do $$
declare p record; pat constant text := '\( SELECT (auth\.uid|is_admin|is_committee|is_active_user)\(\) AS \w+\)';
begin
  for p in select tablename, policyname, qual, with_check from pg_policies
           where schemaname = 'public' and policyname <> 'Users read own subscriptions' and coalesce(qual,'') || coalesce(with_check,'') ~ pat loop
    execute format('alter policy %I on public.%I', p.policyname, p.tablename)
      || coalesce(' using (' || regexp_replace(p.qual, pat, '\1()', 'g') || ')', '')
      || coalesce(' with check (' || regexp_replace(p.with_check, pat, '\1()', 'g') || ')', '');
  end loop;
  for p in select indexname from pg_indexes where schemaname = 'public' and indexname like '%\_fk\_idx' loop
    execute format('drop index public.%I', p.indexname);
  end loop;
end $$;
