-- KAWN LIBRARY: subscriptions, entitlements and ads configuration
create table if not exists public.subscription_plans (
  id text primary key,
  name_ar text not null,
  name_fr text not null default '',
  name_en text not null default '',
  description_ar text not null default '',
  price_label text not null default '',
  billing_period text not null check (billing_period in ('month','year','lifetime')),
  google_play_product_id text unique,
  features jsonb not null default '[]'::jsonb,
  ai_monthly_limit integer not null default 30 check (ai_monthly_limit >= 0),
  removes_ads boolean not null default false,
  is_active boolean not null default true,
  sort_order integer not null default 0,
  updated_at timestamptz not null default now()
);

create table if not exists public.user_subscriptions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  plan_id text not null references public.subscription_plans(id),
  provider text not null check (provider in ('google_play','admin_grant')),
  product_id text not null,
  purchase_token text unique,
  status text not null check (status in ('pending','active','grace_period','canceled','expired','revoked')),
  started_at timestamptz,
  expires_at timestamptz,
  auto_renewing boolean not null default false,
  last_verified_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists user_subscriptions_user_status_idx on public.user_subscriptions(user_id,status,expires_at desc);

create table if not exists public.monetization_settings (
  id boolean primary key default true check (id),
  ads_enabled boolean not null default true,
  banner_ads_enabled boolean not null default true,
  interstitial_ads_enabled boolean not null default false,
  interstitial_frequency integer not null default 8 check (interstitial_frequency between 3 and 100),
  rewarded_ads_enabled boolean not null default false,
  free_ai_daily_limit integer not null default 10 check (free_ai_daily_limit between 0 and 1000),
  updated_at timestamptz not null default now()
);

insert into public.subscription_plans
(id,name_ar,name_fr,name_en,description_ar,price_label,billing_period,google_play_product_id,features,ai_monthly_limit,removes_ads,sort_order)
values
('free','مجاني','Gratuit','Free','الميزات الأساسية','مجاني','month',null,
 '["قراءة الكتب المجانية","الانضمام للمجتمع","مساعد AI بحدود يومية"]'::jsonb,30,false,0),
('plus_monthly','KAWN Plus','KAWN Plus','KAWN Plus','للقراء والكتّاب النشطين','يحدد في Google Play','month','kawn_plus_monthly',
 '["إزالة الإعلانات","حتى 1000 طلب AI شهرياً"]'::jsonb,1000,true,1),
('pro_monthly','KAWN Pro','KAWN Pro','KAWN Pro','للكتّاب المحترفين','يحدد في Google Play','month','kawn_pro_monthly',
 '["إزالة الإعلانات","حتى 5000 طلب AI شهرياً"]'::jsonb,5000,true,2),
('plus_yearly','KAWN Plus سنوي','KAWN Plus annuel','KAWN Plus Yearly','اشتراك سنوي','يحدد في Google Play','year','kawn_plus_yearly',
 '["إزالة الإعلانات","حتى 1000 طلب AI شهرياً"]'::jsonb,1000,true,3),
('pro_yearly','KAWN Pro سنوي','KAWN Pro annuel','KAWN Pro Yearly','اشتراك سنوي احترافي','يحدد في Google Play','year','kawn_pro_yearly',
 '["إزالة الإعلانات","حتى 5000 طلب AI شهرياً"]'::jsonb,5000,true,4)
on conflict (id) do update set name_ar=excluded.name_ar,features=excluded.features,ai_monthly_limit=excluded.ai_monthly_limit,removes_ads=excluded.removes_ads,updated_at=now();

insert into public.monetization_settings(id) values (true) on conflict (id) do nothing;

alter table public.subscription_plans enable row level security;
alter table public.user_subscriptions enable row level security;
alter table public.monetization_settings enable row level security;

drop policy if exists "Anyone can read active plans" on public.subscription_plans;
create policy "Anyone can read active plans" on public.subscription_plans for select to anon, authenticated using (is_active = true);
drop policy if exists "Users read own subscriptions" on public.user_subscriptions;
create policy "Users read own subscriptions" on public.user_subscriptions for select to authenticated using ((select auth.uid()) = user_id);
drop policy if exists "Read public monetization settings" on public.monetization_settings;
create policy "Read public monetization settings" on public.monetization_settings for select to anon, authenticated using (id = true);
revoke insert,update,delete on public.subscription_plans from anon,authenticated;
revoke insert,update,delete on public.user_subscriptions from anon,authenticated;
revoke insert,update,delete on public.monetization_settings from anon,authenticated;
grant select on public.subscription_plans, public.monetization_settings to anon,authenticated;
grant select on public.user_subscriptions to authenticated;

create table if not exists public.ai_usage_daily (
  user_id uuid not null references public.profiles(id) on delete cascade,
  usage_date date not null default current_date,
  request_count integer not null default 0 check (request_count >= 0),
  primary key (user_id, usage_date)
);
alter table public.ai_usage_daily enable row level security;
revoke all on public.ai_usage_daily from anon,authenticated;

-- Atomic quota consumption. Only the trusted backend service role may call this function.
create or replace function public.consume_ai_quota(p_user_id uuid)
returns table(allowed boolean, used integer, quota integer, plan_id text, period text)
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_plan text;
  v_quota integer;
  v_period text;
  v_used integer;
  v_ads boolean;
begin
  perform pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));
  select s.plan_id, p.ai_monthly_limit into v_plan, v_quota
  from user_subscriptions s join subscription_plans p on p.id=s.plan_id
  where s.user_id=p_user_id and s.status in ('active','grace_period')
    and (s.expires_at is null or s.expires_at > now())
  order by s.expires_at desc nulls last limit 1;
  if v_plan is null then
    select free_ai_daily_limit into v_quota from monetization_settings where id=true;
    v_plan := 'free'; v_period := 'day';
    if greatest(coalesce(v_quota,10),0) = 0 then
      select coalesce(request_count,0) into v_used from ai_usage_daily where user_id=p_user_id and usage_date=current_date;
      return query select false,coalesce(v_used,0),0,v_plan,v_period; return;
    end if;
    insert into ai_usage_daily(user_id,usage_date,request_count) values(p_user_id,current_date,1)
      on conflict(user_id,usage_date) do update set request_count=ai_usage_daily.request_count+1
      where ai_usage_daily.request_count < greatest(coalesce(v_quota,10),0)
      returning request_count into v_used;
    if v_used is null then
      select request_count into v_used from ai_usage_daily where user_id=p_user_id and usage_date=current_date;
      return query select false, coalesce(v_used,0), greatest(coalesce(v_quota,10),0), v_plan, v_period; return;
    end if;
  else
    v_period := 'month';
    select coalesce(sum(request_count),0)::integer into v_used from ai_usage_daily
      where user_id=p_user_id and usage_date >= date_trunc('month',current_date)::date;
    if v_used >= greatest(coalesce(v_quota,0),0) then
      return query select false,v_used,greatest(coalesce(v_quota,0),0),v_plan,v_period; return;
    end if;
    insert into ai_usage_daily(user_id,usage_date,request_count) values(p_user_id,current_date,1)
      on conflict(user_id,usage_date) do update set request_count=ai_usage_daily.request_count+1;
    v_used := v_used + 1;
  end if;
  return query select true,coalesce(v_used,0),greatest(coalesce(v_quota,0),0),v_plan,v_period;
end;
$$;
revoke all on function public.consume_ai_quota(uuid) from public, anon, authenticated;
grant execute on function public.consume_ai_quota(uuid) to service_role;
