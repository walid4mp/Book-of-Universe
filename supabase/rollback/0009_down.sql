-- Reverts 0009. Existing AI reports stay; only new ones are refused (hence "not valid").
alter table reports drop constraint if exists reports_target_type_check;
alter table reports add constraint reports_target_type_check
  check (target_type in ('post','comment','book','user','message','review')) not valid;
