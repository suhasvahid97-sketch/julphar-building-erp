-- Add role-independent, branch-scoped permission grant RPC.
create or replace function public.owner_set_user_permission(p_user_id uuid,p_permission_key text,p_store_id uuid,p_granted boolean)
returns void language plpgsql security definer set search_path=pg_catalog,public as $func$
begin
 if not public.is_primary_owner() then raise exception 'Primary Owner authorization required.'; end if;
 if p_user_id=auth.uid() then raise exception 'Owner permissions cannot be modified here.'; end if;
 if p_permission_key !~ '^[a-z][a-z0-9_]{2,63}$' then raise exception 'Invalid permission key.'; end if;
 if not exists(select 1 from public.profiles where id=p_user_id and is_active=true and is_verified=true) then raise exception 'Target account must be active and verified.'; end if;
 if p_store_id is not null and not exists(select 1 from public.stores where id=p_store_id) then raise exception 'Branch not found.'; end if;
 insert into public.jbm_user_permissions(user_id,permission_key,store_id,granted,granted_by)
 values(p_user_id,p_permission_key,p_store_id,p_granted,auth.uid())
 on conflict(user_id,permission_key,store_id) do update set granted=excluded.granted,granted_by=excluded.granted_by,created_at=now();
 insert into public.admin_permission_audit(actor_id,target_user_id,action,permission_key,store_id,details)
 values(auth.uid(),p_user_id,case when p_granted then 'PERMISSION_GRANTED' else 'PERMISSION_REVOKED' end,p_permission_key,p_store_id,jsonb_build_object('scope','BRANCH_OR_GLOBAL'));
end $func$;
revoke all on function public.owner_set_user_permission(uuid,text,uuid,boolean) from public,anon;
grant execute on function public.owner_set_user_permission(uuid,text,uuid,boolean) to authenticated;