-- Fix owner permission grants for all verified staff roles without promoting users.
begin;
-- Ensure scope tables exist before permission functions reference them.
create table if not exists public.admin_store_scope (
 user_id uuid primary key references public.profiles(id) on delete cascade,
 all_branches boolean not null default false,
 granted_by uuid not null references public.profiles(id),
 granted_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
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
create table if not exists public.jbm_user_permissions (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references public.profiles(id) on delete cascade,
 permission_key text not null,
 store_id uuid references public.stores(id) on delete cascade,
 granted boolean not null default true,
 granted_by uuid not null references public.profiles(id),
 created_at timestamptz not null default now(),
 unique(user_id,permission_key,store_id)
);
alter table public.admin_store_scope enable row level security;
alter table public.jbm_user_branch_scope enable row level security;
alter table public.jbm_user_permissions enable row level security;
revoke all on public.admin_store_scope,public.jbm_user_branch_scope,public.jbm_user_permissions from anon,authenticated;


create or replace function public.owner_grant_admin_permission(p_user_id uuid, p_permission_key text)
returns void language plpgsql security definer set search_path=pg_catalog,public as $$
begin
  if not public.is_primary_owner() then raise exception 'Primary Owner authorization required.'; end if;
  if p_user_id = auth.uid() then raise exception 'Owner permissions cannot be modified here.'; end if;
  if p_permission_key !~ '^[a-z][a-z0-9_]{2,63}$' then raise exception 'Invalid permission key.'; end if;
  if not exists(select 1 from public.profiles where id=p_user_id and is_active=true and is_verified=true) then
    raise exception 'Target account must be active and verified.';
  end if;
  insert into public.admin_permissions(user_id,permission_key,granted_by)
  values(p_user_id,p_permission_key,auth.uid())
  on conflict(user_id,permission_key) do update set granted_by=excluded.granted_by,granted_at=now();
  insert into public.admin_permission_audit(actor_id,target_user_id,action,permission_key,details)
  values(auth.uid(),p_user_id,'PERMISSION_GRANTED',p_permission_key,jsonb_build_object('target_role',(select role from public.profiles where id=p_user_id)));
end $$;

create or replace function public.owner_revoke_admin_permission(p_user_id uuid, p_permission_key text)
returns void language plpgsql security definer set search_path=pg_catalog,public as $$
begin
  if not public.is_primary_owner() then raise exception 'Primary Owner authorization required.'; end if;
  if p_user_id = auth.uid() then raise exception 'Owner permissions cannot be modified here.'; end if;
  delete from public.admin_permissions where user_id=p_user_id and permission_key=p_permission_key;
  insert into public.admin_permission_audit(actor_id,target_user_id,action,permission_key)
  values(auth.uid(),p_user_id,'PERMISSION_REVOKED',p_permission_key);
end $$;

create or replace function public.owner_grant_admin_store(p_user_id uuid, p_store_id uuid)
returns void language plpgsql security definer set search_path=pg_catalog,public as $$
begin
  if not public.is_primary_owner() then raise exception 'Primary Owner authorization required.'; end if;
  if p_user_id = auth.uid() then raise exception 'Owner branch scope cannot be modified here.'; end if;
  if not exists(select 1 from public.profiles where id=p_user_id and is_active=true and is_verified=true) then
    raise exception 'Target account must be active and verified.';
  end if;
  if not exists(select 1 from public.stores where id=p_store_id) then raise exception 'Branch not found.'; end if;
  insert into public.admin_store_access(user_id,store_id,granted_by)
  values(p_user_id,p_store_id,auth.uid())
  on conflict(user_id,store_id) do update set granted_by=excluded.granted_by,granted_at=now();
  insert into public.admin_permission_audit(actor_id,target_user_id,action,store_id)
  values(auth.uid(),p_user_id,'BRANCH_ACCESS_GRANTED',p_store_id);
end $$;

create or replace function public.owner_revoke_admin_store(p_user_id uuid, p_store_id uuid)
returns void language plpgsql security definer set search_path=pg_catalog,public as $$
begin
  if not public.is_primary_owner() then raise exception 'Primary Owner authorization required.'; end if;
  if p_user_id = auth.uid() then raise exception 'Owner branch scope cannot be modified here.'; end if;
  delete from public.admin_store_access where user_id=p_user_id and store_id=p_store_id;
  insert into public.admin_permission_audit(actor_id,target_user_id,action,store_id)
  values(auth.uid(),p_user_id,'BRANCH_ACCESS_REVOKED',p_store_id);
end $$;

create or replace function public.owner_set_profile_access_flag(p_user_id uuid,p_field text,p_value boolean)
returns void language plpgsql security definer set search_path=pg_catalog,public as $$
begin
  if not public.is_primary_owner() then raise exception 'Primary Owner authorization required.'; end if;
  if p_user_id=auth.uid() then raise exception 'Owner access flags cannot be changed here.'; end if;
  if not exists(select 1 from public.profiles where id=p_user_id and is_active=true) then raise exception 'Target account not found or inactive.'; end if;
  case p_field
    when 'is_verified' then update public.profiles set is_verified=p_value where id=p_user_id;
    when 'is_active' then update public.profiles set is_active=p_value where id=p_user_id;
    when 'perm_view_dashboard' then update public.profiles set perm_view_dashboard=p_value where id=p_user_id;
    when 'perm_billing' then update public.profiles set perm_billing=p_value where id=p_user_id;
    when 'perm_stock_in' then update public.profiles set perm_stock_in=p_value where id=p_user_id;
    when 'perm_view_landed_cost' then update public.profiles set perm_view_landed_cost=p_value where id=p_user_id;
    when 'perm_view_selling_price' then update public.profiles set perm_view_selling_price=p_value where id=p_user_id;
    when 'perm_hrms_rent' then update public.profiles set perm_hrms_rent=p_value where id=p_user_id;
    when 'perm_audit_logs' then update public.profiles set perm_audit_logs=p_value where id=p_user_id;
    when 'perm_manage_branches' then update public.profiles set perm_manage_branches=p_value where id=p_user_id;
    when 'perm_manage_users' then update public.profiles set perm_manage_users=p_value where id=p_user_id;
    else raise exception 'Field is not an assignable access flag.';
  end case;
  insert into public.admin_permission_audit(actor_id,target_user_id,action,permission_key,details)
  values(auth.uid(),p_user_id,'PROFILE_ACCESS_FLAG_UPDATED',p_field,jsonb_build_object('value',p_value));
end $$;

create or replace function public.owner_set_user_permission(p_user_id uuid,p_permission_key text,p_store_id uuid,p_granted boolean)
returns void language plpgsql security definer set search_path=pg_catalog,public as $func$
begin
 if not public.is_primary_owner() then raise exception 'Primary Owner authorization required.'; end if;
 if p_user_id=auth.uid() then raise exception 'Owner permissions cannot be modified here.'; end if;
 if p_permission_key !~ '^[a-z][a-z0-9_]{2,63}
returns void language plpgsql security definer set search_path=pg_catalog,public as $func$
begin
 if not public.is_primary_owner() then raise exception 'Primary Owner authorization required.'; end if;
 if p_user_id=auth.uid() then raise exception 'Owner branch assignment cannot be changed here.'; end if;
 if not exists(select 1 from public.profiles where id=p_user_id and is_active=true) then raise exception 'Target account not found or inactive.'; end if;
 if p_store_id is not null and not exists(select 1 from public.stores where id=p_store_id) then raise exception 'Branch not found.'; end if;
 update public.profiles set assigned_store_id=p_store_id where id=p_user_id;
 insert into public.admin_permission_audit(actor_id,target_user_id,action,store_id,details)
 values(auth.uid(),p_user_id,'ASSIGNED_BRANCH_UPDATED',p_store_id,jsonb_build_object('assigned_store_id',p_store_id));
end $func$;

create or replace function public.owner_set_user_role(p_user_id uuid,p_role text)
returns void language plpgsql security definer set search_path=pg_catalog,public as $$
begin
 if not public.is_primary_owner() then raise exception 'Primary Owner authorization required.'; end if;
 if p_user_id=auth.uid() then raise exception 'Owner role cannot be changed here.'; end if;
 if p_role not in ('MAIN_ADMIN','SUB_ADMIN','STORE_MANAGER','PERSONNEL_MANAGER','STORE_LEAD','SALES_MANAGER','SALES_LEAD','SALES_EXECUTIVE','BILLING_EXECUTIVE','PURCHASING_MANAGER','STOCK_CONTROLLER','ACCOUNTANT','STAFF') then raise exception 'Unsupported role.'; end if;
 update public.profiles set role=p_role where id=p_user_id and is_active=true;
 if not found then raise exception 'Target account not found or inactive.'; end if;
 insert into public.admin_permission_audit(actor_id,target_user_id,action,details)
 values(auth.uid(),p_user_id,'ROLE_UPDATED',jsonb_build_object('role',p_role));
end $$;

create or replace function public.jbm_can_access_store(p_store_id uuid)
returns boolean language sql stable security definer set search_path=pg_catalog,public as $$
 select auth.uid() is not null and p_store_id is not null and (
   public.is_primary_owner()
   or exists(select 1 from public.profiles p where p.id=auth.uid() and p.is_active and p.is_verified and (
      p.assigned_store_id=p_store_id
      or exists(select 1 from public.admin_store_access a where a.user_id=p.id and a.store_id=p_store_id)
      or exists(select 1 from public.admin_store_scope s where s.user_id=p.id and s.all_branches)
      or exists(select 1 from public.jbm_user_branch_scope s where s.user_id=p.id and s.scope_type='ALL_BRANCHES')
      or exists(select 1 from public.jbm_user_branch_scope s where s.user_id=p.id and s.scope_type='SELECTED_BRANCHES' and s.store_id=p_store_id)
   ))
 );
$$;

revoke all on function public.owner_grant_admin_permission(uuid,text) from public,anon;
revoke all on function public.owner_revoke_admin_permission(uuid,text) from public,anon;
revoke all on function public.owner_grant_admin_store(uuid,uuid) from public,anon;
revoke all on function public.owner_revoke_admin_store(uuid,uuid) from public,anon;
revoke all on function public.owner_set_profile_access_flag(uuid,text,boolean) from public,anon;
revoke all on function public.owner_set_user_role(uuid,text) from public,anon;
revoke all on function public.owner_set_assigned_store(uuid,uuid) from public,anon;
revoke all on function public.owner_set_user_permission(uuid,text,uuid,boolean) from public,anon;
grant execute on function public.owner_grant_admin_permission(uuid,text) to authenticated;
grant execute on function public.owner_revoke_admin_permission(uuid,text) to authenticated;
grant execute on function public.owner_grant_admin_store(uuid,uuid) to authenticated;
grant execute on function public.owner_revoke_admin_store(uuid,uuid) to authenticated;
grant execute on function public.owner_set_profile_access_flag(uuid,text,boolean) to authenticated;
grant execute on function public.owner_set_user_role(uuid,text) to authenticated;
grant execute on function public.owner_set_assigned_store(uuid,uuid) to authenticated;
grant execute on function public.owner_set_user_permission(uuid,text,uuid,boolean) to authenticated;
grant execute on function public.jbm_can_access_store(uuid) to authenticated;

create or replace function public.owner_set_admin_store_scope(p_user_id uuid,p_all_branches boolean)
returns void language plpgsql security definer set search_path=pg_catalog,public as $func$
begin
 if not public.is_primary_owner() then raise exception 'Primary Owner authorization required.'; end if;
 if p_user_id=auth.uid() then raise exception 'Owner branch scope cannot be modified here.'; end if;
 if not exists(select 1 from public.profiles where id=p_user_id and is_active=true and is_verified=true) then raise exception 'Target account must be active and verified.'; end if;
 insert into public.admin_store_scope(user_id,all_branches,granted_by,granted_at,updated_at)
 values(p_user_id,coalesce(p_all_branches,false),auth.uid(),now(),now())
 on conflict(user_id) do update set all_branches=excluded.all_branches,granted_by=excluded.granted_by,granted_at=now(),updated_at=now();
 insert into public.admin_permission_audit(actor_id,target_user_id,action,details)
 values(auth.uid(),p_user_id,case when p_all_branches then 'ALL_BRANCH_ACCESS_GRANTED' else 'ALL_BRANCH_ACCESS_REVOKED' end,jsonb_build_object('all_branches',p_all_branches));
end $func$;

create or replace function public.jbm_has_permission(p_store_id uuid,p_permission_key text)
returns boolean language plpgsql stable security definer set search_path=pg_catalog,public as $func$
declare v_profile public.profiles%rowtype;
begin
 if auth.uid() is null or p_permission_key is null or not public.jbm_can_access_store(p_store_id) then return false; end if;
 if public.is_primary_owner() then return true; end if;
 select * into v_profile from public.profiles where id=auth.uid() and is_active=true and is_verified=true;
 if not found then return false; end if;
 if exists(select 1 from public.jbm_user_permissions p where p.user_id=auth.uid() and p.permission_key=p_permission_key and p.granted=true and (p.store_id=p_store_id or p.store_id is null)) then return true; end if;
 if exists(select 1 from public.admin_permissions p where p.user_id=auth.uid() and p.permission_key=p_permission_key) then return true; end if;
 return case p_permission_key
  when 'dashboard_view' then coalesce(v_profile.perm_view_dashboard,false)
  when 'billing_view' then coalesce(v_profile.perm_billing,false)
  when 'billing_manage' then coalesce(v_profile.perm_billing,false)
  when 'stock_in' then coalesce(v_profile.perm_stock_in,false)
  when 'landed_cost_view' then coalesce(v_profile.perm_view_landed_cost,false)
  when 'selling_price_view' then coalesce(v_profile.perm_view_selling_price,false)
  when 'hrms_view' then coalesce(v_profile.perm_hrms_rent,false)
  when 'expenses_manage' then coalesce(v_profile.perm_hrms_rent,false)
  when 'branches_manage' then coalesce(v_profile.perm_manage_branches,false)
  when 'staff_manage' then coalesce(v_profile.perm_manage_users,false)
  when 'audit_logs_view' then coalesce(v_profile.perm_audit_logs,false)
  else false end;
end $func$;

revoke all on function public.owner_set_admin_store_scope(uuid,boolean) from public,anon;
revoke all on function public.jbm_has_permission(uuid,text) from public,anon;
grant execute on function public.owner_set_admin_store_scope(uuid,boolean) to authenticated;
grant execute on function public.jbm_has_permission(uuid,text) to authenticated;

commit; then raise exception 'Invalid permission key.'; end if;
 if not exists(select 1 from public.profiles where id=p_user_id and is_active=true and is_verified=true) then raise exception 'Target account must be active and verified.'; end if;
 if p_store_id is not null and not exists(select 1 from public.stores where id=p_store_id) then raise exception 'Branch not found.'; end if;
 insert into public.jbm_user_permissions(user_id,permission_key,store_id,granted,granted_by)
 values(p_user_id,p_permission_key,p_store_id,p_granted,auth.uid())
 on conflict(user_id,permission_key,store_id) do update set granted=excluded.granted,granted_by=excluded.granted_by,created_at=now();
 insert into public.admin_permission_audit(actor_id,target_user_id,action,permission_key,store_id,details)
 values(auth.uid(),p_user_id,case when p_granted then 'PERMISSION_GRANTED' else 'PERMISSION_REVOKED' end,p_permission_key,p_store_id,jsonb_build_object('scope','BRANCH_OR_GLOBAL'));
end $func$;

create or replace function public.owner_set_assigned_store(p_user_id uuid,p_store_id uuid)
returns void language plpgsql security definer set search_path=pg_catalog,public as $func$
begin
 if not public.is_primary_owner() then raise exception 'Primary Owner authorization required.'; end if;
 if p_user_id=auth.uid() then raise exception 'Owner branch assignment cannot be changed here.'; end if;
 if not exists(select 1 from public.profiles where id=p_user_id and is_active=true) then raise exception 'Target account not found or inactive.'; end if;
 if p_store_id is not null and not exists(select 1 from public.stores where id=p_store_id) then raise exception 'Branch not found.'; end if;
 update public.profiles set assigned_store_id=p_store_id where id=p_user_id;
 insert into public.admin_permission_audit(actor_id,target_user_id,action,store_id,details)
 values(auth.uid(),p_user_id,'ASSIGNED_BRANCH_UPDATED',p_store_id,jsonb_build_object('assigned_store_id',p_store_id));
end $func$;

create or replace function public.owner_set_user_role(p_user_id uuid,p_role text)
returns void language plpgsql security definer set search_path=pg_catalog,public as $$
begin
 if not public.is_primary_owner() then raise exception 'Primary Owner authorization required.'; end if;
 if p_user_id=auth.uid() then raise exception 'Owner role cannot be changed here.'; end if;
 if p_role not in ('MAIN_ADMIN','SUB_ADMIN','STORE_MANAGER','PERSONNEL_MANAGER','STORE_LEAD','SALES_MANAGER','SALES_LEAD','SALES_EXECUTIVE','BILLING_EXECUTIVE','PURCHASING_MANAGER','STOCK_CONTROLLER','ACCOUNTANT','STAFF') then raise exception 'Unsupported role.'; end if;
 update public.profiles set role=p_role where id=p_user_id and is_active=true;
 if not found then raise exception 'Target account not found or inactive.'; end if;
 insert into public.admin_permission_audit(actor_id,target_user_id,action,details)
 values(auth.uid(),p_user_id,'ROLE_UPDATED',jsonb_build_object('role',p_role));
end $$;

create or replace function public.jbm_can_access_store(p_store_id uuid)
returns boolean language sql stable security definer set search_path=pg_catalog,public as $$
 select auth.uid() is not null and p_store_id is not null and (
   public.is_primary_owner()
   or exists(select 1 from public.profiles p where p.id=auth.uid() and p.is_active and p.is_verified and (
      p.assigned_store_id=p_store_id
      or exists(select 1 from public.admin_store_access a where a.user_id=p.id and a.store_id=p_store_id)
      or exists(select 1 from public.admin_store_scope s where s.user_id=p.id and s.all_branches)
      or exists(select 1 from public.jbm_user_branch_scope s where s.user_id=p.id and s.scope_type='ALL_BRANCHES')
      or exists(select 1 from public.jbm_user_branch_scope s where s.user_id=p.id and s.scope_type='SELECTED_BRANCHES' and s.store_id=p_store_id)
   ))
 );
$$;

revoke all on function public.owner_grant_admin_permission(uuid,text) from public,anon;
revoke all on function public.owner_revoke_admin_permission(uuid,text) from public,anon;
revoke all on function public.owner_grant_admin_store(uuid,uuid) from public,anon;
revoke all on function public.owner_revoke_admin_store(uuid,uuid) from public,anon;
revoke all on function public.owner_set_profile_access_flag(uuid,text,boolean) from public,anon;
revoke all on function public.owner_set_user_role(uuid,text) from public,anon;
revoke all on function public.owner_set_assigned_store(uuid,uuid) from public,anon;
grant execute on function public.owner_grant_admin_permission(uuid,text) to authenticated;
grant execute on function public.owner_revoke_admin_permission(uuid,text) to authenticated;
grant execute on function public.owner_grant_admin_store(uuid,uuid) to authenticated;
grant execute on function public.owner_revoke_admin_store(uuid,uuid) to authenticated;
grant execute on function public.owner_set_profile_access_flag(uuid,text,boolean) to authenticated;
grant execute on function public.owner_set_user_role(uuid,text) to authenticated;
grant execute on function public.owner_set_assigned_store(uuid,uuid) to authenticated;
grant execute on function public.jbm_can_access_store(uuid) to authenticated;

create or replace function public.owner_set_admin_store_scope(p_user_id uuid,p_all_branches boolean)
returns void language plpgsql security definer set search_path=pg_catalog,public as $func$
begin
 if not public.is_primary_owner() then raise exception 'Primary Owner authorization required.'; end if;
 if p_user_id=auth.uid() then raise exception 'Owner branch scope cannot be modified here.'; end if;
 if not exists(select 1 from public.profiles where id=p_user_id and is_active=true and is_verified=true) then raise exception 'Target account must be active and verified.'; end if;
 insert into public.admin_store_scope(user_id,all_branches,granted_by,granted_at,updated_at)
 values(p_user_id,coalesce(p_all_branches,false),auth.uid(),now(),now())
 on conflict(user_id) do update set all_branches=excluded.all_branches,granted_by=excluded.granted_by,granted_at=now(),updated_at=now();
 insert into public.admin_permission_audit(actor_id,target_user_id,action,details)
 values(auth.uid(),p_user_id,case when p_all_branches then 'ALL_BRANCH_ACCESS_GRANTED' else 'ALL_BRANCH_ACCESS_REVOKED' end,jsonb_build_object('all_branches',p_all_branches));
end $func$;

create or replace function public.jbm_has_permission(p_store_id uuid,p_permission_key text)
returns boolean language plpgsql stable security definer set search_path=pg_catalog,public as $func$
declare v_profile public.profiles%rowtype;
begin
 if auth.uid() is null or p_permission_key is null or not public.jbm_can_access_store(p_store_id) then return false; end if;
 if public.is_primary_owner() then return true; end if;
 select * into v_profile from public.profiles where id=auth.uid() and is_active=true and is_verified=true;
 if not found then return false; end if;
 if exists(select 1 from public.jbm_user_permissions p where p.user_id=auth.uid() and p.permission_key=p_permission_key and p.granted=true and (p.store_id=p_store_id or p.store_id is null)) then return true; end if;
 if exists(select 1 from public.admin_permissions p where p.user_id=auth.uid() and p.permission_key=p_permission_key) then return true; end if;
 return case p_permission_key
  when 'dashboard_view' then coalesce(v_profile.perm_view_dashboard,false)
  when 'billing_view' then coalesce(v_profile.perm_billing,false)
  when 'billing_manage' then coalesce(v_profile.perm_billing,false)
  when 'stock_in' then coalesce(v_profile.perm_stock_in,false)
  when 'landed_cost_view' then coalesce(v_profile.perm_view_landed_cost,false)
  when 'selling_price_view' then coalesce(v_profile.perm_view_selling_price,false)
  when 'hrms_view' then coalesce(v_profile.perm_hrms_rent,false)
  when 'expenses_manage' then coalesce(v_profile.perm_hrms_rent,false)
  when 'branches_manage' then coalesce(v_profile.perm_manage_branches,false)
  when 'staff_manage' then coalesce(v_profile.perm_manage_users,false)
  when 'audit_logs_view' then coalesce(v_profile.perm_audit_logs,false)
  else false end;
end $func$;

revoke all on function public.owner_set_admin_store_scope(uuid,boolean) from public,anon;
revoke all on function public.jbm_has_permission(uuid,text) from public,anon;
grant execute on function public.owner_set_admin_store_scope(uuid,boolean) to authenticated;
grant execute on function public.jbm_has_permission(uuid,text) to authenticated;

commit;