select ok(array(select role::text from user_roles where user_id=uid_of('d')) = array['reader'], 'sign-up metadata cannot grant admin');
select as_user('a'); select admin_set_role(uid_of('c'),'committee',true);
-- writer: forged fields are reset
select as_user('b');
insert into books(id,author_id,title,category_id,is_featured,read_count,is_free,status) values
 ('10000000-0000-0000-0000-000000000001',auth.uid(),'أسرارُ الكَوْن',1,true,9999,false,'published');
select ok((select not is_featured and read_count=0 and status='draft' and author_name='أحمد الكاتب' from books), 'forged insert fields reset');
select denied($$update books set status='published'$$,'writer cannot self-publish','status_change');
select denied($$select submit_book_for_review('10000000-0000-0000-0000-000000000001')$$,'empty book rejected','chapter_required');
insert into chapters(book_id,position,title,content) values
 ('10000000-0000-0000-0000-000000000001',1,'الأول','كان يا ما كان'),('10000000-0000-0000-0000-000000000001',2,'الثاني','نص مدفوع');
select ok((select word_count=4 from chapters where position=1),'word count');
select submit_book_for_review('10000000-0000-0000-0000-000000000001','ملاحظة');
select denied($$update books set title='swapped'$$,'content frozen after submission','book_locked');
-- committee
select as_user('d'); select denied($$select committee_claim_submission((select id from book_submissions))$$,'reader cannot claim');
select as_user('c'); select ok((select count(*)=1 from admin_list_submissions()),'queue visible');
select committee_claim_submission((select id from book_submissions));
select ok((select status='under_review' from books),'claimed');
select committee_decide((select id from book_submissions),'approve','عمل جيد');
select ok((select report='عمل جيد' and decision='approve' from editorial_reviews),'report stored');
select as_user('b'); select publish_approved_book('10000000-0000-0000-0000-000000000001');
select ok((select status='published' and published_at is not null from books),'published');
select ok((select count(*)=1 from my_notifications() where type='review_approve'),'author notified');
-- ratings and reads
select as_user('d');
insert into reviews(book_id,user_id,rating,body) values('10000000-0000-0000-0000-000000000001',auth.uid(),4,'جميل');
select save_progress('10000000-0000-0000-0000-000000000001',null,null,3,12.5); select save_progress('10000000-0000-0000-0000-000000000001',null,null,9,40);
select ok((select rating_avg=4 and rating_count=1 and read_count=1 from books),'rating updates; one read per day');
select ok((select percent=40 from reading_progress),'progress saved');
select ok((reading_stats()->>'days_30')::int=1,'stats');
select ok(jsonb_array_length(home_feed()->'continue')=1 and jsonb_array_length(home_feed()->'categories')=12,'home feed');
-- Arabic-insensitive and typo-tolerant search
select ok((select count(*)=1 from search_books('اسرار الكون')),'diacritics/alef-insensitive');
select ok((select count(*)=1 from search_books('احمد')),'author search');
select ok((select count(*)=0 from search_books('%')),'wildcards escaped');
select ok((select count(*)=0 from search_books('', p_free => true)),'filter');
reset role;
