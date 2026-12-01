-- KAWN LIBRARY — المرحلة 1: دوال سير العمل (RPC) — الصلاحيات تُفرض هنا في الخادم

-- ===== إنشاء المدير الأول: يُنفَّذ يدوياً من SQL Editor فقط (لا يُستدعى من التطبيق) =====
-- بعد تسجيل حسابك في التطبيق، شغّل:  select bootstrap_first_admin('your@email.com');
create or replace function bootstrap_first_admin(admin_email text) returns text
language plpgsql security definer set search_path = public as $$
declare uid uuid;
begin
  if exists (select 1 from user_roles where role = 'admin') then
    raise exception 'يوجد مدير بالفعل. استخدم لوحة الإدارة لمنح الصلاحيات.';
  end if;
  select id into uid from auth.users where lower(email) = lower(admin_email);
  if uid is null then raise exception 'لا يوجد مستخدم بهذا البريد'; end if;
  insert into user_roles (user_id, role) values (uid,'admin') on conflict do nothing;
  insert into admin_audit_log (admin_id, action, target_type, target_id)
    values (uid,'bootstrap_first_admin','user',uid::text);
  return 'تم تعيين المدير الأول';
end $$;
revoke all on function bootstrap_first_admin(text) from public, anon, authenticated;

-- ===== إرسال كتاب للجنة =====
create or replace function submit_book_for_review(p_book_id uuid, p_note text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare b books; sid uuid;
begin
  select * into b from books where id = p_book_id and author_id = auth.uid();
  if not found then raise exception 'الكتاب غير موجود أو لا تملكه'; end if;
  if b.status not in ('draft','revision_required') then raise exception 'لا يمكن إرسال هذا الكتاب في حالته الحالية'; end if;
  if not exists (select 1 from chapters where book_id = p_book_id) then raise exception 'أضف فصلاً واحداً على الأقل'; end if;
  update books set status = 'submitted' where id = p_book_id;
  insert into book_submissions (book_id, submitted_by, author_note) values (p_book_id, auth.uid(), p_note)
    returning id into sid;
  return sid;
end $$;

-- ===== اللجنة: استلام عمل للمراجعة =====
create or replace function committee_claim_submission(p_submission_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare s book_submissions;
begin
  if not is_committee() then raise exception 'للجنة فقط'; end if;
  select * into s from book_submissions where id = p_submission_id;
  if s.status <> 'submitted' then raise exception 'العمل ليس بانتظار المراجعة'; end if;
  update book_submissions set status='under_review', assigned_to=auth.uid(), updated_at=now() where id=s.id;
  update books set status='under_review' where id = s.book_id;
end $$;

-- ===== اللجنة: إصدار القرار =====
create or replace function committee_decide(p_submission_id uuid, p_decision review_decision, p_report text)
returns void language plpgsql security definer set search_path = public as $$
declare s book_submissions; new_status work_status; t text;
begin
  if not is_committee() then raise exception 'للجنة فقط'; end if;
  select * into s from book_submissions where id = p_submission_id;
  if s.status <> 'under_review' or s.assigned_to <> auth.uid() then
    raise exception 'يجب أن تكون المراجع المعيَّن لهذا العمل';
  end if;
  new_status := case p_decision when 'approve' then 'approved'
                                when 'reject' then 'rejected' else 'revision_required' end;
  update editorial_reviews set decision = p_decision, report = coalesce(p_report, report), updated_at = now()
    where submission_id = s.id and reviewer_id = auth.uid();
  update book_submissions set status = new_status, updated_at = now() where id = s.id;
  update books set status = new_status where id = s.book_id;
  select title into t from books where id = s.book_id;
  insert into notifications (user_id, type, title, body, data) values
    (s.submitted_by, 'review_'||p_decision::text, t,
     coalesce(p_report,''), jsonb_build_object('book_id', s.book_id, 'submission_id', s.id));
end $$;

-- ===== الكاتب: نشر عمل تمت الموافقة عليه =====
create or replace function publish_approved_book(p_book_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  update books set status='published', published_at = now()
   where id = p_book_id and author_id = auth.uid() and status = 'approved';
  if not found then raise exception 'يمكن نشر الأعمال الموافق عليها فقط'; end if;
end $$;

-- ===== الإدارة: دعوة عضو لجنة (تُعيد الرمز مرة واحدة؛ يُخزَّن الهاش فقط) =====
create or replace function admin_create_committee_invite(p_email text) returns text
language plpgsql security definer set search_path = public as $$
declare raw text := encode(gen_random_bytes(24),'hex');
begin
  if not is_admin() then raise exception 'للمدير فقط'; end if;
  insert into invitations (email, token_hash, invited_by)
    values (lower(p_email), encode(digest(raw,'sha256'),'hex'), auth.uid());
  insert into admin_audit_log (admin_id, action, target_type, details)
    values (auth.uid(),'invite_committee','invitation', jsonb_build_object('email', lower(p_email)));
  return raw;
end $$;

-- ===== المستخدم: قبول دعوة (البريد يجب أن يطابق حسابه) =====
create or replace function accept_committee_invite(p_token text) returns void
language plpgsql security definer set search_path = public as $$
declare inv invitations; my_email text;
begin
  select email into my_email from auth.users where id = auth.uid();
  select * into inv from invitations
   where token_hash = encode(digest(p_token,'sha256'),'hex') and status='pending' and expires_at > now();
  if not found then raise exception 'دعوة غير صالحة أو منتهية'; end if;
  if lower(inv.email) <> lower(my_email) then raise exception 'هذه الدعوة لحساب آخر'; end if;
  insert into user_roles (user_id, role, granted_by) values (auth.uid(),'committee', inv.invited_by) on conflict do nothing;
  insert into committee_members (user_id) values (auth.uid()) on conflict (user_id) do update set is_active = true;
  update invitations set status='accepted', accepted_by=auth.uid() where id = inv.id;
end $$;

-- ===== الإدارة: إيقاف/حظر حساب أو منح/سحب دور =====
create or replace function admin_set_account_status(p_user uuid, p_status account_status) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'للمدير فقط'; end if;
  update profiles set status = p_status where id = p_user;
  if p_status <> 'active' then update committee_members set is_active=false where user_id = p_user; end if;
  insert into admin_audit_log (admin_id, action, target_type, target_id, details)
    values (auth.uid(),'set_status','user',p_user::text, jsonb_build_object('status',p_status));
end $$;

create or replace function admin_set_role(p_user uuid, p_role app_role, p_grant boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'للمدير فقط'; end if;
  if p_grant then
    insert into user_roles (user_id, role, granted_by) values (p_user,p_role,auth.uid()) on conflict do nothing;
  else
    delete from user_roles where user_id = p_user and role = p_role;
  end if;
  insert into admin_audit_log (admin_id, action, target_type, target_id, details)
    values (auth.uid(),'set_role','user',p_user::text, jsonb_build_object('role',p_role,'grant',p_grant));
end $$;

-- ===== زيادة عدّاد القراءة =====
create or replace function increment_read_count(p_book_id uuid) returns void
language sql security definer set search_path = public as $$
  update books set read_count = read_count + 1 where id = p_book_id and status = 'published';
$$;

grant execute on function submit_book_for_review, committee_claim_submission, committee_decide,
  publish_approved_book, admin_create_committee_invite, accept_committee_invite,
  admin_set_account_status, admin_set_role, increment_read_count to authenticated;
