-- Close function grants and bind billing RPC authorization to the selected branch.
begin;
create or replace function public.jbm_user_has_permission(p_user_id uuid,p_store_id uuid,p_permission_key text)
returns boolean language sql stable security definer set search_path=pg_catalog,public as $function$
 select p_user_id is not null and p_store_id is not null and p_permission_key is not null
 and exists(select 1 from public.profiles p where p.id=p_user_id and p.is_active and p.is_verified)
 and (
   public.is_primary_owner() and p_user_id=auth.uid()
   or exists(select 1 from public.jbm_user_permissions p where p.user_id=p_user_id and p.permission_key=p_permission_key and p.granted and (p.store_id=p_store_id or p.store_id is null))
   or exists(select 1 from public.admin_permissions p where p.user_id=p_user_id and p.permission_key=p_permission_key)
   or exists(select 1 from public.profiles p where p.id=p_user_id and case p_permission_key
     when 'dashboard_view' then coalesce(p.perm_view_dashboard,false)
     when 'billing_view' then coalesce(p.perm_billing,false)
     when 'billing_manage' then coalesce(p.perm_billing,false)
     when 'stock_in' then coalesce(p.perm_stock_in,false)
     when 'landed_cost_view' then coalesce(p.perm_view_landed_cost,false)
     when 'selling_price_view' then coalesce(p.perm_view_selling_price,false)
     when 'hrms_view' then coalesce(p.perm_hrms_rent,false)
     when 'expenses_manage' then coalesce(p.perm_hrms_rent,false)
     when 'branches_manage' then coalesce(p.perm_manage_branches,false)
     when 'staff_manage' then coalesce(p.perm_manage_users,false)
     when 'audit_logs_view' then coalesce(p.perm_audit_logs,false)
     else false end)
 );
$function$;

do $block$
declare v_def text;
begin
 v_def:=pg_get_functiondef('public.create_sales_invoice(uuid,text,text,text,text,jsonb,text)'::regprocedure);
 v_def:=regexp_replace(v_def,
   'NOT public\.can_access_store\(p_store_id\)\s+OR NOT public\.has_module_access\(''billing_manage''\)',
   'NOT public.jbm_can_access_store(p_store_id) OR NOT public.jbm_has_permission(p_store_id,''billing_manage'')');
 execute v_def;

 v_def:=pg_get_functiondef('public.record_sales_invoice_payment(uuid,numeric,text,text,text)'::regprocedure);
 v_def:=regexp_replace(v_def,
   'NOT public\.can_access_store\(v_invoice\.store_id\)\s+OR NOT public\.has_module_access\(''billing_manage''\)',
   'NOT public.jbm_can_access_store(v_invoice.store_id) OR NOT public.jbm_has_permission(v_invoice.store_id,''billing_manage'')');
 execute v_def;
end
$block$;

-- SECURITY DEFINER helpers are not anonymous endpoints. The functions below remain executable by signed-in users because RLS and RPCs rely on them.
revoke all on function public.can_access_store(uuid) from public,anon;
revoke all on function public.jbm_can_access_store(uuid) from public,anon;
revoke all on function public.jbm_has_permission(uuid,text) from public,anon;
revoke all on function public.jbm_user_has_permission(uuid,uuid,text) from public,anon;
revoke all on function public.has_module_access(text) from public,anon;
revoke all on function public.is_primary_owner() from public,anon;
revoke all on function public.is_main_admin() from public,anon;
revoke all on function public.is_verified_user() from public,anon;
grant execute on function public.can_access_store(uuid) to authenticated;
grant execute on function public.jbm_can_access_store(uuid) to authenticated;
grant execute on function public.jbm_has_permission(uuid,text) to authenticated;
grant execute on function public.jbm_user_has_permission(uuid,uuid,text) to authenticated;
grant execute on function public.has_module_access(text) to authenticated;
grant execute on function public.is_primary_owner() to authenticated;
grant execute on function public.is_main_admin() to authenticated;
grant execute on function public.is_verified_user() to authenticated;
commit;