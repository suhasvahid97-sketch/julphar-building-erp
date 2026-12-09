-- Owner-only read APIs for the access management UI.
create or replace function public.owner_get_access_matrix()
returns jsonb language plpgsql security definer set search_path=pg_catalog,public as $function$
begin
 if not public.is_primary_owner() then raise exception 'Primary Owner authorization required.'; end if;
 return jsonb_build_object(
  'branch_scopes',(select coalesce(jsonb_agg(jsonb_build_object('user_id',user_id,'all_branches',all_branches)),'[]'::jsonb) from public.admin_store_scope),
  'branch_grants',(select coalesce(jsonb_agg(jsonb_build_object('user_id',user_id,'store_id',store_id)),'[]'::jsonb) from public.admin_store_access),
  'permissions',(select coalesce(jsonb_agg(jsonb_build_object('user_id',user_id,'permission_key',permission_key,'store_id',store_id,'granted',granted)),'[]'::jsonb) from public.jbm_user_permissions),
  'managers',(select coalesce(jsonb_agg(jsonb_build_object('manager_user_id',manager_user_id,'subordinate_user_id',subordinate_user_id)),'[]'::jsonb) from public.jbm_manager_assignments),
  'discount_threshold',(select approval_threshold_percent from public.jbm_discount_policy where singleton=true),
  'coupons',(select coalesce(jsonb_agg(to_jsonb(c)||jsonb_build_object('store_ids',(select coalesce(jsonb_agg(cb.store_id),'[]'::jsonb) from public.jbm_coupon_branches cb where cb.coupon_id=c.id))),'[]'::jsonb) from public.jbm_coupons c)
 );
end $function$;
revoke all on function public.owner_get_access_matrix() from public,anon;
grant execute on function public.owner_get_access_matrix() to authenticated;
