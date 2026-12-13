-- Driving skill progress feature (safe additive migration)
-- Existing student/profile links are reused: profiles.student_id.

create table if not exists public.student_skill_progress (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.students(id) on delete cascade,
  skill_key text not null,
  vehicle_type text not null check (vehicle_type in ('2_wheeler','4_wheeler')),
  progress_percent integer not null default 0 check (progress_percent between 0 and 100),
  trainer_note text,
  updated_by uuid references public.profiles(user_id) on delete set null,
  updated_at timestamptz not null default now(),
  constraint student_skill_progress_student_skill_unique unique (student_id, skill_key)
);

create index if not exists student_skill_progress_student_idx
  on public.student_skill_progress(student_id);

alter table public.student_skill_progress enable row level security;

drop policy if exists "skill_progress_read_linked" on public.student_skill_progress;
create policy "skill_progress_read_linked"
on public.student_skill_progress
for select to authenticated
using (public.can_access_student(student_id));

drop policy if exists "skill_progress_staff_insert" on public.student_skill_progress;
create policy "skill_progress_staff_insert"
on public.student_skill_progress
for insert to authenticated
with check (public.is_school_owner() or public.is_assigned_trainer(student_id));

drop policy if exists "skill_progress_staff_update" on public.student_skill_progress;
create policy "skill_progress_staff_update"
on public.student_skill_progress
for update to authenticated
using (public.is_school_owner() or public.is_assigned_trainer(student_id))
with check (public.is_school_owner() or public.is_assigned_trainer(student_id));

drop policy if exists "skill_progress_staff_delete" on public.student_skill_progress;
create policy "skill_progress_staff_delete"
on public.student_skill_progress
for delete to authenticated
using (public.is_school_owner() or public.is_assigned_trainer(student_id));

grant select, insert, update, delete on public.student_skill_progress to authenticated;
