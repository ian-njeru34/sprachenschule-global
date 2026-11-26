-- Add per-scheduled-class video provider selection.
-- Additive only: existing classes, enrolments, profiles, and RLS policies are preserved.
-- Apply after confirming the existing classroom_get_scheduled_class RPC is installed.

alter table public.scheduled_classes
  add column if not exists video_provider text not null default 'livekit';

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.scheduled_classes'::regclass
      and conname = 'scheduled_classes_video_provider_check'
  ) then
    alter table public.scheduled_classes
      add constraint scheduled_classes_video_provider_check
      check (video_provider in ('livekit','100ms','daily','agora','dyte')) not valid;
  end if;
end $$;

alter table public.scheduled_classes
  validate constraint scheduled_classes_video_provider_check;

comment on column public.scheduled_classes.video_provider is
  'Provider selected by the assigned tutor for this scheduled live lesson. Secrets are never stored here.';

-- Create a class with an explicit media provider. The original RPC remains available
-- for compatibility with older dashboard versions.
create or replace function public.tutor_create_class_for_cohort_with_provider(
  p_title text,
  p_cohort_id uuid,
  p_starts_at timestamptz,
  p_duration_minutes integer,
  p_notes text default null,
  p_video_provider text default 'livekit'
) returns uuid
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  new_class_id uuid;
  room text;
  cohort_row public.course_cohorts%rowtype;
  course_row public.courses%rowtype;
  selected_provider text := lower(trim(coalesce(p_video_provider, 'livekit')));
begin
  if auth.uid() is null then raise exception 'Sign in required'; end if;
  if not exists (
    select 1 from public.profiles p
    where p.id = auth.uid() and p.role in ('tutor','teacher')
  ) then
    raise exception 'Approved tutor access required';
  end if;
  if coalesce(trim(p_title),'') = '' then raise exception 'Class title is required'; end if;
  if p_starts_at is null or p_starts_at <= now() then raise exception 'Choose a future class start time'; end if;
  if p_duration_minutes not in (45,60,90,120) then raise exception 'Choose a valid class duration'; end if;
  if selected_provider not in ('livekit','100ms','daily','agora','dyte') then
    raise exception 'Choose a supported classroom provider';
  end if;

  select * into cohort_row
  from public.course_cohorts
  where id = p_cohort_id and status = 'active';
  if not found then raise exception 'Choose an active course cohort'; end if;

  select * into course_row
  from public.courses
  where id = cohort_row.course_id and is_active = true;
  if not found then raise exception 'The cohort course is not active'; end if;

  room := 'ssg-' || replace(gen_random_uuid()::text,'-','');
  insert into public.scheduled_classes(
    title, level, teacher_id, starts_at, duration_minutes, room_name,
    notes, created_by, status, course_id, cohort_id, video_provider
  )
  values(
    trim(p_title), course_row.title, auth.uid(), p_starts_at,
    p_duration_minutes, room, nullif(trim(coalesce(p_notes,'')),''),
    auth.uid(), 'scheduled', course_row.id, cohort_row.id, selected_provider
  )
  returning id into new_class_id;

  return new_class_id;
end;
$$;

-- Edit only a class assigned to the signed-in tutor.
create or replace function public.tutor_update_own_class_with_provider(
  p_class_id uuid,
  p_title text,
  p_starts_at timestamptz,
  p_duration_minutes integer,
  p_notes text default null,
  p_video_provider text default 'livekit'
) returns boolean
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  selected_provider text := lower(trim(coalesce(p_video_provider, 'livekit')));
begin
  if auth.uid() is null then raise exception 'Sign in required'; end if;
  if not exists (
    select 1 from public.profiles p
    where p.id = auth.uid() and p.role in ('tutor','teacher')
  ) then
    raise exception 'Approved tutor access required';
  end if;
  if coalesce(trim(p_title),'') = '' then raise exception 'Class title is required'; end if;
  if p_starts_at is null or p_starts_at <= now() then raise exception 'Choose a future class start time'; end if;
  if p_duration_minutes not in (45,60,90,120) then raise exception 'Choose a valid class duration'; end if;
  if selected_provider not in ('livekit','100ms','daily','agora','dyte') then
    raise exception 'Choose a supported classroom provider';
  end if;

  update public.scheduled_classes
     set title = trim(p_title),
         starts_at = p_starts_at,
         duration_minutes = p_duration_minutes,
         notes = nullif(trim(coalesce(p_notes,'')),''),
         video_provider = selected_provider
   where id = p_class_id
     and teacher_id = auth.uid()
     and coalesce(status,'scheduled') not in ('cancelled','deleted');

  if not found then
    raise exception 'Class not found, not assigned to you, or no longer editable';
  end if;
  return true;
end;
$$;

-- Return the provider only after the existing scheduled-class RPC has authorised
-- the caller for this exact class (enrolment/tutor assignment and join window).
create or replace function public.classroom_get_video_provider(p_class_id uuid)
returns text
language plpgsql
stable
security definer
set search_path = public, auth
as $$
declare
  authorised_count integer;
  selected_provider text;
begin
  if auth.uid() is null then raise exception 'Sign in required'; end if;

  select count(*) into authorised_count
  from public.classroom_get_scheduled_class(p_class_id, null, null) authorised_class
  where authorised_class.id = p_class_id;

  if authorised_count <> 1 then
    raise exception 'You are not authorised for this scheduled classroom';
  end if;

  select video_provider into selected_provider
  from public.scheduled_classes
  where id = p_class_id;

  return coalesce(selected_provider, 'livekit');
end;
$$;

revoke all on function public.tutor_create_class_for_cohort_with_provider(text,uuid,timestamptz,integer,text,text) from public, anon;
revoke all on function public.tutor_update_own_class_with_provider(uuid,text,timestamptz,integer,text,text) from public, anon;
revoke all on function public.classroom_get_video_provider(uuid) from public, anon;

grant execute on function public.tutor_create_class_for_cohort_with_provider(text,uuid,timestamptz,integer,text,text) to authenticated;
grant execute on function public.tutor_update_own_class_with_provider(uuid,text,timestamptz,integer,text,text) to authenticated;
grant execute on function public.classroom_get_video_provider(uuid) to authenticated;
