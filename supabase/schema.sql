-- Dipali Scooty Classes: initial database schema
-- Safe to run once in Supabase SQL Editor. RLS is enabled on every application table.

create extension if not exists pgcrypto;

create table if not exists public.students (
  id uuid primary key default gen_random_uuid(),
  full_name text not null,
  phone text,
  address text,
  admission_date date not null default current_date,
  course_type text not null check (course_type in ('2_wheeler','4_wheeler')),
  duration_months integer not null default 1 check (duration_months > 0),
  total_fee numeric(12,2) not null default 0 check (total_fee >= 0),
  assigned_trainer_user_id uuid,
  training_start_date date,
  training_end_date date,
  status text not null default 'active' check (status in ('active','completed','paused','cancelled')),
  notes text,
  created_at timestamptz not null default now()
);

create table if not exists public.profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null default '',
  role text not null default 'student' check (role in ('owner','trainer','student')),
  student_id uuid references public.students(id) on delete set null,
  vehicle_types text[] not null default '{}',
  created_at timestamptz not null default now()
);

alter table public.students
  add constraint students_assigned_trainer_fk
  foreign key (assigned_trainer_user_id) references public.profiles(user_id) on delete set null;

create table if not exists public.payments (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.students(id) on delete cascade,
  amount numeric(12,2) not null check (amount > 0),
  income_type text not null default 'course_fee' check (income_type in ('course_fee','licence_service')),
  payment_method text not null default 'cash' check (payment_method in ('cash','upi','bank')),
  payment_date date not null default current_date,
  note text,
  received_by uuid references public.profiles(user_id) on delete set null,
  created_at timestamptz not null default now()
);

create table if not exists public.expenses (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  category text not null default 'other',
  amount numeric(12,2) not null check (amount > 0),
  expense_date date not null default current_date,
  note text,
  created_by uuid references public.profiles(user_id) on delete set null,
  created_at timestamptz not null default now()
);

create table if not exists public.training_sessions (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.students(id) on delete cascade,
  trainer_user_id uuid not null references public.profiles(user_id) on delete restrict,
  session_date date not null,
  start_time time,
  end_time time,
  vehicle_type text not null check (vehicle_type in ('2_wheeler','4_wheeler')),
  status text not null default 'scheduled' check (status in ('scheduled','completed','cancelled')),
  progress_notes text,
  created_at timestamptz not null default now()
);

create table if not exists public.attendance (
  id uuid primary key default gen_random_uuid(),
  session_id uuid not null unique references public.training_sessions(id) on delete cascade,
  student_id uuid not null references public.students(id) on delete cascade,
  trainer_user_id uuid not null references public.profiles(user_id) on delete restrict,
  attendance_status text not null check (attendance_status in ('present','absent','rescheduled')),
  note text,
  marked_at timestamptz not null default now()
);

create table if not exists public.licence_applications (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.students(id) on delete cascade,
  learning_status text not null default 'not_started' check (learning_status in ('not_started','pending','approved','rejected','completed')),
  permanent_status text not null default 'not_started' check (permanent_status in ('not_started','pending','approved','rejected','completed')),
  rto_appointment_date date,
  test_date date,
  documents jsonb not null default '{}'::jsonb,
  service_fee numeric(12,2) not null default 0 check (service_fee >= 0),
  notes text,
  updated_at timestamptz not null default now()
);

create table if not exists public.notices (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  body text not null,
  published boolean not null default true,
  created_by uuid references public.profiles(user_id) on delete set null,
  created_at timestamptz not null default now()
);

create index if not exists students_trainer_idx on public.students(assigned_trainer_user_id);
create index if not exists payments_student_date_idx on public.payments(student_id, payment_date desc);
create index if not exists expenses_date_idx on public.expenses(expense_date desc);
create index if not exists sessions_trainer_date_idx on public.training_sessions(trainer_user_id, session_date);
create index if not exists sessions_student_date_idx on public.training_sessions(student_id, session_date);

-- Security helper functions use a fixed search_path to avoid object-shadowing risks.
create or replace function public.is_school_owner()
returns boolean
language sql
stable
security definer
set search_path = public, auth
as $$
  select exists (
    select 1 from public.profiles p
    where p.user_id = auth.uid() and p.role = 'owner'
  );
$$;

