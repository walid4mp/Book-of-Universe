select as_user('a');
select ok((admin_stats()->>'users')::int=5 and (admin_stats()->>'books_published')::int=1 and jsonb_array_length(admin_stats()->'reads_by_day')=14,'stats');
select ok((select email='w@t' and 'writer'=any(roles) from admin_list_users('W@')),'user search');
insert into authors(id,name) values('20000000-0000-0000-0000-000000000001','ابن خلدون');
insert into books(id,author_id,title,catalog_author_id,category_id,status,format,file_path,rights) values
 ('10000000-0000-0000-0000-000000000002',auth.uid(),'المقدمة','20000000-0000-0000-0000-000000000001',1,'published','pdf',auth.uid()||'/m.pdf','public_domain');
select ok((select author_name='ابن خلدون' and published_at is not null from books where title='المقدمة'),'admin publishes directly');
update authors set name='عبد الرحمن بن خلدون'; select ok((select author_name='عبد الرحمن بن خلدون' from books where title='المقدمة'),'author rename propagates');
select ok((select count(*)>0 from admin_audit_log where target_type='books'),'audited');
select denied($$select admin_set_role(auth.uid(),'admin',false)$$,'self-demotion');
select admin_create_committee_invite('p@t') as tok \gset
select as_user('d'); select denied(format('select accept_committee_invite(%L)', :'tok'),'invite bound to e-mail');
select as_user('e'); select accept_committee_invite(:'tok'); select ok(is_committee(),'invite accepted');
-- broadcast: everyone sees it once and read state is per user
select as_user('a'); select admin_send_notification('صيانة','الليلة');
select as_user('d'); select ok(unread_notifications()>=1,'unread'); select mark_notifications_read(); select ok(unread_notifications()=0,'read');
select as_user('b'); select ok(unread_notifications()>=1,'still unread for others');
-- followers get one new-book notification
select as_user('d'); insert into follows values(auth.uid(),uid_of('a'));
select as_user('a'); insert into books(id,author_id,title,status) values('10000000-0000-0000-0000-000000000003',auth.uid(),'جديد','published');
update books set status='draft' where title='جديد'; update books set status='published' where title='جديد';
select as_user('d'); select ok((select count(*)=1 from my_notifications() where type='new_book'),'no duplicate');
reset role;
update user_subscriptions set status='active', auto_renewing=false, expires_at=now()+interval '1 day';
select enqueue_daily_notifications(); select ok(enqueue_daily_notifications()=0,'daily job idempotent');
select ok((select count(*)=1 from notifications where type='subscription_expiring'),'expiry notice');
-- moderation + account deletion for someone who moderated
select as_user('a'); select admin_set_hidden('review',(select id from reviews),true);
select as_user('b'); select ok((select count(*)=0 from reviews),'hidden review');
reset role; delete from auth.users where id=uid_of('c'); delete from auth.users where id=uid_of('a');
select ok((select count(*)=0 from profiles where id in (uid_of('a'),uid_of('c'))),'accounts deleted');
