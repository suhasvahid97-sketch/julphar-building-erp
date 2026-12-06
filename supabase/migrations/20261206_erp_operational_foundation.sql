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
   or exists(select 1 from public.profiles p
     where p.id=auth.uid() and p.role in ('MAIN_ADMIN','SUB_ADMIN')
       and (p.assigned_store_id=p_store_id
         or exists(select 1 from public.admin_store_access a where a.user_id=p.id and a.store_id=p_store_id)
         or exists(select 1 from public.user_store_permissions u where u.user_id=p.id and u.store_id=p_store_id)))
   or exists(select 1 from public.profiles p where p.id=auth.uid()
     and p.role='STAFF' and p.assigned_store_id=p_store_id)
 );
$$;
create or replace function public.jbm_has_permission(p_store_id uuid,p_permission_key text)
returns boolean language sql stable security definer
set search_path = pg_catalog, public as $$
 select public.jbm_can_access_store(p_store_id)
 and (
   public.is_primary_owner()
   or exists(
     select 1 from public.user_store_permissions u
     where u.user_id=auth.uid()
       and u.store_id=p_store_id
       and u.permission_key=p_permission_key
   )
   or exists(
     select 1 from public.profiles p
     where p.id=auth.uid()
       and p.role in ('MAIN_ADMIN','SUB_ADMIN')
       and exists(
         select 1 from public.admin_permissions a
         where a.user_id=p.id and a.permission_key=p_permission_key
       )
   )
   or exists(
     select 1 from public.profiles p
     where p.id=auth.uid() and p.role='STAFF'
       and p.assigned_store_id=p_store_id
       and case p_permission_key
         when 'dashboard_view' then coalesce(p.perm_view_dashboard,false)
         when 'billing_view' then coalesce(p.perm_billing,false)
         when 'billing_manage' then coalesce(p.perm_billing,false)
         when 'stock_in' then coalesce(p.perm_stock_in,false)
         when 'stock_out' then coalesce(p.perm_billing,false)
         when 'inventory_view' then coalesce(p.perm_view_dashboard,false)
         when 'inventory_manage' then coalesce(p.perm_stock_in,false)
         when 'landed_cost_view' then coalesce(p.perm_view_landed_cost,false)
         when 'selling_price_view' then coalesce(p.perm_view_selling_price,false)
         when 'hrms_view' then coalesce(p.perm_hrms_rent,false)
         when 'expenses_manage' then coalesce(p.perm_hrms_rent,false)
         when 'branches_view' then coalesce(p.perm_view_dashboard,false)
         when 'branches_manage' then coalesce(p.perm_manage_branches,false)
         when 'staff_manage' then coalesce(p.perm_manage_users,false)
         when 'audit_logs_view' then coalesce(p.perm_audit_logs,false)
         else false
       end
   )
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


-- Optional material description used by the inventory catalogue and stock-in form.
alter table public.inventory add column if not exists description text;

-- Price governance: retain minimum selling price and immutable change history.
alter table public.inventory
 add column if not exists minimum_sale_price numeric(12,2) not null default 0
 check(minimum_sale_price>=0);

create or replace function public.jbm_update_inventory_price(
 p_inventory_id uuid,
 p_new_sale_price numeric,
 p_reason text
)
returns void language plpgsql security definer
set search_path = pg_catalog, public
as $price_update$
declare
 v_item public.inventory%rowtype;
begin
 if auth.uid() is null or not public.is_verified_user() then
  raise exception 'Verified user required.';
 end if;
 if p_new_sale_price is null or p_new_sale_price<0 then
  raise exception 'Selling price must be zero or greater.';
 end if;
 if nullif(trim(p_reason),'') is null then
  raise exception 'A reason is required for every price change.';
 end if;
 select * into v_item from public.inventory where id=p_inventory_id for update;
 if not found then raise exception 'Inventory item not found.'; end if;
 if not public.jbm_has_permission(v_item.store_id,'pricing_manage') then
  raise exception 'Price management permission required for this branch.';
 end if;
 if p_new_sale_price<v_item.minimum_sale_price then
  raise exception 'New selling price is below the approved minimum price.';
 end if;
 if p_new_sale_price=v_item.sale_price then
  raise exception 'New selling price is unchanged.';
 end if;
 update public.inventory set sale_price=p_new_sale_price,updated_at=now()
 where id=p_inventory_id;
 insert into public.inventory_price_history(store_id,inventory_id,old_sale_price,new_sale_price,reason,changed_by,approved_by)
 values(v_item.store_id,v_item.id,v_item.sale_price,p_new_sale_price,trim(p_reason),auth.uid(),auth.uid());
 insert into public.audit_logs(actor_id,store_id,action,entity_type,entity_id,details)
 values(auth.uid(),v_item.store_id,'INVENTORY_SELLING_PRICE_CHANGED','inventory',v_item.id::text,
  jsonb_build_object('old_price',v_item.sale_price,'new_price',p_new_sale_price,'reason',trim(p_reason)));
end;
$price_update$;
revoke all on function public.jbm_update_inventory_price(uuid,numeric,text) from public,anon;
grant execute on function public.jbm_update_inventory_price(uuid,numeric,text) to authenticated;

create or replace function public.jbm_update_minimum_sale_price(
 p_inventory_id uuid,
 p_minimum_sale_price numeric,
 p_reason text
)
returns void language plpgsql security definer
set search_path = pg_catalog, public
as $minimum_price$
declare
 v_item public.inventory%rowtype;
begin
 if auth.uid() is null or not public.is_verified_user() then
  raise exception 'Verified user required.';
 end if;
 if p_minimum_sale_price is null or p_minimum_sale_price<0 then
  raise exception 'Minimum selling price must be zero or greater.';
 end if;
 if nullif(trim(p_reason),'') is null then raise exception 'A reason is required.'; end if;
 select * into v_item from public.inventory where id=p_inventory_id for update;
 if not found then raise exception 'Inventory item not found.'; end if;
 if not public.jbm_has_permission(v_item.store_id,'pricing_policy_manage') then
  raise exception 'Minimum price policy permission required.';
 end if;
 if p_minimum_sale_price>v_item.sale_price then
  raise exception 'Minimum price cannot exceed the current selling price.';
 end if;
 update public.inventory set minimum_sale_price=p_minimum_sale_price,updated_at=now()
 where id=p_inventory_id;
 insert into public.audit_logs(actor_id,store_id,action,entity_type,entity_id,details)
 values(auth.uid(),v_item.store_id,'INVENTORY_MINIMUM_PRICE_CHANGED','inventory',v_item.id::text,
  jsonb_build_object('old_minimum',v_item.minimum_sale_price,'new_minimum',p_minimum_sale_price,'reason',trim(p_reason)));
end;
$minimum_price$;
revoke all on function public.jbm_update_minimum_sale_price(uuid,numeric,text) from public,anon;
grant execute on function public.jbm_update_minimum_sale_price(uuid,numeric,text) to authenticated;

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
as $$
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
$$;
revoke all on function public.jbm_update_assigned_task(uuid,text,text) from public, anon;
grant execute on function public.jbm_update_assigned_task(uuid,text,text) to authenticated;



-- Upgrade legacy authorization helpers to recognize explicitly delegated
-- SUB_ADMIN accounts. Branch membership remains independently enforced.
create or replace function public.can_access_store(p_store_id uuid)
returns boolean language sql stable security definer
set search_path = pg_catalog, public
as $fn$
 select auth.uid() is not null
 and exists(select 1 from public.profiles p where p.id=auth.uid() and p.is_verified=true and p.is_active=true)
 and (
  public.is_primary_owner()
  or exists(select 1 from public.profiles p
    where p.id=auth.uid() and p.role in ('MAIN_ADMIN','SUB_ADMIN')
     and (p.assigned_store_id=p_store_id
       or exists(select 1 from public.admin_store_access a where a.user_id=p.id and a.store_id=p_store_id)
       or exists(select 1 from public.user_store_permissions u where u.user_id=p.id and u.store_id=p_store_id)))
  or exists(select 1 from public.profiles p where p.id=auth.uid()
    and p.role='STAFF' and p.assigned_store_id=p_store_id)
 );
$fn$;

create or replace function public.has_module_access(p_permission text)
returns boolean language sql stable security definer
set search_path = pg_catalog, public
as $fn$
 select public.is_primary_owner()
 or (
  public.is_verified_user()
  and exists(select 1 from public.profiles p where p.id=auth.uid() and p.role in ('MAIN_ADMIN','SUB_ADMIN'))
  and exists(select 1 from public.admin_permissions ap where ap.user_id=auth.uid() and ap.permission_key=p_permission)
 )
 or (
  public.is_verified_user()
  and exists(select 1 from public.profiles p where p.id=auth.uid() and p.role in ('STAFF','SUB_ADMIN')
   and case p_permission
    when 'dashboard_view' then p.perm_view_dashboard
    when 'billing_view' then p.perm_billing
    when 'billing_manage' then p.perm_billing
    when 'stock_in' then p.perm_stock_in
    when 'stock_out' then p.perm_billing
    when 'inventory_view' then p.perm_view_dashboard
    when 'inventory_manage' then p.perm_stock_in
    when 'landed_cost_view' then p.perm_view_landed_cost
    when 'selling_price_view' then p.perm_view_selling_price
    when 'hrms_view' then p.perm_hrms_rent
    when 'expenses_manage' then p.perm_hrms_rent
    when 'audit_logs_view' then p.perm_audit_logs
    when 'branches_view' then p.perm_view_dashboard
    when 'branches_manage' then p.perm_manage_branches
    when 'staff_manage' then p.perm_manage_users
    else false
   end
  )
 );
$fn$;
revoke all on function public.can_access_store(uuid) from public,anon;
revoke all on function public.has_module_access(text) from public,anon;
grant execute on function public.can_access_store(uuid) to authenticated;
grant execute on function public.has_module_access(text) to authenticated;

-- Bridge the existing profile permission flags into the new explicit,
-- branch-scoped permission records. This is a one-time snapshot; later grants
-- should be managed through the admin permission workflow.
insert into public.user_store_permissions(user_id,store_id,permission_key,granted_by)
select p.id, p.assigned_store_id, perm.permission_key, p.id
from public.profiles p
cross join lateral (
 values
 ('dashboard_view',p.perm_view_dashboard),
 ('billing_view',p.perm_billing),
 ('billing_manage',p.perm_billing),
 ('stock_in',p.perm_stock_in),
 ('inventory_view',p.perm_view_dashboard),
 ('inventory_manage',p.perm_stock_in),
 ('landed_cost_view',p.perm_view_landed_cost),
 ('selling_price_view',p.perm_view_selling_price),
 ('hrms_view',p.perm_hrms_rent),
 ('expenses_manage',p.perm_hrms_rent),
 ('employees_view',p.perm_hrms_rent),
 ('attendance_view',p.perm_hrms_rent),
 ('leave_view',p.perm_hrms_rent),
 ('leave_request',p.perm_hrms_rent),
 ('tasks_view',p.perm_hrms_rent),
 ('documents_view',p.perm_manage_users),
 ('documents_manage',p.perm_manage_users),
 ('branches_view',p.perm_view_dashboard),
 ('branches_manage',p.perm_manage_branches),
 ('staff_manage',p.perm_manage_users),
 ('audit_logs_view',p.perm_audit_logs)
) as perm(permission_key,enabled)
where p.assigned_store_id is not null
  and p.is_verified=true and p.is_active=true and p.role='STAFF'
  and coalesce(perm.enabled,false)=true
on conflict(user_id,store_id,permission_key) do nothing;

-- Enforce employee/store consistency on attendance, leave, shifts and tasks.
alter table public.employees add constraint employees_id_store_unique unique(id,store_id);
alter table public.employee_attendance add constraint attendance_employee_store_fk
 foreign key(employee_id,store_id) references public.employees(id,store_id);
alter table public.employee_leave_requests add constraint leave_employee_store_fk
 foreign key(employee_id,store_id) references public.employees(id,store_id);
alter table public.employee_shifts add constraint shifts_employee_store_fk
 foreign key(employee_id,store_id) references public.employees(id,store_id);
alter table public.operational_tasks add constraint tasks_employee_store_fk
 foreign key(assigned_employee_id,store_id) references public.employees(id,store_id);

-- RLS-safe helper: the assigned worker can see their task without needing
-- broad employee-directory permission.
create or replace function public.jbm_is_assigned_task(p_task_id uuid)
returns boolean language sql stable security definer
set search_path = pg_catalog, public
as $fn$
 select exists(
  select 1 from public.operational_tasks t
  join public.employees e on e.id=t.assigned_employee_id and e.store_id=t.store_id
  where t.id=p_task_id and e.profile_id=auth.uid()
 );
$fn$;
revoke all on function public.jbm_is_assigned_task(uuid) from public,anon;
grant execute on function public.jbm_is_assigned_task(uuid) to authenticated;

drop policy if exists tasks_read on public.operational_tasks;
create policy tasks_read on public.operational_tasks for select to authenticated
 using(public.jbm_has_permission(store_id,'tasks_view') or public.jbm_is_assigned_task(id));

drop policy if exists task_events_read on public.operational_task_events;
create policy task_events_read on public.operational_task_events for select to authenticated
 using(exists(select 1 from public.operational_tasks t where t.id=operational_task_events.task_id
  and (public.jbm_has_permission(t.store_id,'tasks_view') or public.jbm_is_assigned_task(t.id))));

drop policy if exists task_events_insert on public.operational_task_events;
create policy task_events_insert on public.operational_task_events for insert to authenticated
 with check(created_by=auth.uid() and exists(select 1 from public.operational_tasks t
  where t.id=operational_task_events.task_id
  and (public.jbm_has_permission(t.store_id,'tasks_manage') or public.jbm_is_assigned_task(t.id))));

-- Employee self-service attendance. A worker can only punch for their own
-- linked employee record; managers retain the direct attendance policy.
create or replace function public.jbm_record_my_attendance(p_action text)
returns void language plpgsql security definer
set search_path = pg_catalog, public
as $fn$
declare
 v_employee public.employees%rowtype;
 v_today date := (now() at time zone 'Asia/Dubai')::date;
 v_attendance public.employee_attendance%rowtype;
begin
 if auth.uid() is null or not public.is_verified_user() then
  raise exception 'Verified user required.';
 end if;
 if p_action not in ('IN','OUT') then raise exception 'Invalid attendance action.'; end if;
 select * into v_employee from public.employees
 where profile_id=auth.uid() and employment_status='ACTIVE'
 order by created_at limit 1;
 if not found then raise exception 'No active employee profile is linked to this login.'; end if;
 if not public.jbm_can_access_store(v_employee.store_id) then raise exception 'Branch access denied.'; end if;
 select * into v_attendance from public.employee_attendance
 where employee_id=v_employee.id and work_date=v_today for update;
 if p_action='IN' then
  if found and v_attendance.check_in_at is not null then raise exception 'Already checked in today.'; end if;
  insert into public.employee_attendance(store_id,employee_id,work_date,check_in_at,attendance_status,recorded_by)
  values(v_employee.store_id,v_employee.id,v_today,now(),'PRESENT',auth.uid())
  on conflict(employee_id,work_date) do update set check_in_at=excluded.check_in_at,
   attendance_status='PRESENT',recorded_by=auth.uid();
 else
  if not found or v_attendance.check_in_at is null then raise exception 'Check in before checking out.'; end if;
  if v_attendance.check_out_at is not null then raise exception 'Already checked out today.'; end if;
  update public.employee_attendance set check_out_at=now() where id=v_attendance.id;
 end if;
end;
$fn$;
revoke all on function public.jbm_record_my_attendance(text) from public,anon;
grant execute on function public.jbm_record_my_attendance(text) to authenticated;

-- Create a discounted invoice atomically by calling the existing, tested invoice
-- transaction with discounted net rates, then enriching the same invoice rows.
-- A discount requires both apply and approval permissions; zero-discount invoices
-- remain compatible with the existing billing permission.
create or replace function public.create_discounted_sales_invoice(
 p_store_id uuid,
 p_customer_name text,
 p_customer_phone text,
 p_customer_email text,
 p_customer_trn text,
 p_items jsonb,
 p_notes text,
 p_discount_amount numeric,
 p_discount_reason text
)
returns uuid language plpgsql security definer
set search_path = pg_catalog, public
as $fn$
declare
 v_gross numeric(14,2);
 v_discount numeric(14,2) := coalesce(p_discount_amount,0);
 v_invoice_id uuid;
 v_net_items jsonb;
 v_line record;
 v_line_discount numeric(14,2);
 v_net_price numeric(14,6);
 v_remaining numeric(14,2);
 v_count integer;
 v_index integer := 0;
begin
 if auth.uid() is null or not public.is_verified_user() then
  raise exception 'Verified user required.';
 end if;
 if not public.jbm_has_permission(p_store_id,'billing_manage') then
  raise exception 'Billing permission or branch access denied.';
 end if;
 if p_items is null or jsonb_typeof(p_items)<>'array' or jsonb_array_length(p_items)=0 then
  raise exception 'Invoice must contain at least one item.';
 end if;
 if v_discount<0 then raise exception 'Discount cannot be negative.'; end if;
 if v_discount>0 and (nullif(trim(p_discount_reason),'') is null) then
  raise exception 'A reason is required for every discount.';
 end if;
 if v_discount>0 and (
   not public.jbm_has_permission(p_store_id,'billing_discount_apply')
   or not public.jbm_has_permission(p_store_id,'billing_discount_approve')
 ) then
  raise exception 'Discount application and approval permissions are required.';
 end if;
 select round(sum(round(x.quantity*x.unit_sale_price,2)),2),count(*)
 into v_gross,v_count
 from jsonb_to_recordset(p_items) as x(inventory_id uuid,quantity numeric,unit_sale_price numeric);
 if v_gross is null or v_gross<=0 or v_discount>v_gross then
  raise exception 'Discount must be less than or equal to the invoice subtotal.';
 end if;
 v_remaining:=v_discount;
 v_net_items:='[]'::jsonb;
 for v_line in
  select x.inventory_id,x.quantity,x.unit_sale_price, ord
  from jsonb_array_elements(p_items) with ordinality as e(value,ord)
  cross join lateral jsonb_to_record(e.value) as x(inventory_id uuid,quantity numeric,unit_sale_price numeric)
  order by ord
 loop
  v_index:=v_index+1;
  if v_line.quantity is null or v_line.quantity<=0 or v_line.unit_sale_price is null or v_line.unit_sale_price<0 then
   raise exception 'Invalid invoice line.';
  end if;
  if v_index=v_count then
   v_line_discount:=v_remaining;
  else
   v_line_discount:=round(round(v_line.quantity*v_line.unit_sale_price,2)/v_gross*v_discount,2);
   v_remaining:=v_remaining-v_line_discount;
  end if;
  v_net_price:=round((round(v_line.quantity*v_line.unit_sale_price,2)-v_line_discount)/v_line.quantity,6);
  v_net_items:=v_net_items || jsonb_build_array(jsonb_build_object(
   'inventory_id',v_line.inventory_id,'quantity',v_line.quantity,'unit_sale_price',v_net_price
  ));
 end loop;
 if exists(
  select 1
  from jsonb_to_recordset(v_net_items) as x(inventory_id uuid,quantity numeric,unit_sale_price numeric)
  join public.inventory i on i.id=x.inventory_id and i.store_id=p_store_id
  where x.unit_sale_price < coalesce(i.minimum_sale_price,0)
 ) then
  raise exception 'Discounted line price is below the approved minimum selling price.';
 end if;
 if (select count(*) from jsonb_to_recordset(p_items) as x(inventory_id uuid,quantity numeric,unit_sale_price numeric))
    <> (select count(distinct x.inventory_id) from jsonb_to_recordset(p_items) as x(inventory_id uuid,quantity numeric,unit_sale_price numeric)) then
  raise exception 'Duplicate inventory lines are not permitted in a discounted invoice.';
 end if;
 v_invoice_id:=public.create_sales_invoice(
  p_store_id,p_customer_name,p_customer_phone,p_customer_email,p_customer_trn,v_net_items,
  coalesce(p_notes,'') || case when v_discount>0 then ' | Discount: '||v_discount::text||' AED; '||trim(p_discount_reason) else '' end
 );
 update public.sales_invoices
 set discount_amount_aed=v_discount,
     discount_reason=nullif(trim(p_discount_reason),''),
     discount_approved_by=case when v_discount>0 then auth.uid() else null end
 where id=v_invoice_id;
 -- Match invoice lines by inventory ID. UI cart de-duplicates inventory lines.
 update public.sales_invoice_items si
 set list_unit_price=orig.unit_sale_price,
     discount_amount_aed=round(si.quantity*(orig.unit_sale_price-si.unit_sale_price),2)
 from jsonb_to_recordset(p_items) as orig(inventory_id uuid,quantity numeric,unit_sale_price numeric)
 where si.invoice_id=v_invoice_id and si.inventory_id=orig.inventory_id;
 insert into public.audit_logs(actor_id,store_id,action,entity_type,entity_id,details)
 values(auth.uid(),p_store_id,'INVOICE_DISCOUNT_RECORDED','sales_invoices',v_invoice_id::text,
  jsonb_build_object('discount_amount_aed',v_discount,'reason',p_discount_reason,'approved_by',auth.uid()));
 return v_invoice_id;
end;
$fn$;
revoke all on function public.create_discounted_sales_invoice(uuid,text,text,text,text,jsonb,text,numeric,text) from public,anon;
grant execute on function public.create_discounted_sales_invoice(uuid,text,text,text,text,jsonb,text,numeric,text) to authenticated;


-- Keep profile listing branch-scoped for delegated staff managers.
drop policy if exists "Profile view" on public.profiles;
create policy "Profile view" on public.profiles for select to authenticated
 using (
  id=auth.uid()
  or public.is_primary_owner()
  or (
   assigned_store_id is not null
   and public.jbm_has_permission(assigned_store_id,'staff_manage')
  )
  or exists(
   select 1 from public.admin_store_access asa
   where asa.user_id=auth.uid()
     and asa.store_id=profiles.assigned_store_id
     and public.jbm_has_permission(asa.store_id,'staff_manage')
  )
 );

-- A staff member may request leave only for their own linked employee record.
-- Managers may submit/maintain records only when explicitly authorized.
drop policy if exists leave_insert on public.employee_leave_requests;
create policy leave_insert on public.employee_leave_requests for insert to authenticated
 with check (
  public.jbm_has_permission(store_id,'leave_approve')
  or exists(
   select 1 from public.employees e
   where e.id=employee_leave_requests.employee_id
     and e.store_id=employee_leave_requests.store_id
     and e.profile_id=auth.uid()
  )
 );

-- Master Owner is immutable; four additional Main Admin accounts are permitted.
create or replace function public.enforce_profile_security()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $admin_guard$
declare
 v_owner uuid;
 v_is_owner boolean;
 v_is_admin boolean;
 v_can_manage_staff boolean;
 v_admin_count integer;
begin
 select owner_user_id into v_owner from public.system_ownership where singleton=true;
 v_is_owner := auth.uid() is not null and auth.uid()=v_owner;
 v_is_admin := public.is_main_admin();
 v_can_manage_staff :=
        (v_is_admin OR EXISTS(
            SELECT 1 FROM public.profiles p
            WHERE p.id=auth.uid() AND p.role='SUB_ADMIN'
        ))
        AND public.has_module_access('staff_manage');

 if TG_OP='DELETE' then
  if OLD.id=v_owner then raise exception 'Master Owner cannot be deleted.'; end if;
  if OLD.role='MAIN_ADMIN' and not v_is_owner then raise exception 'Only Master Owner can remove a Main Admin.'; end if;
  if OLD.role<>'MAIN_ADMIN' and not v_is_owner and not v_can_manage_staff then
   raise exception 'Staff management permission required.';
  end if;
  return OLD;
 end if;

 if TG_OP='INSERT' then
  if NEW.role='MAIN_ADMIN' and not v_is_owner then raise exception 'Only Master Owner can appoint Main Admins.'; end if;
  if NEW.role='MAIN_ADMIN' then
   perform pg_advisory_xact_lock(8642048);
   select count(*) into v_admin_count from public.profiles
    where role='MAIN_ADMIN' and id<>v_owner and is_active=true;
   if v_admin_count>=4 then raise exception 'Maximum of four additional Main Admins reached.'; end if;
  end if;
  return NEW;
 end if;

 if TG_OP='UPDATE' then
  if OLD.id=v_owner then
   NEW.role:='MAIN_ADMIN';
   NEW.is_verified:=true;
   NEW.is_active:=true;
   NEW.assigned_store_id:=null;
   return NEW;
  end if;
  if OLD.role is distinct from NEW.role and not v_is_owner then
   raise exception 'Only Master Owner can change user roles.';
  end if;
  if (OLD.role='MAIN_ADMIN' or NEW.role='MAIN_ADMIN') and not v_is_owner then
   if OLD.is_verified is distinct from NEW.is_verified
      or OLD.is_active is distinct from NEW.is_active
      or OLD.assigned_store_id is distinct from NEW.assigned_store_id then
    raise exception 'Only Master Owner can modify Main Admin security settings.';
   end if;
  end if;
  if OLD.role<>'MAIN_ADMIN' and NEW.role<>'MAIN_ADMIN'
     and not v_is_owner and not v_can_manage_staff then
   if OLD.is_verified is distinct from NEW.is_verified
      or OLD.is_active is distinct from NEW.is_active
      or OLD.assigned_store_id is distinct from NEW.assigned_store_id then
    raise exception 'Staff management permission required.';
   end if;
  end if;
  if NEW.role='MAIN_ADMIN' and NEW.is_active and (OLD.role<>'MAIN_ADMIN' or not OLD.is_active) then
   perform pg_advisory_xact_lock(8642048);
   select count(*) into v_admin_count from public.profiles
    where role='MAIN_ADMIN' and id<>v_owner and is_active=true;
   if v_admin_count>=4 then raise exception 'Maximum of four additional Main Admins reached.'; end if;
  end if;
  return NEW;
 end if;
 return null;
end;
$admin_guard$;

-- Revoke another Main Admin only through the immutable Master Owner identity.
create or replace function public.owner_revoke_main_admin(p_user_id uuid,p_reason text default null)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $revoke_admin$
declare
 v_owner uuid;
 v_target public.profiles%rowtype;
begin
 if auth.uid() is null then raise exception 'Authentication required.'; end if;
 select owner_user_id into v_owner from public.system_ownership where singleton=true;
 if auth.uid()<>v_owner or not public.is_primary_owner() then
  raise exception 'Only the Master Owner can revoke Main Admin access.';
 end if;
 if p_user_id=v_owner then raise exception 'Master Owner access cannot be revoked.'; end if;
 select * into v_target from public.profiles where id=p_user_id for update;
 if not found or v_target.role<>'MAIN_ADMIN' then raise exception 'Target Main Admin not found.'; end if;
 update public.profiles set is_active=false,is_verified=false where id=p_user_id;
 delete from public.admin_permissions where user_id=p_user_id;
 delete from public.admin_store_access where user_id=p_user_id;
 delete from public.user_store_permissions where user_id=p_user_id;
 update public.profiles
 set assigned_store_id=null,
     perm_view_dashboard=false,
     perm_billing=false,
     perm_stock_in=false,
     perm_view_landed_cost=false,
     perm_view_selling_price=false,
     perm_hrms_rent=false,
     perm_audit_logs=false,
     perm_manage_branches=false,
     perm_manage_users=false
 where id=p_user_id;
 insert into public.admin_permission_audit(actor_id,target_user_id,action,details)
 values(auth.uid(),p_user_id,'MAIN_ADMIN_ACCESS_REVOKED',
  jsonb_build_object('reason',nullif(trim(p_reason),''),'revoked_at',now()));
end;
$revoke_admin$;
revoke all on function public.owner_revoke_main_admin(uuid,text) from public,anon;
grant execute on function public.owner_revoke_main_admin(uuid,text) to authenticated;

-- The Master Owner may delegate explicit module and branch grants to Main Admins
-- and Sub Admins. All grants remain constrained by jbm_can_access_store().
create or replace function public.owner_grant_admin_permission(p_user_id uuid,p_permission_key text)
returns void language plpgsql security definer
set search_path=pg_catalog,public
as $grant$
begin
 if auth.uid() is null or not public.is_primary_owner() then
  raise exception 'Master Owner authorization required.';
 end if;
 if p_user_id is null or p_user_id=auth.uid() then
  raise exception 'Choose another administrator.';
 end if;
 if p_permission_key is null or p_permission_key !~ '^[a-z][a-z0-9_]{2,63}$' then
  raise exception 'Invalid permission key.';
 end if;
 if not exists(select 1 from public.profiles p where p.id=p_user_id and p.role in ('MAIN_ADMIN','SUB_ADMIN')) then
  raise exception 'Target account must be a Main Admin or Sub Admin.';
 end if;
 insert into public.admin_permissions(user_id,permission_key,granted_by)
 values(p_user_id,p_permission_key,auth.uid())
 on conflict(user_id,permission_key) do update
 set granted_by=excluded.granted_by,granted_at=now();
 insert into public.admin_permission_audit(actor_id,target_user_id,action,permission_key)
 values(auth.uid(),p_user_id,'PERMISSION_GRANTED',p_permission_key);
end;
$grant$;

create or replace function public.owner_revoke_admin_permission(p_user_id uuid,p_permission_key text)
returns void language plpgsql security definer
set search_path=pg_catalog,public
as $revoke$
begin
 if auth.uid() is null or not public.is_primary_owner() then
  raise exception 'Master Owner authorization required.';
 end if;
 if p_user_id is null or p_user_id=auth.uid() then
  raise exception 'Choose another administrator.';
 end if;
 if not exists(select 1 from public.profiles p where p.id=p_user_id and p.role in ('MAIN_ADMIN','SUB_ADMIN')) then
  raise exception 'Target account must be a Main Admin or Sub Admin.';
 end if;
 delete from public.admin_permissions where user_id=p_user_id and permission_key=p_permission_key;
 insert into public.admin_permission_audit(actor_id,target_user_id,action,permission_key)
 values(auth.uid(),p_user_id,'PERMISSION_REVOKED',p_permission_key);
end;
$revoke$;

create or replace function public.owner_grant_admin_store(p_user_id uuid,p_store_id uuid)
returns void language plpgsql security definer
set search_path=pg_catalog,public
as $grant$
begin
 if auth.uid() is null or not public.is_primary_owner() then
  raise exception 'Master Owner authorization required.';
 end if;
 if p_user_id is null or p_user_id=auth.uid() then
  raise exception 'Choose another administrator.';
 end if;
 if not exists(select 1 from public.profiles p where p.id=p_user_id and p.role in ('MAIN_ADMIN','SUB_ADMIN')) then
  raise exception 'Target account must be a Main Admin or Sub Admin.';
 end if;
 if not exists(select 1 from public.stores s where s.id=p_store_id) then
  raise exception 'Branch not found.';
 end if;
 insert into public.admin_store_access(user_id,store_id,granted_by)
 values(p_user_id,p_store_id,auth.uid())
 on conflict(user_id,store_id) do update
 set granted_by=excluded.granted_by,granted_at=now();
 insert into public.admin_permission_audit(actor_id,target_user_id,action,store_id)
 values(auth.uid(),p_user_id,'BRANCH_ACCESS_GRANTED',p_store_id);
end;
$grant$;

create or replace function public.owner_revoke_admin_store(p_user_id uuid,p_store_id uuid)
returns void language plpgsql security definer
set search_path=pg_catalog,public
as $revoke$
begin
 if auth.uid() is null or not public.is_primary_owner() then
  raise exception 'Master Owner authorization required.';
 end if;
 if p_user_id is null or p_user_id=auth.uid() then
  raise exception 'Choose another administrator.';
 end if;
 if not exists(select 1 from public.profiles p where p.id=p_user_id and p.role in ('MAIN_ADMIN','SUB_ADMIN')) then
  raise exception 'Target account must be a Main Admin or Sub Admin.';
 end if;
 delete from public.admin_store_access where user_id=p_user_id and store_id=p_store_id;
 insert into public.admin_permission_audit(actor_id,target_user_id,action,store_id)
 values(auth.uid(),p_user_id,'BRANCH_ACCESS_REVOKED',p_store_id);
end;
$revoke$;

revoke all on function public.owner_grant_admin_permission(uuid,text) from public,anon;
revoke all on function public.owner_revoke_admin_permission(uuid,text) from public,anon;
revoke all on function public.owner_grant_admin_store(uuid,uuid) from public,anon;
revoke all on function public.owner_revoke_admin_store(uuid,uuid) from public,anon;
grant execute on function public.owner_grant_admin_permission(uuid,text) to authenticated;
grant execute on function public.owner_revoke_admin_permission(uuid,text) to authenticated;
grant execute on function public.owner_grant_admin_store(uuid,uuid) to authenticated;
grant execute on function public.owner_revoke_admin_store(uuid,uuid) to authenticated;

-- Profile visibility for delegated branch managers.
-- A manager can see only profiles attached to a branch where staff_manage is granted.
drop policy if exists "Profile view" on public.profiles;
create policy "Profile view" on public.profiles for select to authenticated
 using (
  id=auth.uid()
  or public.is_primary_owner()
  or (
   assigned_store_id is not null
   and public.jbm_has_permission(assigned_store_id,'staff_manage')
  )
  or exists (
   select 1 from public.admin_store_access asa
   where asa.user_id=auth.uid()
     and asa.store_id=profiles.assigned_store_id
     and public.jbm_has_permission(asa.store_id,'staff_manage')
  )
 );

-- Public helpers reveal no protected records, but must not be callable as anon.
revoke all on function public.can_access_store(uuid) from public,anon;
revoke all on function public.has_module_access(text) from public,anon;
revoke all on function public.jbm_can_access_store(uuid) from public,anon;
revoke all on function public.jbm_has_permission(uuid,text) from public,anon;
grant execute on function public.can_access_store(uuid) to authenticated;
grant execute on function public.has_module_access(text) to authenticated;
grant execute on function public.jbm_can_access_store(uuid) to authenticated;
grant execute on function public.jbm_has_permission(uuid,text) to authenticated;


-- Employee self-service must not require staff-directory permission.
drop policy if exists employees_read on public.employees;
create policy employees_read on public.employees for select to authenticated
 using (
  profile_id=auth.uid()
  or public.jbm_has_permission(store_id,'employees_view')
 );

drop policy if exists attendance_read on public.employee_attendance;
create policy attendance_read on public.employee_attendance for select to authenticated
 using (
  exists(select 1 from public.employees e
   where e.id=employee_attendance.employee_id and e.profile_id=auth.uid())
  or public.jbm_has_permission(store_id,'attendance_view')
 );

drop policy if exists leave_read on public.employee_leave_requests;
create policy leave_read on public.employee_leave_requests for select to authenticated
 using (
  exists(select 1 from public.employees e
   where e.id=employee_leave_requests.employee_id and e.profile_id=auth.uid())
  or public.jbm_has_permission(store_id,'leave_view')
  or public.jbm_has_permission(store_id,'leave_approve')
 );

drop policy if exists shifts_read on public.employee_shifts;
create policy shifts_read on public.employee_shifts for select to authenticated
 using (
  exists(select 1 from public.employees e
   where e.id=employee_shifts.employee_id and e.profile_id=auth.uid())
  or public.jbm_has_permission(store_id,'shifts_view')
 );

-- Trigger/event functions are not public RPC endpoints.
revoke all on function public.enforce_profile_security() from public,anon,authenticated;
revoke all on function public.handle_new_user() from public,anon,authenticated;
revoke all on function public.handle_stock_transaction() from public,anon,authenticated;
revoke all on function public.protect_profile_security_fields() from public,anon,authenticated;
revoke all on function public.protect_main_admin_profile() from public,anon,authenticated;
revoke all on function public.rls_auto_enable() from public,anon,authenticated;


-- Harden existing financial and stock RPCs with branch-scoped permissions.
CREATE OR REPLACE FUNCTION public.create_sales_invoice(p_store_id uuid, p_customer_name text, p_customer_phone text, p_customer_email text, p_customer_trn text, p_items jsonb, p_notes text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$

DECLARE
    v_invoice_id uuid;
    v_invoice_no text;
    v_subtotal numeric(14,2);
    v_vat numeric(14,2);
    v_total numeric(14,2);

    v_item record;
    v_line_subtotal numeric(14,2);
    v_line_vat numeric(14,2);

    v_item_count integer;
BEGIN

    IF auth.uid() IS NULL
       OR NOT public.is_verified_user() THEN
        RAISE EXCEPTION 'Verified user required.';
    END IF;

    IF NOT public.jbm_has_permission(p_store_id,'billing_manage') THEN
        RAISE EXCEPTION 'Billing permission or branch access denied.';
    END IF;

    IF p_customer_name IS NULL
       OR length(trim(p_customer_name)) = 0 THEN
        RAISE EXCEPTION 'Customer name is required.';
    END IF;

    IF p_items IS NULL
       OR jsonb_typeof(p_items) <> 'array'
       OR jsonb_array_length(p_items) = 0 THEN
        RAISE EXCEPTION 'Invoice must contain at least one item.';
    END IF;

    -- Validate item structure and values.
    IF EXISTS (
        SELECT 1
        FROM jsonb_to_recordset(p_items)
        AS x(
            inventory_id uuid,
            quantity numeric,
            unit_sale_price numeric
        )
        WHERE x.inventory_id IS NULL
           OR x.quantity IS NULL
           OR x.quantity <= 0
           OR x.unit_sale_price IS NULL
           OR x.unit_sale_price < 0
    ) THEN
        RAISE EXCEPTION 'Invalid invoice item.';
    END IF;

    SELECT COUNT(*)
    INTO v_item_count
    FROM jsonb_to_recordset(p_items)
    AS x(
        inventory_id uuid,
        quantity numeric,
        unit_sale_price numeric
    );

    IF v_item_count > 200 THEN
        RAISE EXCEPTION 'Invoice item limit exceeded.';
    END IF;

    -- Lock inventory records in deterministic order.
    PERFORM i.id
    FROM public.inventory i
    JOIN (
        SELECT DISTINCT x.inventory_id
        FROM jsonb_to_recordset(p_items)
        AS x(
            inventory_id uuid,
            quantity numeric,
            unit_sale_price numeric
        )
    ) requested
      ON requested.inventory_id = i.id
    WHERE i.store_id = p_store_id
    ORDER BY i.id
    FOR UPDATE OF i;

    -- Every requested item must belong to this branch.
    IF EXISTS (
        SELECT 1
        FROM jsonb_to_recordset(p_items)
        AS x(
            inventory_id uuid,
            quantity numeric,
            unit_sale_price numeric
        )
        LEFT JOIN public.inventory i
          ON i.id = x.inventory_id
         AND i.store_id = p_store_id
        WHERE i.id IS NULL
    ) THEN
        RAISE EXCEPTION
            'An invoice item does not exist in this branch.';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM jsonb_to_recordset(p_items)
        AS x(inventory_id uuid, quantity numeric, unit_sale_price numeric)
        JOIN public.inventory i
          ON i.id=x.inventory_id AND i.store_id=p_store_id
        WHERE x.unit_sale_price < COALESCE(i.minimum_sale_price,0)
    ) THEN
        RAISE EXCEPTION 'Invoice price is below the approved minimum selling price.';
    END IF;

    -- Calculate subtotal and VAT per invoice line.
    SELECT
        ROUND(
            SUM(ROUND(x.quantity * x.unit_sale_price, 2)),
            2
        ),
        ROUND(
            SUM(
                ROUND(
                    ROUND(x.quantity * x.unit_sale_price, 2)
                    * 0.05,
                    2
                )
            ),
            2
        )
    INTO v_subtotal, v_vat
    FROM jsonb_to_recordset(p_items)
    AS x(
        inventory_id uuid,
        quantity numeric,
        unit_sale_price numeric
    );

    v_total := v_subtotal + v_vat;

    -- Generate unique invoice number.
    v_invoice_no :=
        'JBM-' ||
        to_char(clock_timestamp(), 'YYYYMM') ||
        '-' ||
        lpad(
            nextval('public.sales_invoice_number_seq')::text,
            6,
            '0'
        );

    INSERT INTO public.sales_invoices (
        invoice_no,
        store_id,
        customer_name,
        customer_phone,
        customer_email,
        customer_trn,
        subtotal_aed,
        vat_rate,
        vat_amount_aed,
        total_amount_aed,
        notes,
        created_by
    )
    VALUES (
        v_invoice_no,
        p_store_id,
        trim(p_customer_name),
        NULLIF(trim(p_customer_phone), ''),
        NULLIF(trim(p_customer_email), ''),
        NULLIF(trim(p_customer_trn), ''),
        v_subtotal,
        5,
        v_vat,
        v_total,
        p_notes,
        auth.uid()
    )
    RETURNING id INTO v_invoice_id;

    -- Create invoice lines and stock OUT transactions.
    FOR v_item IN
        SELECT
            x.inventory_id,
            x.quantity,
            x.unit_sale_price,
            i.sku,
            i.item_name,
            i.unit,
            i.base_purchase_price,
            i.transport_cost_per_unit,
            i.labor_cost_per_unit
        FROM jsonb_to_recordset(p_items)
        AS x(
            inventory_id uuid,
            quantity numeric,
            unit_sale_price numeric
        )
        JOIN public.inventory i
          ON i.id = x.inventory_id
         AND i.store_id = p_store_id
        ORDER BY i.id
    LOOP

        v_line_subtotal :=
            ROUND(v_item.quantity * v_item.unit_sale_price, 2);

        v_line_vat :=
            ROUND(v_line_subtotal * 0.05, 2);

        INSERT INTO public.sales_invoice_items (
            invoice_id,
            inventory_id,
            sku,
            item_name,
            unit,
            quantity,
            unit_sale_price,
            line_subtotal_aed,
            vat_amount_aed,
            line_total_aed
        )
        VALUES (
            v_invoice_id,
            v_item.inventory_id,
            v_item.sku,
            v_item.item_name,
            v_item.unit,
            v_item.quantity,
            v_item.unit_sale_price,
            v_line_subtotal,
            v_line_vat,
            v_line_subtotal + v_line_vat
        );

        -- The existing stock trigger deducts inventory exactly once.
        INSERT INTO public.stock_transactions (
            store_id,
            item_id,
            txn_type,
            quantity,
            base_unit_cost,
            total_transport_charge,
            total_labor_charge,
            unit_sale_price,
            customer_or_supplier,
            created_by,
            invoice_no,
            customer_trn,
            subtotal_aed,
            vat_rate,
            vat_amount_aed
        )
        VALUES (
            p_store_id,
            v_item.inventory_id,
            'OUT',
            v_item.quantity,
            COALESCE(v_item.base_purchase_price, 0),
            COALESCE(v_item.transport_cost_per_unit, 0)
                * v_item.quantity,
            COALESCE(v_item.labor_cost_per_unit, 0)
                * v_item.quantity,
            v_item.unit_sale_price,
            trim(p_customer_name),
            auth.uid(),
            v_invoice_no,
            NULLIF(trim(p_customer_trn), ''),
            v_line_subtotal,
            5,
            v_line_vat
        );

    END LOOP;

    -- Audit invoice creation.
    INSERT INTO public.audit_logs (
        actor_id,
        store_id,
        action,
        entity_type,
        entity_id,
        details
    )
    VALUES (
        auth.uid(),
        p_store_id,
        'SALES_INVOICE_CREATED',
        'sales_invoices',
        v_invoice_id::text,
        jsonb_build_object(
            'invoice_no', v_invoice_no,
            'customer_name', trim(p_customer_name),
            'item_count', v_item_count,
            'subtotal', v_subtotal,
            'vat', v_vat,
            'total', v_total
        )
    );

    RETURN v_invoice_id;
END;
$function$


CREATE OR REPLACE FUNCTION public.record_stock_in(p_store_id uuid, p_inventory_id uuid, p_new_item jsonb, p_quantity numeric, p_base_unit_cost numeric, p_transport_per_unit numeric, p_labor_per_unit numeric, p_sale_price numeric, p_supplier text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_profile public.profiles%ROWTYPE;
  v_item_id uuid;
  v_item public.inventory%ROWTYPE;
  v_sku text;
  v_name text;
  v_unit text;
  v_min_alert numeric;
  v_base numeric := COALESCE(p_base_unit_cost, 0);
  v_transport numeric := COALESCE(p_transport_per_unit, 0);
  v_labor numeric := COALESCE(p_labor_per_unit, 0);
  v_sale numeric := COALESCE(p_sale_price, 0);
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required';
  END IF;

  SELECT * INTO v_profile
  FROM public.profiles
  WHERE id = v_uid;

  IF NOT FOUND
     OR NOT COALESCE(v_profile.is_verified, false)
     OR NOT COALESCE(v_profile.is_active, false) THEN
    RAISE EXCEPTION 'Account is not approved and active';
  END IF;

  IF p_store_id IS NULL OR NOT public.jbm_has_permission(p_store_id,'stock_in') THEN
    RAISE EXCEPTION 'Stock-in permission or branch access denied';
  END IF;

  IF p_quantity IS NULL OR p_quantity <= 0 THEN
    RAISE EXCEPTION 'Quantity must be greater than zero';
  END IF;
  IF v_base < 0 OR v_transport < 0 OR v_labor < 0 OR v_sale < 0 THEN
    RAISE EXCEPTION 'Costs and sale price cannot be negative';
  END IF;
  IF p_inventory_id IS NOT NULL AND p_new_item IS NOT NULL THEN
    RAISE EXCEPTION 'Provide either an existing inventory item or new item details, not both';
  END IF;

  IF p_inventory_id IS NULL THEN
    IF jsonb_typeof(p_new_item) IS DISTINCT FROM 'object' THEN
      RAISE EXCEPTION 'New item details are required';
    END IF;

    v_sku := upper(trim(COALESCE(p_new_item->>'sku', '')));
    v_name := trim(COALESCE(p_new_item->>'item_name', ''));
    v_unit := trim(COALESCE(p_new_item->>'unit', ''));
    IF v_sku = '' OR v_name = '' OR v_unit = '' THEN
      RAISE EXCEPTION 'New item requires SKU, item name and unit';
    END IF;

    BEGIN
      v_min_alert := COALESCE(NULLIF(p_new_item->>'min_stock_alert', '')::numeric, 10);
    EXCEPTION WHEN invalid_text_representation THEN
      RAISE EXCEPTION 'Minimum stock alert must be numeric';
    END;
    IF v_min_alert < 0 THEN
      RAISE EXCEPTION 'Minimum stock alert cannot be negative';
    END IF;

    IF v_sale > 0 AND NOT public.jbm_has_permission(p_store_id,'pricing_manage') THEN
      RAISE EXCEPTION 'Pricing permission required to set an initial selling price.';
    END IF;

    INSERT INTO public.inventory (
      store_id, sku, item_name, description, unit, current_stock, min_stock_alert,
      base_purchase_price, transport_cost_per_unit, labor_cost_per_unit,
      true_landed_cost, base_cost, transport_cost, labor_cost,
      sale_price, unsold_stock_value, updated_at
    ) VALUES (
      p_store_id, v_sku, v_name, NULLIF(trim(COALESCE(p_new_item->>'description','')),''), v_unit, 0, v_min_alert,
      0, 0, 0, 0, 0, 0, 0, v_sale, 0, now()
    ) RETURNING id INTO v_item_id;
  ELSE
    SELECT * INTO v_item
    FROM public.inventory
    WHERE id = p_inventory_id AND store_id = p_store_id
    FOR UPDATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Inventory item not found in the selected branch';
    END IF;
    v_item_id := v_item.id;

    IF v_sale > 0 AND v_sale IS DISTINCT FROM v_item.sale_price THEN
      IF NOT public.jbm_has_permission(p_store_id,'pricing_manage') THEN
        RAISE EXCEPTION 'Pricing permission required to change the selling price during stock-in.';
      END IF;
      IF v_sale < COALESCE(v_item.minimum_sale_price,0) THEN
        RAISE EXCEPTION 'Selling price cannot be below the approved minimum price.';
      END IF;
      UPDATE public.inventory
      SET sale_price = v_sale, updated_at = now()
      WHERE id = v_item_id;
      INSERT INTO public.inventory_price_history(store_id,inventory_id,old_sale_price,new_sale_price,reason,changed_by,approved_by)
      VALUES(p_store_id,v_item_id,v_item.sale_price,v_sale,'Price changed during stock-in',v_uid,v_uid);
    END IF;
  END IF;

  -- The existing BEFORE INSERT stock_transactions trigger updates current_stock.
  -- Transport and labour are entered per unit but stored as transaction totals.
  INSERT INTO public.stock_transactions (
    store_id, item_id, txn_type, quantity, base_unit_cost,
    total_transport_charge, total_labor_charge, unit_sale_price,
    customer_or_supplier, created_by, subtotal_aed, vat_rate, vat_amount_aed
  ) VALUES (
    p_store_id, v_item_id, 'IN', p_quantity, v_base,
    v_transport * p_quantity, v_labor * p_quantity, v_sale,
    NULLIF(trim(COALESCE(p_supplier, '')), ''), v_uid,
    (v_base + v_transport + v_labor) * p_quantity, 0, 0
  );

  INSERT INTO public.audit_logs (
    actor_id, store_id, action, entity_type, entity_id, details
  ) VALUES (
    v_uid, p_store_id, 'STOCK_IN', 'INVENTORY', v_item_id,
    jsonb_build_object(
      'quantity', p_quantity,
      'base_unit_cost', v_base,
      'transport_per_unit', v_transport,
      'labor_per_unit', v_labor,
      'sale_price', v_sale,
      'supplier', p_supplier,
      'source', 'record_stock_in'
    )
  );

  RETURN v_item_id;
END;
$function$


CREATE OR REPLACE FUNCTION public.record_sales_invoice_payment(p_invoice_id uuid, p_amount numeric, p_payment_method text, p_reference text DEFAULT NULL::text, p_notes text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$

DECLARE
    v_invoice public.sales_invoices%ROWTYPE;
    v_payment_id uuid;
    v_new_paid numeric;
BEGIN

    IF auth.uid() IS NULL
       OR NOT public.is_verified_user() THEN
        RAISE EXCEPTION 'Verified user required.';
    END IF;

    IF p_amount IS NULL OR p_amount <= 0 THEN
        RAISE EXCEPTION 'Payment must be greater than zero.';
    END IF;

    SELECT *
    INTO v_invoice
    FROM public.sales_invoices
    WHERE id = p_invoice_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Invoice not found.';
    END IF;

    IF NOT public.jbm_has_permission(v_invoice.store_id,'billing_manage') THEN
        RAISE EXCEPTION 'Billing access denied.';
    END IF;

    IF v_invoice.invoice_status <> 'ISSUED' THEN
        RAISE EXCEPTION 'Only issued invoices accept payments.';
    END IF;

    IF p_amount > v_invoice.total_amount_aed
                    - v_invoice.amount_paid_aed THEN
        RAISE EXCEPTION 'Payment exceeds outstanding balance.';
    END IF;

    IF p_payment_method NOT IN (
        'CASH', 'CARD', 'BANK_TRANSFER', 'CHEQUE', 'OTHER'
    ) THEN
        RAISE EXCEPTION 'Invalid payment method.';
    END IF;

    INSERT INTO public.sales_invoice_payments (
        invoice_id,
        amount_aed,
        payment_method,
        payment_reference,
        notes,
        received_by
    )
    VALUES (
        p_invoice_id,
        p_amount,
        p_payment_method,
        p_reference,
        p_notes,
        auth.uid()
    )
    RETURNING id INTO v_payment_id;

    v_new_paid := v_invoice.amount_paid_aed + p_amount;

    UPDATE public.sales_invoices
    SET
        amount_paid_aed = v_new_paid,
        balance_due_aed = GREATEST(total_amount_aed - v_new_paid, 0),
        payment_status =
            CASE
                WHEN v_new_paid >= total_amount_aed THEN 'PAID'
                ELSE 'PARTIAL'
            END
    WHERE id = p_invoice_id;

    INSERT INTO public.audit_logs (
        actor_id,
        store_id,
        action,
        entity_type,
        entity_id,
        details
    )
    VALUES (
        auth.uid(),
        v_invoice.store_id,
        'SALES_INVOICE_PAYMENT_RECORDED',
        'sales_invoice_payments',
        v_payment_id::text,
        jsonb_build_object(
            'invoice_id', p_invoice_id,
            'amount', p_amount,
            'method', p_payment_method,
            'new_paid_total', v_new_paid
        )
    );

    RETURN v_payment_id;
END;
$function$


CREATE OR REPLACE FUNCTION public.record_purchase(p_purchase_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
DECLARE
    v_purchase public.purchase_headers%ROWTYPE;
    v_item RECORD;
    v_total_line_value NUMERIC;
    v_total_quantity NUMERIC;
    v_allocation NUMERIC;
    v_item_count INTEGER;
BEGIN
    IF auth.uid() IS NULL
       OR NOT public.is_verified_user() THEN
        RAISE EXCEPTION 'Authenticated, verified user required.';
    END IF;

    SELECT *
    INTO v_purchase
    FROM public.purchase_headers
    WHERE id = p_purchase_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Purchase not found.';
    END IF;

    IF NOT public.jbm_has_permission(v_purchase.store_id,'purchasing_manage') THEN
        RAISE EXCEPTION 'Purchase access denied.';
    END IF;

    IF v_purchase.status <> 'DRAFT' THEN
        RAISE EXCEPTION 'Only DRAFT purchases can be recorded.';
    END IF;

    IF COALESCE(v_purchase.transport_cost, 0) < 0
       OR COALESCE(v_purchase.labour_cost, 0) < 0
       OR COALESCE(v_purchase.subtotal, 0) < 0
       OR COALESCE(v_purchase.vat_amount, 0) < 0 THEN
        RAISE EXCEPTION 'Purchase costs cannot be negative.';
    END IF;

    -- Lock all purchase items before validation.
    PERFORM id
    FROM public.purchase_items
    WHERE purchase_id = p_purchase_id
    ORDER BY id
    FOR UPDATE;

    SELECT
        COUNT(*),
        COALESCE(SUM(line_total), 0),
        COALESCE(SUM(quantity), 0)
    INTO
        v_item_count,
        v_total_line_value,
        v_total_quantity
    FROM public.purchase_items
    WHERE purchase_id = p_purchase_id;

    IF v_item_count = 0 OR v_total_quantity <= 0 THEN
        RAISE EXCEPTION 'Purchase has no valid items.';
    END IF;

    -- Validate every purchase line.
    IF EXISTS (
        SELECT 1
        FROM public.purchase_items pi
        LEFT JOIN public.inventory i
          ON i.id = pi.inventory_id
         AND i.store_id = v_purchase.store_id
        WHERE pi.purchase_id = p_purchase_id
          AND (
              pi.inventory_id IS NULL
              OR i.id IS NULL
              OR pi.quantity IS NULL
              OR pi.quantity <= 0
              OR pi.unit_cost IS NULL
              OR pi.unit_cost < 0
              OR pi.line_total IS NULL
              OR pi.line_total < 0
              OR ABS(
                  pi.line_total - (pi.quantity * pi.unit_cost)
              ) > 0.01
          )
    ) THEN
        RAISE EXCEPTION
            'Invalid purchase item, branch, quantity or line total.';
    END IF;

    -- Validate purchase subtotal against item totals.
    IF ABS(
        COALESCE(v_purchase.subtotal, 0) - v_total_line_value
    ) > 0.01 THEN
        RAISE EXCEPTION
            'Purchase subtotal does not match purchase item totals.';
    END IF;

    -- Record stock movements.
    FOR v_item IN
        SELECT *
        FROM public.purchase_items
        WHERE purchase_id = p_purchase_id
        ORDER BY id
    LOOP
        IF v_total_line_value > 0 THEN
            v_allocation :=
                v_item.line_total / v_total_line_value;
        ELSE
            v_allocation :=
                v_item.quantity / v_total_quantity;
        END IF;

        INSERT INTO public.stock_transactions (
            store_id,
            item_id,
            txn_type,
            quantity,
            base_unit_cost,
            total_transport_charge,
            total_labor_charge,
            unit_sale_price,
            customer_or_supplier,
            created_by
        )
        VALUES (
            v_purchase.store_id,
            v_item.inventory_id,
            'IN',
            v_item.quantity,
            v_item.unit_cost,
            COALESCE(v_purchase.transport_cost, 0) * v_allocation,
            COALESCE(v_purchase.labour_cost, 0) * v_allocation,
            0,
            COALESCE(
                v_purchase.supplier_invoice_no,
                'Purchase ' || p_purchase_id::TEXT
            ),
            auth.uid()
        );
    END LOOP;

    UPDATE public.purchase_headers
    SET
        status = 'RECORDED',
        recorded_at = NOW(),
        recorded_by = auth.uid()
    WHERE id = p_purchase_id
      AND status = 'DRAFT';

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Purchase could not be finalized.';
    END IF;

    INSERT INTO public.audit_logs (
        actor_id,
        store_id,
        action,
        entity_type,
        entity_id,
        details
    )
    VALUES (
        auth.uid(),
        v_purchase.store_id,
        'PURCHASE_RECORDED',
        'purchase_headers',
        p_purchase_id::TEXT,
        jsonb_build_object(
            'item_count', v_item_count,
            'total_quantity', v_total_quantity,
            'subtotal', v_purchase.subtotal,
            'transport_cost', v_purchase.transport_cost,
            'labour_cost', v_purchase.labour_cost,
            'total_line_value', v_total_line_value
        )
    );
END;
$function$


CREATE OR REPLACE FUNCTION public.reverse_stock_transaction(p_transaction_id uuid, p_reason text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
DECLARE
    v_original public.stock_transactions%ROWTYPE;
    v_reversal_id UUID;
    v_reversal_type TEXT;
BEGIN
    IF auth.uid() IS NULL
       OR NOT public.is_verified_user() THEN
        RAISE EXCEPTION
            'Authenticated, verified user required.';
    END IF;

    IF p_reason IS NULL OR length(trim(p_reason)) < 5 THEN
        RAISE EXCEPTION
            'Provide a meaningful reversal reason.';
    END IF;

    -- Lock original transaction to prevent concurrent reversals.
    SELECT *
    INTO v_original
    FROM public.stock_transactions
    WHERE id = p_transaction_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Stock transaction not found.';
    END IF;

    IF NOT public.jbm_can_access_store(v_original.store_id) THEN
        RAISE EXCEPTION 'Branch access denied.';
    END IF;

    -- Only supported transaction types can be reversed.
    IF v_original.txn_type = 'IN' THEN
        v_reversal_type := 'OUT';

        IF NOT public.jbm_has_permission(v_original.store_id,'stock_out') THEN
            RAISE EXCEPTION
                'Stock-out permission required to reverse this receipt.';
        END IF;

    ELSIF v_original.txn_type = 'OUT' THEN
        v_reversal_type := 'IN';

        IF NOT public.jbm_has_permission(v_original.store_id,'stock_in') THEN
            RAISE EXCEPTION
                'Stock-in permission required to reverse this issue.';
        END IF;

    ELSE
        RAISE EXCEPTION
            'Unsupported original transaction type.';
    END IF;

    -- Prevent duplicate reversal.
    IF EXISTS (
        SELECT 1
        FROM public.stock_transaction_reversals
        WHERE original_transaction_id = p_transaction_id
    ) THEN
        RAISE EXCEPTION
            'This stock transaction has already been reversed.';
    END IF;

    -- Insert the opposite transaction.
    -- Existing stock trigger updates inventory exactly once.
    INSERT INTO public.stock_transactions (
        store_id,
        item_id,
        txn_type,
        quantity,
        base_unit_cost,
        total_transport_charge,
        total_labor_charge,
        unit_sale_price,
        customer_or_supplier,
        created_by,
        invoice_no,
        customer_trn,
        subtotal_aed,
        vat_rate,
        vat_amount_aed
    )
    VALUES (
        v_original.store_id,
        v_original.item_id,
        v_reversal_type,
        v_original.quantity,
        COALESCE(v_original.base_unit_cost, 0),
        COALESCE(v_original.total_transport_charge, 0),
        COALESCE(v_original.total_labor_charge, 0),
        COALESCE(v_original.unit_sale_price, 0),
        'REVERSAL: ' || p_transaction_id::TEXT,
        auth.uid(),
        'REV-' || p_transaction_id::TEXT,
        v_original.customer_trn,
        0,
        COALESCE(v_original.vat_rate, 0),
        0
    )
    RETURNING id INTO v_reversal_id;

    -- Record the relationship.
    INSERT INTO public.stock_transaction_reversals (
        original_transaction_id,
        reversal_transaction_id,
        store_id,
        reason,
        created_by
    )
    VALUES (
        p_transaction_id,
        v_reversal_id,
        v_original.store_id,
        trim(p_reason),
        auth.uid()
    );

    -- Audit the correction.
    INSERT INTO public.audit_logs (
        actor_id,
        store_id,
        action,
        entity_type,
        entity_id,
        details
    )
    VALUES (
        auth.uid(),
        v_original.store_id,
        'STOCK_TRANSACTION_REVERSED',
        'stock_transactions',
        p_transaction_id::TEXT,
        jsonb_build_object(
            'original_transaction_id', p_transaction_id,
            'reversal_transaction_id', v_reversal_id,
            'original_type', v_original.txn_type,
            'reversal_type', v_reversal_type,
            'quantity', v_original.quantity,
            'reason', trim(p_reason)
        )
    );

    RETURN v_reversal_id;
END;
$function$



-- Profile updates must be branch-scoped for delegated staff managers.
drop policy if exists owner_and_authorized_admin_update_profiles on public.profiles;
create policy owner_and_authorized_admin_update_profiles on public.profiles
 for update to authenticated
 using (
  public.is_primary_owner()
  or (
   assigned_store_id is not null
   and public.jbm_has_permission(assigned_store_id,'staff_manage')
  )
  or exists(
   select 1 from public.admin_store_access asa
   where asa.user_id=auth.uid()
     and asa.store_id=profiles.assigned_store_id
     and public.jbm_has_permission(asa.store_id,'staff_manage')
  )
 )
 with check (
  public.is_primary_owner()
  or (
   assigned_store_id is not null
   and public.jbm_has_permission(assigned_store_id,'staff_manage')
  )
  or exists(
   select 1 from public.admin_store_access asa
   where asa.user_id=auth.uid()
     and asa.store_id=profiles.assigned_store_id
     and public.jbm_has_permission(asa.store_id,'staff_manage')
  )
 );


-- Restrict helper RPCs to authenticated users; keep only required helpers callable.
revoke all on function public.get_my_role() from public,anon;
revoke all on function public.get_my_store() from public,anon;
revoke all on function public.has_admin_permission(text) from public,anon;
revoke all on function public.is_active_verified_user() from public,anon;
revoke all on function public.is_main_admin() from public,anon;
revoke all on function public.is_primary_owner() from public,anon;
revoke all on function public.is_verified_user() from public,anon;
grant execute on function public.get_my_role() to authenticated;
grant execute on function public.get_my_store() to authenticated;
grant execute on function public.has_admin_permission(text) to authenticated;
grant execute on function public.is_active_verified_user() to authenticated;
grant execute on function public.is_main_admin() to authenticated;
grant execute on function public.is_primary_owner() to authenticated;
grant execute on function public.is_verified_user() to authenticated;

commit;
