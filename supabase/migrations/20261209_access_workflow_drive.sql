-- Julfar ERP: delegated authority, multi-branch work management and Google Drive OAuth storage.
-- Additive migration. Does not alter existing profiles or grants.
begin;

create table if not exists public.jbm_role_catalog (
  role_key text primary key,
  display_name text not null,
  role_family text not null check (role_family in ('EXECUTIVE','BRANCH_MANAGEMENT','FUNCTIONAL_MANAGEMENT','OPERATIONS','SALES','SUPPORT')),
  description text not null,
  is_system_role boolean not null default true,
  created_at timestamptz not null default now()
);
insert into public.jbm_role_catalog(role_key,display_name,role_family,description) values
 ('MAIN_ADMIN','Main Admin','EXECUTIVE','Global owner-level administration; reserved for the primary owner and explicitly authorised main administrators.'),
 ('SUB_ADMIN','Sub Admin','EXECUTIVE','Delegated administration within explicitly assigned authority and branches.'),
 ('STORE_MANAGER','Store Manager','BRANCH_MANAGEMENT','Runs one or more assigned stores and supervises branch operations.'),
 ('PERSONNEL_MANAGER','Personnel / HR Manager','FUNCTIONAL_MANAGEMENT','Manages assigned HR workflows; salary access is a separate permission.'),
 ('STORE_LEAD','Store Lead','OPERATIONS','Coordinates daily store floor and stock work.'),
 ('SALES_MANAGER','Sales Manager','SALES','Supervises sales teams, targets and sales approvals within assigned scope.'),
 ('SALES_LEAD','Sales Lead','SALES','Leads assigned sales staff and sales tasks.'),
 ('SALES_EXECUTIVE','Sales Executive','SALES','Handles assigned customer and sales activities.'),
 ('BILLING_EXECUTIVE','Billing Executive','OPERATIONS','Creates invoices and receives payments within assigned scope.'),
 ('PURCHASING_MANAGER','Purchasing Manager','FUNCTIONAL_MANAGEMENT','Manages purchasing and supplier workflows within assigned scope.'),
 ('STOCK_CONTROLLER','Stock Controller','OPERATIONS','Manages authorised stock movements and counts.'),
 ('ACCOUNTANT','Accountant','FUNCTIONAL_MANAGEMENT','Handles finance and reporting permissions explicitly granted.'),
 ('STAFF','Staff','SUPPORT','Basic employee account with only explicitly granted access.')
on conflict (role_key) do nothing;

create table if not exists public.jbm_user_branch_scope (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  scope_type text not null check(scope_type in ('ALL_BRANCHES','SELECTED_BRANCHES')),
  store_id uuid references public.stores(id) on delete cascade,
  granted_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  check ((scope_type='ALL_BRANCHES' and store_id is null) or (scope_type='SELECTED_BRANCHES' and store_id is not null)),
  unique(user_id,store_id)
);
create index if not exists jbm_user_branch_scope_lookup on public.jbm_user_branch_scope(user_id,scope_type,store_id);

create table if not exists public.jbm_user_permissions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  permission_key text not null check(permission_key ~ '^[a-z][a-z0-9_]{2,63}$'),
  store_id uuid references public.stores(id) on delete cascade,
  granted boolean not null default true,
  granted_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  unique(user_id,permission_key,store_id)
);
create index if not exists jbm_user_permissions_lookup on public.jbm_user_permissions(user_id,store_id,permission_key);

create table if not exists public.jbm_reporting_lines (
  id uuid primary key default gen_random_uuid(),
  manager_user_id uuid not null references public.profiles(id) on delete cascade,
  member_user_id uuid not null references public.profiles(id) on delete cascade,
  store_id uuid references public.stores(id) on delete cascade,
  created_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  check(manager_user_id <> member_user_id),
  unique(manager_user_id,member_user_id,store_id)
);
create index if not exists jbm_reporting_lines_manager on public.jbm_reporting_lines(manager_user_id,store_id);

create table if not exists public.jbm_work_tasks (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  description text,
  store_id uuid references public.stores(id),
  department text not null check(department in ('SALES','BILLING','PURCHASING','INVENTORY','HRMS','FINANCE','OPERATIONS','ADMIN')),
  priority text not null default 'NORMAL' check(priority in ('LOW','NORMAL','HIGH','URGENT')),
  status text not null default 'OPEN' check(status in ('OPEN','ASSIGNED','IN_PROGRESS','BLOCKED','REVIEW','COMPLETED','CANCELLED')),
  assigned_to uuid references public.profiles(id),
  assigned_by uuid not null references public.profiles(id),
  due_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists jbm_work_tasks_assignee on public.jbm_work_tasks(assigned_to,status,due_at);
create index if not exists jbm_work_tasks_store on public.jbm_work_tasks(store_id,status);

create table if not exists public.jbm_work_task_events (
  id uuid primary key default gen_random_uuid(),
  task_id uuid not null references public.jbm_work_tasks(id) on delete cascade,
  actor_id uuid not null references public.profiles(id),
  event_type text not null check(event_type in ('CREATED','ASSIGNED','REASSIGNED','STATUS_CHANGED','COMMENTED','COMPLETED','CANCELLED')),
  from_value text,
  to_value text,
  note text,
  created_at timestamptz not null default now()
);
create index if not exists jbm_work_task_events_task on public.jbm_work_task_events(task_id,created_at);

create table if not exists public.jbm_google_drive_connections (
  id uuid primary key default gen_random_uuid(),
  owner_user_id uuid not null unique references public.profiles(id) on delete cascade,
  google_email text,
  refresh_token_ciphertext text not null,
  token_iv text not null,
  token_auth_tag text not null,
  encryption_version integer not null default 1,
  drive_folder_id text,
  connected_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

do $$
declare t text;
begin
 foreach t in array array['jbm_role_catalog','jbm_user_branch_scope','jbm_user_permissions','jbm_reporting_lines','jbm_work_tasks','jbm_work_task_events','jbm_google_drive_connections'] loop
  execute format('alter table public.%I enable row level security',t);
  execute format('revoke all on public.%I from anon, authenticated',t);
 end loop;
end $$;

commit;