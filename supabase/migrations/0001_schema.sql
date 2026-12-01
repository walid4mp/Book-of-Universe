-- KAWN LIBRARY | مكتبة الكون — المرحلة 1: المخطط (Schema)
-- شغّل الملفات بالترتيب: 0001 ثم 0002 ثم 0003

create extension if not exists "pgcrypto";
create extension if not exists "pg_trgm";

-- ========== الأنواع ==========
create type app_role as enum ('reader', 'writer', 'committee', 'admin');
create type work_status as enum
  ('draft','submitted','under_review','revision_required','approved','published','rejected');
create type review_decision as enum ('approve','reject','revision_required');
create type invitation_status as enum ('pending','accepted','revoked','expired');
create type report_status as enum ('open','reviewing','resolved','dismissed');
create type account_status as enum ('active','suspended','banned');

-- ========== الملفات الشخصية ==========
create table profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  username text unique check (username ~ '^[a-zA-Z0-9_]{3,30}$'),
  display_name text not null default '',
  bio text default '',
  avatar_url text,
  cover_url text,
  language text not null default 'ar' check (language in ('ar','fr','en')),
  status account_status not null default 'active',
  fcm_token text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- الأدوار في جدول منفصل: لا يستطيع المستخدم تعديله أبداً من التطبيق
create table user_roles (
  user_id uuid not null references profiles(id) on delete cascade,
  role app_role not null,
  granted_by uuid references profiles(id),
  created_at timestamptz not null default now(),
  primary key (user_id, role)
);

create table categories (
  id serial primary key,
  slug text unique not null,
  name_ar text not null,
  name_fr text not null,
  name_en text not null,
  sort_order int not null default 0,
  is_active boolean not null default true
);

-- ========== الكتب ==========
create table books (
  id uuid primary key default gen_random_uuid(),
  author_id uuid not null references profiles(id) on delete cascade,
  title text not null,
  description text default '',
  cover_url text,
  category_id int references categories(id),
  language text not null default 'ar' check (language in ('ar','fr','en')),
  tags text[] not null default '{}',
  status work_status not null default 'draft',
  is_free boolean not null default true,
  is_featured boolean not null default false,
  is_editors_pick boolean not null default false,
  is_book_of_week boolean not null default false,
  read_count bigint not null default 0,
  rating_avg numeric(3,2) not null default 0,
  rating_count int not null default 0,
  published_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index books_status_idx on books(status);
create index books_author_idx on books(author_id);
create index books_title_trgm on books using gin (title gin_trgm_ops);

create table chapters (
  id uuid primary key default gen_random_uuid(),
  book_id uuid not null references books(id) on delete cascade,
  position int not null,
  title text not null,
  content text not null default '',
  word_count int not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (book_id, position)
);

create table reading_progress (
  user_id uuid not null references profiles(id) on delete cascade,
  book_id uuid not null references books(id) on delete cascade,
  chapter_id uuid references chapters(id) on delete set null,
  char_offset int not null default 0,
  percent numeric(5,2) not null default 0,
  updated_at timestamptz not null default now(),
  primary key (user_id, book_id)
);

create table bookmarks (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references profiles(id) on delete cascade,
  book_id uuid not null references books(id) on delete cascade,
  chapter_id uuid references chapters(id) on delete cascade,
  char_offset int,
  note text,
  highlighted_text text,
  created_at timestamptz not null default now()
);

create table library_items (
  user_id uuid not null references profiles(id) on delete cascade,
  book_id uuid not null references books(id) on delete cascade,
  is_favorite boolean not null default false,
  created_at timestamptz not null default now(),
  primary key (user_id, book_id)
);

create table reviews (
  id uuid primary key default gen_random_uuid(),
  book_id uuid not null references books(id) on delete cascade,
  user_id uuid not null references profiles(id) on delete cascade,
  rating int not null check (rating between 1 and 5),
  body text default '',
  created_at timestamptz not null default now(),
  unique (book_id, user_id)
);

-- ========== المجتمع ==========
create table posts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references profiles(id) on delete cascade,
  body text not null,
  quote_book_id uuid references books(id) on delete set null,
  image_url text,
  is_hidden boolean not null default false,
  created_at timestamptz not null default now()
);

create table post_likes (
  post_id uuid not null references posts(id) on delete cascade,
  user_id uuid not null references profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (post_id, user_id)
);

