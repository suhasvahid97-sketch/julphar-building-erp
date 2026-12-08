-- Fix permission grants for verified non-MAIN_ADMIN roles.
-- Preserve legacy tables and audit history; all writes remain Primary Owner-only.
begin;

create or replace function public.owner_grant_admin_permission(p_user_id uuid, p_permission_key text)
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
    raise exception 'Primary Owner permissions cannot be modified here.';
  end if;
  if p_permission_key is null or p_permission_key !~ '^[a-z][a-z0-9_]{2,63}$' then
    raise exception 'Invalid permission key.';
  end if;
  if not exists (
    select 1 from public.profiles
    where id = p_user_id
      and role in ('MAIN_ADMIN','SUB_ADMIN','STAFF','STORE_MANAGER','PERSONNEL_MANAGER',
        'STORE_LEAD','SALES_MANAGER','SALES_LEAD','SALES_EXECUTIVE','BILLING_EXECUTIVE',
        'PURCHASING_MANAGER','STOCK_CONTROLLER','ACCOUNTANT')
      and is_active = true and is_verified = true
  ) then
    raise exception 'Target account must be active, verified and have an assignable role.';
  end if;

  insert into public.admin_permissions(user_id,permission_key,granted_by)
  values(p_user_id,p_permission_key,auth.uid())
  on conflict(user_id,permission_key)
  do update set granted_by=excluded.granted_by, granted_at=now();

  insert into public.admin_permission_audit(actor_id,target_user_id,action,permission_key,details)
  values(auth.uid(),p_user_id,'PERMISSION_GRANTED',p_permission_key,
    jsonb_build_object('permission_key',p_permission_key,'scope','GLOBAL','target_role',
      (select role from public.profiles where id=p_user_id)));
end;
$$;

create or replace function public.owner_revoke_admin_permission(p_user_id uuid, p_permission_key text)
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
    raise exception 'Primary Owner permissions cannot be modified here.';
  end if;
  delete from public.admin_permissions
    where user_id=p_user_id and permission_key=p_permission_key;

  insert into public.admin_permission_audit(actor_id,target_user_id,action,permission_key,details)
  values(auth.uid(),p_user_id,'PERMISSION_REVOKED',p_permission_key,
    jsonb_build_object('permission_key',p_permission_key,'scope','GLOBAL'));
end;
$$;

create or replace function public.owner_grant_admin_store(p_user_id uuid, p_store_id uuid)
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
    raise exception 'Primary Owner already has global branch access.';
  end if;
  if not exists (
    select 1 from public.profiles
    where id=p_user_id and is_active=true and is_verified=true
      and role in ('MAIN_ADMIN','SUB_ADMIN','STAFF','STORE_MANAGER','PERSONNEL_MANAGER',
        'STORE_LEAD','SALES_MANAGER','SALES_LEAD','SALES_EXECUTIVE','BILLING_EXECUTIVE',
        'PURCHASING_MANAGER','STOCK_CONTROLLER','ACCOUNTANT')
  ) then
    raise exception 'Target account must be active, verified and have an assignable role.';
  end if;
  if not exists(select 1 from public.stores where id=p_store_id) then
    raise exception 'Branch does not exist.';
  end if;

  insert into public.admin_store_access(user_id,store_id,granted_by)
  values(p_user_id,p_store_id,auth.uid())
  on conflict(user_id,store_id)
  do update set granted_by=excluded.granted_by, granted_at=now();

  insert into public.admin_permission_audit(actor_id,target_user_id,action,store_id,details)
  values(auth.uid(),p_user_id,'BRANCH_ACCESS_GRANTED',p_store_id,
    jsonb_build_object('target_role',(select role from public.profiles where id=p_user_id)));
end;
$$;

create or replace function public.owner_revoke_admin_store(p_user_id uuid, p_store_id uuid)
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
    raise exception 'Primary Owner branch access cannot be revoked here.';
  end if;
  delete from public.admin_store_access where user_id=p_user_id and store_id=p_store_id;
  insert into public.admin_permission_audit(actor_id,target_user_id,action,store_id,details)
  values(auth.uid(),p_user_id,'BRANCH_ACCESS_REVOKED',p_store_id,
    jsonb_build_object('target_role',(select role from public.profiles where id=p_user_id)));
end;
$$;

revoke all on function public.owner_grant_admin_permission(uuid,text) from public,anon;
revoke all on function public.owner_revoke_admin_permission(uuid,text) from public,anon;
revoke all on function public.owner_grant_admin_store(uuid,uuid) from public,anon;
revoke all on function public.owner_revoke_admin_store(uuid,uuid) from public,anon;
grant execute on function public.owner_grant_admin_permission(uuid,text) to authenticated;
grant execute on function public.owner_revoke_admin_permission(uuid,text) to authenticated;
grant execute on function public.owner_grant_admin_store(uuid,uuid) to authenticated;
grant execute on function public.owner_revoke_admin_store(uuid,uuid) to authenticated;

commit;