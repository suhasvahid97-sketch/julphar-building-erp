-- Fix owner permission grants for all verified staff roles without promoting users.
begin;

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

create or replace function public.owner_set_assigned_store(p_user_id uuid,p_store_id uuid)
returns void language plpgsql security definer set search_path=pg_catalog,public as $
begin
 if not public.is_primary_owner() then raise exception 'Primary Owner authorization required.'; end if;
 if p_user_id=auth.uid() then raise exception 'Owner branch assignment cannot be changed here.'; end if;
 if not exists(select 1 from public.profiles where id=p_user_id and is_active=true) then raise exception 'Target account not found or inactive.'; end if;
 if p_store_id is not null and not exists(select 1 from public.stores where id=p_store_id) then raise exception 'Branch not found.'; end if;
 update public.profiles set assigned_store_id=p_store_id where id=p_user_id;
 insert into public.admin_permission_audit(actor_id,target_user_id,action,store_id,details)
 values(auth.uid(),p_user_id,'ASSIGNED_BRANCH_UPDATED',p_store_id,jsonb_build_object('assigned_store_id',p_store_id));
end $;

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
commit;