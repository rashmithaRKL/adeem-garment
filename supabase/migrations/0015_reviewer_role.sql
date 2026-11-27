-- 0015_reviewer_role.sql
-- A fourth role: reviewer. Reads everything the management side reads, writes
-- nothing at all.
--
--   employee  files workbooks and reads their own history     (the recorder)
--   manager   runs the factory -- every screen, every write
--   admin     the same
--   reviewer  every management screen, read-only
--
-- Two kinds of policy have to change for that to hold:
--
--   * reads gated on is_manager() -- a reviewer needs its own SELECT policy
--     beside each one. Permissive policies OR together, so these add a reader
--     without touching what anyone else can do.
--
--   * writes gated only on ownership ("uploaded_by = current_profile_id()").
--     Those never asked what role the caller has, so a reviewer, who has a
--     profile like anyone else, would pass them. Each now also requires
--     can_record().
--
-- Policies gated on is_manager() need no change on the write side: is_manager()
-- names admin and manager only, so a reviewer already fails every one of them.

-- ---------------------------------------------------------------------------
-- 1. The role
-- ---------------------------------------------------------------------------
-- Top level, not in a do-block: ALTER TYPE ... ADD VALUE cannot run inside a
-- subtransaction.
alter type user_role add value if not exists 'reviewer';

-- ---------------------------------------------------------------------------
-- 2. The gates
-- ---------------------------------------------------------------------------
-- role::text, as in 0011: the value just added cannot be referenced as an enum
-- literal by the transaction that added it.
create or replace function is_reviewer() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from profiles
    where auth_user_id = auth.uid()
      and role::text = 'reviewer'
      and status = 'active'
  );
$$;

-- An allow-list rather than "not a reviewer", so any role added later starts out
-- unable to write until someone decides otherwise.
create or replace function can_record() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from profiles
    where auth_user_id = auth.uid()
      and role::text in ('admin', 'manager', 'employee')
      and status = 'active'
  );
$$;

-- ---------------------------------------------------------------------------
-- 3. Reads the reviewer is given
-- ---------------------------------------------------------------------------
-- Tables whose SELECT was open to every signed-in user (lines, orders, records,
-- quality inspections and defects, rejection records, HR, loading plan) already
-- admit a reviewer and are not repeated here.
--
-- Deliberately absent: audit_logs. The security trail stays with the people who
-- run the system.

-- profiles: the uploads screens show who filed each document.
drop policy if exists profiles_reviewer_read on profiles;
create policy profiles_reviewer_read on profiles
  for select using (is_reviewer());

drop policy if exists uploads_reviewer_read on excel_uploads;
create policy uploads_reviewer_read on excel_uploads
  for select using (is_reviewer());

drop policy if exists versions_reviewer_read on excel_versions;
create policy versions_reviewer_read on excel_versions
  for select using (is_reviewer());

drop policy if exists rows_reviewer_read on excel_rows;
create policy rows_reviewer_read on excel_rows
  for select using (is_reviewer());

drop policy if exists errors_reviewer_read on import_errors;
create policy errors_reviewer_read on import_errors
  for select using (is_reviewer());

drop policy if exists warnings_reviewer_read on import_warnings;
create policy warnings_reviewer_read on import_warnings
  for select using (is_reviewer());

drop policy if exists q_uploads_reviewer_read on quality_uploads;
create policy q_uploads_reviewer_read on quality_uploads
  for select using (is_reviewer());

drop policy if exists rej_uploads_reviewer_read on rejection_uploads;
create policy rej_uploads_reviewer_read on rejection_uploads
  for select using (is_reviewer());

-- ---------------------------------------------------------------------------
-- 4. Ownership-only writes now also ask for a recording role
-- ---------------------------------------------------------------------------
-- Same conditions as before, with can_record() added.

-- Your own name and details. Role and status stay locked as in 0002.
drop policy if exists profiles_self_update on profiles;
create policy profiles_self_update on profiles
  for update using (auth_user_id = auth.uid() and can_record())
  with check (
    auth_user_id = auth.uid()
    and can_record()
    and role   = (select p.role   from profiles p where p.auth_user_id = auth.uid())
    and status = (select p.status from profiles p where p.auth_user_id = auth.uid())
  );

drop policy if exists uploads_own_insert on excel_uploads;
create policy uploads_own_insert on excel_uploads
  for insert with check (uploaded_by = current_profile_id() and can_record());

drop policy if exists q_uploads_insert on quality_uploads;
create policy q_uploads_insert on quality_uploads
  for insert with check (uploaded_by = current_profile_id() and can_record());

drop policy if exists q_inspections_insert on quality_inspections;
create policy q_inspections_insert on quality_inspections
  for insert with check (can_record() and exists (
    select 1 from quality_uploads u
    where u.id = quality_inspections.upload_id
      and u.uploaded_by = current_profile_id()
  ));

drop policy if exists q_defects_insert on quality_defects;
create policy q_defects_insert on quality_defects
  for insert with check (can_record() and exists (
    select 1 from quality_uploads u
    where u.id = quality_defects.upload_id
      and u.uploaded_by = current_profile_id()
  ));

drop policy if exists rej_uploads_insert on rejection_uploads;
create policy rej_uploads_insert on rejection_uploads
  for insert with check (uploaded_by = current_profile_id() and can_record());

drop policy if exists rej_uploads_delete_own on rejection_uploads;
create policy rej_uploads_delete_own on rejection_uploads
  for delete using (uploaded_by = current_profile_id() and can_record());

drop policy if exists rej_records_insert on rejection_records;
create policy rej_records_insert on rejection_records
  for insert with check (can_record() and exists (
    select 1 from rejection_uploads u
    where u.id = rejection_records.upload_id
      and u.uploaded_by = current_profile_id()
  ));

-- ---------------------------------------------------------------------------
-- 5. The one write that bypasses RLS
-- ---------------------------------------------------------------------------
-- register_production_line runs as its owner, so RLS cannot stop a reviewer
-- calling it. Same body as 0007; only the entry check is stricter.
create or replace function register_production_line(p_line_no int, p_name text default null)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id uuid;
begin
  if not can_record() then
    raise exception 'This account cannot register production lines.';
  end if;

  if p_line_no is null or p_line_no <= 0 then
    return null;
  end if;

  select id into v_id from production_lines where line_number = p_line_no;
  if v_id is not null then
    return v_id;  -- already known; the sheet does not get to rename it
  end if;

  insert into production_lines (line_number, line_name, department, status, active)
  values (
    p_line_no,
    coalesce(nullif(btrim(p_name), ''), 'LINE ' || lpad(p_line_no::text, 2, '0')),
    'Sewing',
    'idle',
    true
  )
  on conflict (line_number) do nothing
  returning id into v_id;

  if v_id is null then
    select id into v_id from production_lines where line_number = p_line_no;
  end if;

  return v_id;
end $$;

revoke all on function register_production_line(int, text) from public, anon;
grant execute on function register_production_line(int, text) to authenticated;

-- ---------------------------------------------------------------------------
-- 6. What this leaves
-- ---------------------------------------------------------------------------
-- Writes from Edge Functions use the service role and bypass all of the above;
-- process-excel refuses a reviewer itself (supabase/functions/_shared/auth.ts).
