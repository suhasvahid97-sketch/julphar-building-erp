-- Scalable branch scope and permission-engine foundation.
-- Additive only: existing grants and profile assignments are preserved.
create table if not exists public.admin_store_scope (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  all_branches boolean not null default false,
  granted_by uuid not null references public.profiles(id),
  granted_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.admin_store_scope enable row level security;
revoke all on public.admin_store_scope from anon, authenticated;

create or replace function public.jbm_can_access_store(p_store_id uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public
as $$
  select case
    when auth.uid() is null or p_store_id is null then false
    when public.is_primary_owner() then true
    when not exists (
      select 1 from public.profiles p
      where p.id = auth.uid() and p.is_active = true and p.is_verified = true
    ) then false
    else exists (
      select 1 from public.admin_store_scope s
      where s.user_id = auth.uid() and s.all_branches = true
    ) or exists (
      select 1 from public.admin_store_access a
      where a.user_id = auth.uid() and a.store_id = p_store_id
    ) or exists (
      select 1 from public.profiles p
      where p.id = auth.uid() and p.assigned_store_id = p_store_id
    )
  end;
$$;

create or replace function public.jbm_has_permission(p_store_id uuid, p_permission_key text)
returns boolean
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare
  v_profile public.profiles%rowtype;
  v_allowed boolean := false;
begin
  if auth.uid() is null or p_permission_key is null or not public.jbm_can_access_store(p_store_id) then
    return false;
  end if;
  if public.is_primary_owner() then return true; end if;

  select * into v_profile
  from public.profiles
  where id = auth.uid() and is_active = true and is_verified = true;

  if not found then return false; end if;

  select exists (
    select 1 from public.admin_permissions ap
    where ap.user_id = auth.uid()
      and ap.permission_key = p_permission_key
  ) into v_allowed;

  if v_allowed then return true; end if;

  return case p_permission_key
    when 'dashboard_view' then coalesce(v_profile.perm_view_dashboard, false)
    when 'billing_view' then coalesce(v_profile.perm_billing, false)
    when 'billing_manage' then coalesce(v_profile.perm_billing, false)
    when 'stock_in' then coalesce(v_profile.perm_stock_in, false)
    when 'landed_cost_view' then coalesce(v_profile.perm_view_landed_cost, false)
    when 'selling_price_view' then coalesce(v_profile.perm_view_selling_price, false)
    when 'hrms_view' then coalesce(v_profile.perm_hrms_rent, false)
    when 'expenses_manage' then coalesce(v_profile.perm_hrms_rent, false)
    when 'branches_manage' then coalesce(v_profile.perm_manage_branches, false)
    when 'staff_manage' then coalesce(v_profile.perm_manage_users, false)
    when 'audit_logs_view' then coalesce(v_profile.perm_audit_logs, false)
    else false
  end;
end;
$$;

create or replace function public.owner_set_admin_store_scope(p_user_id uuid, p_all_branches boolean)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if not public.is_primary_owner() then
    raise exception 'Primary Owner authorization required.';
  end if;
  if p_user_id = auth.uid() then
    raise exception 'Owner scope cannot be modified here.';
  end if;
  if not exists (
    select 1 from public.profiles
    where id = p_user_id and role in ('MAIN_ADMIN','SUB_ADMIN','STAFF')
      and is_active = true and is_verified = true
  ) then
    raise exception 'Target must be an active, verified account.';
  end if;

  insert into public.admin_store_scope(user_id, all_branches, granted_by, granted_at, updated_at)
  values (p_user_id, coalesce(p_all_branches,false), auth.uid(), now(), now())
  on conflict (user_id) do update
    set all_branches = excluded.all_branches,
        granted_by = excluded.granted_by,
        granted_at = now(),
        updated_at = now();

  insert into public.admin_permission_audit(actor_id,target_user_id,action,details)
  values (auth.uid(),p_user_id,
    case when p_all_branches then 'ALL_BRANCH_ACCESS_GRANTED' else 'ALL_BRANCH_ACCESS_REVOKED' end,
    jsonb_build_object('all_branches',coalesce(p_all_branches,false)));
end;
$$;

create or replace function public.owner_get_admin_store_scope(p_user_id uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
begin
  if not public.is_primary_owner() then
    raise exception 'Primary Owner authorization required.';
  end if;
  return coalesce((select all_branches from public.admin_store_scope where user_id=p_user_id),false);
end;
$$;

revoke all on function public.jbm_can_access_store(uuid) from public, anon;
revoke all on function public.jbm_has_permission(uuid,text) from public, anon;
revoke all on function public.owner_set_admin_store_scope(uuid,boolean) from public, anon;
revoke all on function public.owner_get_admin_store_scope(uuid) from public, anon;
grant execute on function public.jbm_can_access_store(uuid) to authenticated;
grant execute on function public.jbm_has_permission(uuid,text) to authenticated;
grant execute on function public.owner_set_admin_store_scope(uuid,boolean) to authenticated;
grant execute on function public.owner_get_admin_store_scope(uuid) to authenticated;
