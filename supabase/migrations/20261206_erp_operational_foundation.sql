-- Julfar ERP operational foundation. STAGED ONLY: do not apply to production.
-- Test on an isolated Supabase branch and obtain owner approval first.
begin;

create table if not exists public.user_store_permissions (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references public.profiles(id),
 store_id uuid not null references public.stores(id),
 permission_key text not null check (permission_key ~ '^[a-z][a-z0-9_]{2,63}$'),
 granted_by uuid not null references public.profiles(id),
 granted_at timestamptz not null default now(),
 unique(user_id, store_id, permission_key)
);
create index if not exists idx_user_store_permissions_lookup
 on public.user_store_permissions(user_id, store_id, permission_key);

create or replace function public.jbm_can_access_store(p_store_id uuid)
returns boolean language sql stable security definer
set search_path = pg_catalog, public as $$
 select auth.uid() is not null
 and exists(select 1 from public.profiles p where p.id=auth.uid() and p.is_verified and p.is_active)
 and (
   public.is_primary_owner()
   or exists(select 1 from public.profiles p join public.admin_store_access a on a.user_id=p.id
     where p.id=auth.uid() and p.role in ('MAIN_ADMIN','SUB_ADMIN') and a.store_id=p_store_id)
   or exists(select 1 from public.profiles p where p.id=auth.uid()
     and p.role='STAFF' and p.assigned_store_id=p_store_id)
 );
$$;
create or replace function public.jbm_has_permission(p_store_id uuid,p_permission_key text)
returns boolean language sql stable security definer
set search_path = pg_catalog, public as $$
 select public.jbm_can_access_store(p_store_id) and (
   public.is_primary_owner()
   or (
     exists(select 1 from public.profiles p where p.id=auth.uid() and p.role in ('MAIN_ADMIN','SUB_ADMIN'))
     and exists(select 1 from public.admin_permissions a where a.user_id=auth.uid() and a.permission_key=p_permission_key)
   )
   or exists(select 1 from public.user_store_permissions u
     where u.user_id=auth.uid() and u.store_id=p_store_id and u.permission_key=p_permission_key)
 );
$$;
revoke all on function public.jbm_can_access_store(uuid) from public, anon;
revoke all on function public.jbm_has_permission(uuid,text) from public, anon;
grant execute on function public.jbm_can_access_store(uuid) to authenticated;
grant execute on function public.jbm_has_permission(uuid,text) to authenticated;

alter table public.user_store_permissions enable row level security;
create policy user_store_permissions_owner_read on public.user_store_permissions
 for select to authenticated using(public.is_primary_owner());
create policy user_store_permissions_owner_write on public.user_store_permissions
 for all to authenticated using(public.is_primary_owner()) with check(public.is_primary_owner());

create table if not exists public.employees (
 id uuid primary key default gen_random_uuid(),
 store_id uuid not null references public.stores(id),
 profile_id uuid unique references public.profiles(id),
 employee_code text not null,
 full_name text not null,
 phone text, email text,
 job_role text not null check(job_role in ('SALES','BILLING','STOCK_IN','WAREHOUSE','DRIVER','CLEANER','BRANCH_MANAGER','OTHER')),
 employment_status text not null default 'ACTIVE' check(employment_status in ('ACTIVE','ON_LEAVE','SUSPENDED','EXITED')),
 joined_on date,
 base_salary_aed numeric(12,2) not null default 0 check(base_salary_aed>=0),
 notes text,
 created_by uuid not null references public.profiles(id),
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 unique(store_id,employee_code)
);
create index if not exists idx_employees_store_status on public.employees(store_id,employment_status);
alter table public.employees enable row level security;
create policy employees_read on public.employees for select to authenticated
 using(public.jbm_has_permission(store_id,'employees_view'));
create policy employees_insert on public.employees for insert to authenticated
 with check(public.jbm_has_permission(store_id,'employees_manage'));
create policy employees_update on public.employees for update to authenticated
 using(public.jbm_has_permission(store_id,'employees_manage'))
 with check(public.jbm_has_permission(store_id,'employees_manage'));

create table if not exists public.employee_attendance (
 id uuid primary key default gen_random_uuid(),
 store_id uuid not null references public.stores(id),
 employee_id uuid not null references public.employees(id),
 work_date date not null default current_date,
 check_in_at timestamptz, check_out_at timestamptz,
 attendance_status text not null default 'PRESENT'
  check(attendance_status in ('PRESENT','ABSENT','LATE','HALF_DAY','ON_LEAVE','OFF')),
 notes text, recorded_by uuid not null references public.profiles(id),
 created_at timestamptz not null default now(),
 check(check_out_at is null or check_in_at is not null),
 check(check_out_at is null or check_out_at>=check_in_at),
 unique(employee_id,work_date)
);
create index if not exists idx_attendance_store_date on public.employee_attendance(store_id,work_date desc);
alter table public.employee_attendance enable row level security;
create policy attendance_read on public.employee_attendance for select to authenticated
 using(public.jbm_has_permission(store_id,'attendance_view'));