create or replace function public.is_assigned_trainer(p_student_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public, auth
as $$
  select exists (
    select 1 from public.students s
    where s.id = p_student_id and s.assigned_trainer_user_id = auth.uid()
  );
$$;

create or replace function public.is_linked_student(p_student_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public, auth
as $$
  select exists (
    select 1 from public.profiles p
    where p.user_id = auth.uid() and p.role = 'student' and p.student_id = p_student_id
  );
$$;

create or replace function public.can_access_student(p_student_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public, auth
as $$
  select public.is_school_owner()
      or public.is_assigned_trainer(p_student_id)
      or public.is_linked_student(p_student_id);
$$;

-- New signups receive a restricted student profile by default.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public, auth
as $$
begin
  insert into public.profiles (user_id, full_name, role)
  values (new.id, coalesce(new.raw_user_meta_data ->> 'full_name', ''), 'student')
  on conflict (user_id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
after insert on auth.users
for each row execute procedure public.handle_new_user();

-- Enable row-level security.
alter table public.profiles enable row level security;
alter table public.students enable row level security;
alter table public.payments enable row level security;
alter table public.expenses enable row level security;
alter table public.training_sessions enable row level security;
alter table public.attendance enable row level security;
alter table public.licence_applications enable row level security;
alter table public.notices enable row level security;

-- Profiles: users can see their own profile; owners can administer all profiles.
drop policy if exists "profiles_read_self_or_owner" on public.profiles;
create policy "profiles_read_self_or_owner" on public.profiles
for select to authenticated
using (user_id = auth.uid() or public.is_school_owner());

drop policy if exists "profiles_owner_manage" on public.profiles;
create policy "profiles_owner_manage" on public.profiles
for all to authenticated
using (public.is_school_owner())
with check (public.is_school_owner());

-- Students: owners manage all; trainers see assigned students; students see their own record.
drop policy if exists "students_owner_manage" on public.students;
create policy "students_owner_manage" on public.students
for all to authenticated
using (public.is_school_owner())
with check (public.is_school_owner());

drop policy if exists "students_trainer_read_assigned" on public.students;
create policy "students_trainer_read_assigned" on public.students
for select to authenticated
using (assigned_trainer_user_id = auth.uid());

drop policy if exists "students_student_read_self" on public.students;
create policy "students_student_read_self" on public.students
for select to authenticated
using (public.is_linked_student(id));

-- Payments: owners manage; trainers and students can only read linked records.
drop policy if exists "payments_owner_manage" on public.payments;
create policy "payments_owner_manage" on public.payments
for all to authenticated
using (public.is_school_owner())
with check (public.is_school_owner());

drop policy if exists "payments_trainer_read_assigned" on public.payments;
create policy "payments_trainer_read_assigned" on public.payments
for select to authenticated
using (public.is_assigned_trainer(student_id));

drop policy if exists "payments_student_read_self" on public.payments;
create policy "payments_student_read_self" on public.payments
for select to authenticated
using (public.is_linked_student(student_id));

-- Expenses are private to owners.
drop policy if exists "expenses_owner_manage" on public.expenses;
create policy "expenses_owner_manage" on public.expenses
for all to authenticated
using (public.is_school_owner())
with check (public.is_school_owner());

-- Training sessions: owners manage; assigned trainer manages their sessions; student reads own sessions.
drop policy if exists "sessions_owner_manage" on public.training_sessions;
create policy "sessions_owner_manage" on public.training_sessions
for all to authenticated
using (public.is_school_owner())
with check (public.is_school_owner());

drop policy if exists "sessions_trainer_manage_assigned" on public.training_sessions;
create policy "sessions_trainer_manage_assigned" on public.training_sessions
for all to authenticated
using (trainer_user_id = auth.uid() and public.is_assigned_trainer(student_id))
with check (trainer_user_id = auth.uid() and public.is_assigned_trainer(student_id));

drop policy if exists "sessions_student_read_self" on public.training_sessions;
create policy "sessions_student_read_self" on public.training_sessions
for select to authenticated
using (public.is_linked_student(student_id));

-- Attendance: owners manage; assigned trainer manages; student reads own.
drop policy if exists "attendance_owner_manage" on public.attendance;
create policy "attendance_owner_manage" on public.attendance
for all to authenticated
using (public.is_school_owner())
with check (public.is_school_owner());

drop policy if exists "attendance_trainer_manage_assigned" on public.attendance;
create policy "attendance_trainer_manage_assigned" on public.attendance
for all to authenticated
using (trainer_user_id = auth.uid() and public.is_assigned_trainer(student_id))
with check (trainer_user_id = auth.uid() and public.is_assigned_trainer(student_id));

drop policy if exists "attendance_student_read_self" on public.attendance;
create policy "attendance_student_read_self" on public.attendance
for select to authenticated
using (public.is_linked_student(student_id));

-- Licence / RTO records: owners manage; trainer and student read only their linked records.
drop policy if exists "licence_owner_manage" on public.licence_applications;
create policy "licence_owner_manage" on public.licence_applications
for all to authenticated
using (public.is_school_owner())
with check (public.is_school_owner());

drop policy if exists "licence_trainer_read_assigned" on public.licence_applications;
create policy "licence_trainer_read_assigned" on public.licence_applications
for select to authenticated
using (public.is_assigned_trainer(student_id));

drop policy if exists "licence_student_read_self" on public.licence_applications;
create policy "licence_student_read_self" on public.licence_applications
for select to authenticated
using (public.is_linked_student(student_id));

-- Published notices are visible to signed-in users; owners manage notices.
drop policy if exists "notices_authenticated_read" on public.notices;
create policy "notices_authenticated_read" on public.notices
for select to authenticated
using (published = true or public.is_school_owner());

drop policy if exists "notices_owner_manage" on public.notices;
create policy "notices_owner_manage" on public.notices
for all to authenticated
using (public.is_school_owner())
with check (public.is_school_owner());

grant usage on schema public to authenticated;
grant select, insert, update, delete on public.profiles, public.students, public.payments,
  public.expenses, public.training_sessions, public.attendance, public.licence_applications,
  public.notices to authenticated;
grant execute on function public.is_school_owner() to authenticated;
grant execute on function public.is_assigned_trainer(uuid) to authenticated;
grant execute on function public.is_linked_student(uuid) to authenticated;
grant execute on function public.can_access_student(uuid) to authenticated;
