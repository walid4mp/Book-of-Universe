-- Readers can report an AI answer (Google Play's AI-generated content policy). target_id is the reader.
alter table reports drop constraint if exists reports_target_type_check;
alter table reports add constraint reports_target_type_check
  check (target_type in ('post','comment','book','user','message','review','ai'));