create policy attendance_insert on public.employee_attendance for insert to authenticated
 with check(public.jbm_has_permission(store_id,'attendance_manage'));
create policy attendance_update on public.employee_attendance for update to authenticated
 using(public.jbm_has_permission(store_id,'attendance_manage'))
 with check(public.jbm_has_permission(store_id,'attendance_manage'));

create table if not exists public.employee_leave_requests (
 id uuid primary key default gen_random_uuid(),
 store_id uuid not null references public.stores(id),
 employee_id uuid not null references public.employees(id),
 leave_type text not null check(leave_type in ('ANNUAL','SICK','EMERGENCY','UNPAID','OTHER')),
 start_date date not null, end_date date not null, reason text,
 status text not null default 'PENDING' check(status in ('PENDING','APPROVED','REJECTED','CANCELLED')),
 reviewed_by uuid references public.profiles(id), reviewed_at timestamptz, review_note text,
 created_at timestamptz not null default now(), check(end_date>=start_date)
);
create index if not exists idx_leave_store_status on public.employee_leave_requests(store_id,status,start_date);
alter table public.employee_leave_requests enable row level security;
create policy leave_read on public.employee_leave_requests for select to authenticated
 using(public.jbm_has_permission(store_id,'leave_view'));
create policy leave_insert on public.employee_leave_requests for insert to authenticated
 with check(public.jbm_has_permission(store_id,'leave_request'));
create policy leave_update on public.employee_leave_requests for update to authenticated
 using(public.jbm_has_permission(store_id,'leave_approve'))
 with check(public.jbm_has_permission(store_id,'leave_approve'));

create table if not exists public.employee_shifts (
 id uuid primary key default gen_random_uuid(),
 store_id uuid not null references public.stores(id),
 employee_id uuid not null references public.employees(id),
 shift_date date not null, starts_at timestamptz not null, ends_at timestamptz not null,
 break_minutes integer not null default 0 check(break_minutes between 0 and 600),
 notes text, created_by uuid not null references public.profiles(id),
 created_at timestamptz not null default now(), check(ends_at>starts_at)
);
create index if not exists idx_shifts_store_date on public.employee_shifts(store_id,shift_date);
alter table public.employee_shifts enable row level security;
create policy shifts_read on public.employee_shifts for select to authenticated
 using(public.jbm_has_permission(store_id,'shifts_view'));
create policy shifts_manage on public.employee_shifts for all to authenticated
 using(public.jbm_has_permission(store_id,'shifts_manage'))
 with check(public.jbm_has_permission(store_id,'shifts_manage'));

create table if not exists public.operational_tasks (
 id uuid primary key default gen_random_uuid(),
 store_id uuid not null references public.stores(id),
 task_number text not null,
 task_type text not null check(task_type in ('TRANSPORT','DELIVERY','CLEANING','MAINTENANCE','LOADING','OTHER')),
 title text not null, description text,
 assigned_employee_id uuid references public.employees(id),
 related_invoice_id uuid references public.sales_invoices(id),
 pickup_location text, destination text, scheduled_for timestamptz, completed_at timestamptz,
 status text not null default 'OPEN' check(status in ('OPEN','ASSIGNED','IN_PROGRESS','COMPLETED','CANCELLED')),
 cost_aed numeric(12,2) not null default 0 check(cost_aed>=0),
 created_by uuid not null references public.profiles(id),
 created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
 unique(store_id,task_number)
);
create index if not exists idx_tasks_store_status_date on public.operational_tasks(store_id,status,scheduled_for);
alter table public.operational_tasks enable row level security;
create policy tasks_read on public.operational_tasks for select to authenticated
 using(public.jbm_has_permission(store_id,'tasks_view') or exists(
  select 1 from public.employees e where e.id=operational_tasks.assigned_employee_id
   and e.profile_id=auth.uid() and public.jbm_can_access_store(operational_tasks.store_id)));
create policy tasks_insert on public.operational_tasks for insert to authenticated
 with check(public.jbm_has_permission(store_id,'tasks_manage'));
create policy tasks_manager_update on public.operational_tasks for update to authenticated
 using(public.jbm_has_permission(store_id,'tasks_manage'))
 with check(public.jbm_has_permission(store_id,'tasks_manage'));

create table if not exists public.operational_task_events (
 id uuid primary key default gen_random_uuid(),
 task_id uuid not null references public.operational_tasks(id),
 event_type text not null, note text, latitude numeric(10,7), longitude numeric(10,7),
 created_by uuid not null references public.profiles(id), created_at timestamptz not null default now()
);
create index if not exists idx_task_events_task_date on public.operational_task_events(task_id,created_at desc);
alter table public.operational_task_events enable row level security;
create policy task_events_read on public.operational_task_events for select to authenticated
 using(exists(select 1 from public.operational_tasks t where t.id=operational_task_events.task_id
  and (public.jbm_has_permission(t.store_id,'tasks_view') or exists(
   select 1 from public.employees e where e.id=t.assigned_employee_id and e.profile_id=auth.uid()))));
