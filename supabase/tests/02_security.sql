-- premium access
select as_user('anon');
select ok((select count(*)=1 from chapters),'anon sees preview chapter only');
select ok((select bool_or(is_locked) and count(*)=2 from book_chapters('10000000-0000-0000-0000-000000000001')),'toc lists locked');
select ok(not can_read_book('10000000-0000-0000-0000-000000000001'),'anon no full access');
select denied('select fcm_token from profiles','fcm_token hidden'); select denied('select status from profiles','status hidden');
select denied('select * from device_tokens','device tokens hidden'); select denied('select my_account()','anon rpc');
select ok((select count(*)=5 from (select id,display_name from profiles) x),'public profile columns readable');
select as_user('e'); select ok((select count(*)=1 from chapters),'free user limited');
select denied($$select admin_grant_subscription(auth.uid(),'pro_monthly',30)$$,'self-grant','admin_only');
select denied($$insert into user_subscriptions(user_id,plan_id,provider,product_id,status) values(auth.uid(),'pro_monthly','admin_grant','x','active')$$,'forge subscription');
select denied($$insert into user_roles values(auth.uid(),'admin')$$,'forge role');
select denied($$select consume_ai_quota(auth.uid())$$,'quota fn private'); select denied($$select increment_read_count('10000000-0000-0000-0000-000000000001')$$,'counter private');
select denied($$select has_premium(auth.uid())$$,'has_premium private'); select denied($$select admin_stats()$$,'stats','admin_only');
select denied($$select * from admin_list_users()$$,'list users','admin_only'); select denied($$select admin_send_notification('x','y')$$,'send','admin_only');
select denied($$insert into notifications(type,title) values('x','y')$$,'forge notification');
select denied($$update reviews set is_hidden=false$$,'moderation column');
update books set is_featured=true; update profiles set display_name='hacked' where id<>auth.uid();
select ok((select not bool_or(is_featured) from books),'cannot edit others books');
select ok((select count(*)=0 from profiles where display_name='hacked'),'cannot edit others profile');
select ok((select count(*)=0 from admin_audit_log),'audit hidden');
-- bookmarks are private
insert into bookmarks(user_id,book_id,note,kind) values(auth.uid(),'10000000-0000-0000-0000-000000000001','سري','note');
select as_user('d'); select ok((select count(*)=0 from bookmarks),'notes private');
select denied($$insert into bookmarks(user_id,book_id) values(uid_of('e'),'10000000-0000-0000-0000-000000000001')$$,'write as other');
-- premium grant, cancel-but-not-expired, expiry
select as_user('a'); select admin_grant_subscription(uid_of('e'),'plus_monthly',30);
select as_user('e'); select ok((select count(*)=2 from chapters),'premium reads all'); select ok((my_account()->>'is_premium')::boolean,'account premium');
reset role; update user_subscriptions set status='canceled'; select as_user('e'); select ok((select count(*)=2 from chapters),'canceled keeps access until expiry');
reset role; select ok((select plan_id='plus_monthly' and allowed from consume_ai_quota(uid_of('e'))),'paid quota');
update user_subscriptions set expires_at=now()-interval '1 hour'; select as_user('e'); select ok((select count(*)=1 from chapters),'expired loses access');
-- quota
reset role; update monetization_settings set free_ai_daily_limit=2;
select consume_ai_quota(uid_of('d')); select ok((select allowed from consume_ai_quota(uid_of('d'))),'2nd'); select ok((select not allowed from consume_ai_quota(uid_of('d'))),'3rd blocked');
select refund_ai_quota(uid_of('d')); select ok((select allowed from consume_ai_quota(uid_of('d'))),'refund');
-- suspension
select as_user('a'); select denied($$select admin_set_account_status(auth.uid(),'banned')$$,'self ban'); select admin_set_account_status(uid_of('d'),'suspended');
select as_user('d'); select denied($$select save_progress('10000000-0000-0000-0000-000000000001')$$,'suspended','unauthorized');
select denied($$insert into reports(reporter_id,target_type,target_id,reason) values(auth.uid(),'book',gen_random_uuid(),'spam')$$,'suspended cannot report');
select as_user('a'); select admin_set_account_status(uid_of('d'),'active');
-- messages: the recipient may only mark as read
select as_user('b'); insert into messages(sender_id,recipient_id,body) values(auth.uid(),uid_of('d'),'hi');
select as_user('d'); update messages set read_at=now(); select denied($$update messages set body='forged'$$,'edit message');
-- blocking and reporting a person, as Google Play requires
select as_user('d'); insert into blocks(blocker_id,blocked_id) values(auth.uid(),uid_of('b')); insert into blocks(blocker_id,blocked_id) values(auth.uid(),uid_of('b')) on conflict(blocker_id,blocked_id) do update set blocker_id=excluded.blocker_id,blocked_id=excluded.blocked_id;
select ok((select count(*)=1 from blocks),'block is kept once'); insert into reports(reporter_id,target_type,target_id,reason) values(auth.uid(),'user',uid_of('b'),'offensive: «أحمد»');
select denied($$insert into blocks(blocker_id,blocked_id) values(uid_of('e'),uid_of('b'))$$,'block in another name');
select as_user('b'); select ok((select count(*)=0 from blocks),'the blocked person is not told');
select as_user('d'); delete from blocks; select ok((select count(*)=0 from blocks),'unblock');
-- storage
select as_user('b');
insert into storage.objects(bucket_id,name) values('book-files',auth.uid()||'/a.pdf');
select denied($$insert into storage.objects(bucket_id,name) values('book-files',uid_of('d')||'/a.pdf')$$,'foreign folder');
select as_user('d'); select ok((select count(*)=0 from storage.objects),'private file hidden');
reset role;
