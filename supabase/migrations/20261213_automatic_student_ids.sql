-- Automatic Student IDs for all admissions.
-- Existing student rows receive stable IDs; future admissions get the next ID.
begin;

alter table public.students
  add column if not exists student_code text;

create sequence if not exists public.student_code_seq start with 1;

with numbered as (
  select id, row_number() over (order by created_at asc nulls first, id asc) as rn
  from public.students
  where student_code is null
)
update public.students s
set student_code = 'DSC' || lpad(numbered.rn::text, 3, '0')
from numbered
where s.id = numbered.id;

select setval(
  'public.student_code_seq',
  greatest(coalesce((select max(regexp_replace(student_code, '^DSC', '')::bigint) from public.students where student_code ~ '^DSC[0-9]+$'), 0), 0) + 1,
  false
);

create unique index if not exists students_student_code_uidx
  on public.students(student_code);

create or replace function public.assign_student_code()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.student_code is null or btrim(new.student_code) = '' then
    new.student_code := 'DSC' || lpad(nextval('public.student_code_seq')::text, 3, '0');
  end if;
  return new;
end;
$$;

drop trigger if exists students_assign_student_code on public.students;
create trigger students_assign_student_code
before insert on public.students
for each row execute function public.assign_student_code();

commit;