create policy task_events_insert on public.operational_task_events for insert to authenticated
 with check(created_by=auth.uid() and exists(select 1 from public.operational_tasks t
  where t.id=operational_task_events.task_id and
  (public.jbm_has_permission(t.store_id,'tasks_manage') or exists(
   select 1 from public.employees e where e.id=t.assigned_employee_id and e.profile_id=auth.uid()))));

create table if not exists public.inventory_price_history (
 id uuid primary key default gen_random_uuid(),
 store_id uuid not null references public.stores(id),
 inventory_id uuid not null references public.inventory(id),
 old_sale_price numeric(12,2) not null check(old_sale_price>=0),
 new_sale_price numeric(12,2) not null check(new_sale_price>=0),
 reason text not null, changed_by uuid not null references public.profiles(id),
 approved_by uuid references public.profiles(id), created_at timestamptz not null default now()
);
create index if not exists idx_price_history_item_date on public.inventory_price_history(inventory_id,created_at desc);
alter table public.inventory_price_history enable row level security;
create policy price_history_read on public.inventory_price_history for select to authenticated
 using(public.jbm_has_permission(store_id,'pricing_view'));
create policy price_history_insert on public.inventory_price_history for insert to authenticated
 with check(changed_by=auth.uid() and public.jbm_has_permission(store_id,'pricing_manage'));

alter table public.sales_invoices
 add column if not exists discount_amount_aed numeric(14,2) not null default 0 check(discount_amount_aed>=0),
 add column if not exists discount_reason text,
 add column if not exists discount_approved_by uuid references public.profiles(id);
alter table public.sales_invoice_items
 add column if not exists list_unit_price numeric(14,2),
 add column if not exists discount_amount_aed numeric(14,2) not null default 0 check(discount_amount_aed>=0);

-- Metadata only: never store Google OAuth refresh/access tokens in this table.
create table if not exists public.drive_documents (
 id uuid primary key default gen_random_uuid(),
 store_id uuid not null references public.stores(id),
 entity_type text not null check(entity_type in ('INVOICE','PURCHASE','STOCK_IN','EMPLOYEE','TASK','EXPENSE','OTHER')),
 entity_id text not null, drive_file_id text not null unique, file_name text not null,
 mime_type text, web_view_link text,
 uploaded_by uuid not null references public.profiles(id), created_at timestamptz not null default now()
);
create index if not exists idx_drive_documents_entity on public.drive_documents(store_id,entity_type,entity_id);
alter table public.drive_documents enable row level security;
create policy drive_documents_read on public.drive_documents for select to authenticated
 using(public.jbm_has_permission(store_id,'documents_view'));
create policy drive_documents_insert on public.drive_documents for insert to authenticated
 with check(uploaded_by=auth.uid() and public.jbm_has_permission(store_id,'documents_manage'));
create policy drive_documents_delete on public.drive_documents for delete to authenticated
 using(public.jbm_has_permission(store_id,'documents_manage'));


-- Assigned employees can update task progress only through this RPC; they cannot
-- edit assignment, branch, cost, task type or customer/invoice relationships.
create or replace function public.jbm_update_assigned_task(
 p_task_id uuid,
 p_new_status text,
 p_note text default null
)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $
declare
 v_task public.operational_tasks%rowtype;
 v_employee public.employees%rowtype;
begin
 if auth.uid() is null or not public.is_verified_user() then
   raise exception 'Verified user required.';
 end if;
 if p_new_status not in ('IN_PROGRESS','COMPLETED') then
   raise exception 'Invalid task status transition.';
 end if;
 select * into v_task
 from public.operational_tasks
 where id=p_task_id
 for update;
 if not found then raise exception 'Task not found.'; end if;
 if not public.jbm_can_access_store(v_task.store_id) then
   raise exception 'Branch access denied.';
 end if;
 select * into v_employee
 from public.employees
 where id=v_task.assigned_employee_id and profile_id=auth.uid();
 if not found then raise exception 'Only the assigned employee can update this task.'; end if;
 if (v_task.task_type in ('TRANSPORT','DELIVERY') and v_employee.job_role <> 'DRIVER')
    or (v_task.task_type='CLEANING' and v_employee.job_role <> 'CLEANER') then
   raise exception 'Your job role cannot update this task type.';
 end if;
 if v_task.status not in ('ASSIGNED','IN_PROGRESS') then
   raise exception 'Task is not available for progress updates.';
 end if;
 update public.operational_tasks
 set status=p_new_status,
     completed_at=case when p_new_status='COMPLETED' then now() else null end,
     updated_at=now()
 where id=p_task_id;
 insert into public.operational_task_events(task_id,event_type,note,created_by)
 values(p_task_id,p_new_status, nullif(trim(p_note),''),auth.uid());
end;
$;
revoke all on function public.jbm_update_assigned_task(uuid,text,text) from public, anon;
grant execute on function public.jbm_update_assigned_task(uuid,text,text) to authenticated;

commit;
