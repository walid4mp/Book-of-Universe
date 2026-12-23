-- Independent of the earlier files: its own people.
insert into auth.users(id,email,raw_user_meta_data) values (uid_of('7'),'boss@t','{}'),(uid_of('8'),'author@t','{"account_type":"writer"}'),(uid_of('9'),'judge@t','{}');
insert into user_roles(user_id,role) values (uid_of('7'),'admin'),(uid_of('8'),'admin'),(uid_of('9'),'committee');
select as_user('8');
insert into books(id,author_id,title,status) values('10000000-0000-0000-0000-0000000000f8',auth.uid(),'رواية','draft');
insert into chapters(book_id,title,content,position) values('10000000-0000-0000-0000-0000000000f8','1','نص',1);
select submit_book_for_review('10000000-0000-0000-0000-0000000000f8','ملاحظة');
select ok((select count(*)=0 from my_notifications() where type='new_submission'),'the author is not told about their own work');
insert into reports(reporter_id,target_type,target_id,reason) values(auth.uid(),'book','10000000-0000-0000-0000-0000000000f8','سبب البلاغ');
insert into reports(reporter_id,target_type,target_id,reason) values(auth.uid(),'ai',auth.uid(),'offensive: نص');
select as_user('7'); select ok((select count(*)=1 from my_notifications() where type='new_submission' and title='رواية'),'admin told of a submission');
select ok((select count(*)=2 from my_notifications() where type='new_report'),'admin told of reports, AI answers included');
select as_user('9'); select ok((select count(*)=1 from my_notifications() where type='new_submission'),'committee told of a submission');
select ok((select count(*)=0 from my_notifications() where type='new_report'),'reports stay with admins');
select denied('select notify_team()','direct call');
reset role;
