-- Fix owner-managed permissions for every verified account, not only MAIN_ADMIN.
-- Keeps the existing role model; permission grants do not promote users.
begin;

create or replace function public.owner_grant_admin_permission(p_user_id uuid, p_permission_key text)
returns void language plpgsql security definer
set search_path = pg_catalog, public
as $$
declare v_role text;
begin
  if not public.is_primary_owner() then raise exception 'Primary Owner authorization required.'; end if;
  if p_user_id = auth.uid() then raise exception 'Your own permissions cannot be changed here.'; end if;
  if p_permission_key is null or p_permission_key !~ '^[a-z][a-z0-9_]{2,63}$' then
    raise exception 'Invalid permission key.';
  end if;
  select role into v_role from public.profiles
   where id=p_user_id and is_active=true and is_verified=true;
  if not found then raise exception 'Target account must be active and verified before permissions can be granted.'; end if;

  insert into public.admin_permissions(user_id,permission_key,granted_by)
  values(p_user_id,p_permission_key,auth.uid())
  on conflict(user_id,permission_key) do update
    set granted_by=excluded.granted_by, granted_at=now();

  insert into public.admin_permission_audit(actor_id,target_user_id,action,permission_key,details)
  values(auth.uid(),p_user_id,'PERMISSION_GRANTED',p_permission_key,
    jsonb_build_object('target_role',v_role,'source','owner_permission_console'));
end;
$$;

create or replace function public.owner_revoke_admin_permission(p_user_id uuid, p_permission_key text)
returns void language plpgsql security definer
set search_path = pg_catalog, public
as $$
begin
  if not public.is_primary_owner() then raise exception 'Primary Owner authorization required.'; end if;
  if p_user_id = auth.uid() then raise exception 'Your own permissions cannot be changed here.'; end if;
  delete from public.admin_permissions where user_id=p_user_id and permission_key=p_permission_key;
  insert into public.admin_permission_audit(actor_id,target_user_id,action,permission_key,details)
  values(auth.uid(),p_user_id,'PERMISSION_REVOKED',p_permission_key,jsonb_build_object('source','owner_permission_console'));
end;
$$;

create or replace function public.owner_grant_admin_store(p_user_id uuid, p_store_id uuid)
returns void language plpgsql security definer
set search_path = pg_catalog, public
as $$
declare v_role text;
begin
  if not public.is_primary_owner() then raise exception 'Primary Owner authorization required.'; end if;
  if p_user_id=auth.uid() then raise exception 'Owner already has global branch access.'; end if;
  if not exists(select 1 from public.stores where id=p_store_id) then raise exception 'Branch does not exist.'; end if;
  select role into v_role from public.profiles
   where id=p_user_id and is_active=true and is_verified=true;
  if not found then raise exception 'Target account must be active and verified before branch access can be granted.'; end if;

  insert into public.admin_store_access(user_id,store_id,granted_by)
  values(p_user_id,p_store_id,auth.uid())
  on conflict(user_id,store_id) do update set granted_by=excluded.granted_by,granted_at=now();

  insert into public.admin_permission_audit(actor_id,target_user_id,action,store_id,details)
  values(auth.uid(),p_user_id,'BRANCH_ACCESS_GRANTED',p_store_id,jsonb_build_object('target_role',v_role));
end;
$$;

create or replace function public.owner_revoke_admin_store(p_user_id uuid, p_store_id uuid)
returns void language plpgsql security definer
set search_path = pg_catalog, public
as $$
begin
  if not public.is_primary_owner() then raise exception 'Primary Owner authorization required.'; end if;
  if p_user_id=auth.uid() then raise exception 'Owner global branch access cannot be revoked here.'; end if;
  delete from public.admin_store_access where user_id=p_user_id and store_id=p_store_id;
  insert into public.admin_permission_audit(actor_id,target_user_id,action,store_id,details)
  values(auth.uid(),p_user_id,'BRANCH_ACCESS_REVOKED',p_store_id,jsonb_build_object('source','owner_permission_console'));
end;
$$;

create or replace function public.owner_set_profile_permission(p_user_id uuid,p_permission_key text,p_enabled boolean)
returns void language plpgsql security definer
set search_path = pg_catalog, public
as $$
declare v_column text;
begin
  if not public.is_primary_owner() then raise exception 'Primary Owner authorization required.'; end if;
  if p_user_id=auth.uid() then raise exception 'Owner permissions cannot be changed here.'; end if;
  if not exists(select 1 from public.profiles where id=p_user_id and is_active=true and is_verified=true) then
    raise exception 'Target account must be active and verified before permissions can be changed.';
  end if;
  v_column := case p_permission_key
    when 'perm_view_dashboard' then 'perm_view_dashboard'
    when 'perm_billing' then 'perm_billing'
    when 'perm_stock_in' then 'perm_stock_in'
    when 'perm_view_landed_cost' then 'perm_view_landed_cost'
    when 'perm_view_selling_price' then 'perm_view_selling_price'
    when 'perm_hrms_rent' then 'perm_hrms_rent'
    when 'perm_audit_logs' then 'perm_audit_logs'
    when 'perm_manage_branches' then 'perm_manage_branches'
    when 'perm_manage_users' then 'perm_manage_users'
    else null end;
  if v_column is null then raise exception 'Unsupported profile permission key.'; end if;
  execute format('update public.profiles set %I=$1 where id=$2',v_column) using coalesce(p_enabled,false),p_user_id;
  insert into public.admin_permission_audit(actor_id,target_user_id,action,permission_key,details)
  values(auth.uid(),p_user_id,case when p_enabled then 'PROFILE_PERMISSION_GRANTED' else 'PROFILE_PERMISSION_REVOKED' end,
    p_permission_key,jsonb_build_object('enabled',p_enabled));
end;
$$;

revoke all on function public.owner_grant_admin_permission(uuid,text) from public,anon;
revoke all on function public.owner_revoke_admin_permission(uuid,text) from public,anon;
revoke all on function public.owner_grant_admin_store(uuid,uuid) from public,anon;
revoke all on function public.owner_revoke_admin_store(uuid,uuid) from public,anon;
revoke all on function public.owner_set_profile_permission(uuid,text,boolean) from public,anon;
grant execute on function public.owner_grant_admin_permission(uuid,text) to authenticated;
grant execute on function public.owner_revoke_admin_permission(uuid,text) to authenticated;
grant execute on function public.owner_grant_admin_store(uuid,uuid) to authenticated;
grant execute on function public.owner_revoke_admin_store(uuid,uuid) to authenticated;
grant execute on function public.owner_set_profile_permission(uuid,text,boolean) to authenticated;

commit;