create table comments (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references profiles(id) on delete cascade,
  post_id uuid references posts(id) on delete cascade,
  book_id uuid references books(id) on delete cascade,
  parent_id uuid references comments(id) on delete cascade,
  body text not null,
  is_hidden boolean not null default false,
  created_at timestamptz not null default now(),
  check ((post_id is not null)::int + (book_id is not null)::int = 1)
);

create table follows (
  follower_id uuid not null references profiles(id) on delete cascade,
  following_id uuid not null references profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (follower_id, following_id),
  check (follower_id <> following_id)
);

create table blocks (
  blocker_id uuid not null references profiles(id) on delete cascade,
  blocked_id uuid not null references profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  check (blocker_id <> blocked_id)
);

create table messages (
  id uuid primary key default gen_random_uuid(),
  sender_id uuid not null references profiles(id) on delete cascade,
  recipient_id uuid not null references profiles(id) on delete cascade,
  body text not null,
  read_at timestamptz,
  created_at timestamptz not null default now()
);
create index messages_pair_idx on messages(sender_id, recipient_id, created_at desc);

create table notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references profiles(id) on delete cascade, -- null = إشعار عام
  type text not null,
  title text not null,
  body text default '',
  data jsonb not null default '{}',
  read_at timestamptz,
  created_at timestamptz not null default now()
);

create table reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references profiles(id) on delete cascade,
  target_type text not null check (target_type in ('post','comment','book','user','message')),
  target_id uuid not null,
  reason text not null,
  status report_status not null default 'open',
  handled_by uuid references profiles(id),
  created_at timestamptz not null default now()
);

-- ========== لجنة المراجعة ==========
create table committee_members (
  user_id uuid primary key references profiles(id) on delete cascade,
  is_active boolean not null default true,
  joined_at timestamptz not null default now()
);

create table invitations (
  id uuid primary key default gen_random_uuid(),
  email text not null,
  token_hash text not null unique,      -- نخزّن الهاش فقط، لا الرمز نفسه
  status invitation_status not null default 'pending',
  invited_by uuid not null references profiles(id),
  expires_at timestamptz not null default now() + interval '7 days',
  accepted_by uuid references profiles(id),
  created_at timestamptz not null default now()
);

create table book_submissions (
  id uuid primary key default gen_random_uuid(),
  book_id uuid not null references books(id) on delete cascade,
  submitted_by uuid not null references profiles(id),
  status work_status not null default 'submitted',
  assigned_to uuid references profiles(id),
  author_note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table editorial_reviews (
  id uuid primary key default gen_random_uuid(),
  submission_id uuid not null references book_submissions(id) on delete cascade,
  reviewer_id uuid not null references profiles(id),
  decision review_decision,
  plot_score int check (plot_score between 1 and 10),
  characters_score int check (characters_score between 1 and 10),
  dialogue_score int check (dialogue_score between 1 and 10),
  language_notes text default '',
  report text default '',
  suggestions jsonb not null default '[]',  -- اقتراحات تصحيح؛ لا تُطبَّق إلا بموافقة الكاتب
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- ========== الإدارة ==========
create table admin_audit_log (
  id bigserial primary key,
  admin_id uuid references profiles(id),
  action text not null,
  target_type text,
  target_id text,
  details jsonb not null default '{}',
  created_at timestamptz not null default now()
);

create table app_settings (
  key text primary key,
  value jsonb not null,
  updated_at timestamptz not null default now()
);

-- بيانات أساسية (تصنيفات فقط، وليست بيانات وهمية)
insert into categories (slug,name_ar,name_fr,name_en,sort_order) values
 ('romance','الرومانسية','Romance','Romance',1),
 ('fantasy','الخيال','Fantasy','Fantasy',2),
 ('sci-fi','الخيال العلمي','Science-fiction','Sci-Fi',3),
 ('mystery','الغموض','Mystère','Mystery',4),
 ('horror','الرعب','Horreur','Horror',5),
 ('history','التاريخ','Histoire','History',6),
 ('philosophy','الفلسفة','Philosophie','Philosophy',7),
 ('self-development','التنمية البشرية','Développement personnel','Self-development',8),
 ('drama','الدراما','Drame','Drama',9),
 ('adventure','المغامرات','Aventure','Adventure',10),
 ('literature','الأدب','Littérature','Literature',11),
 ('poetry','الشعر','Poésie','Poetry',12);
