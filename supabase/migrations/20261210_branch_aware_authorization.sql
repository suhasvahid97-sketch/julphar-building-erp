-- Branch-aware authorization enforcement for operational data and RPCs.
begin;

-- Branch access is dynamic: ALL_BRANCHES automatically covers branches created later.
create or replace function public.can_access_store(p_store_id uuid)
returns boolean language sql stable security definer
set search_path=pg_catalog,public as $function$
  select public.jbm_can_access_store(p_store_id);
$function$;

-- Permission grants are checked against the branch that owns the row.
drop policy if exists inventory_branch_read on public.inventory;
drop policy if exists inventory_branch_insert on public.inventory;
drop policy if exists inventory_branch_update on public.inventory;
create policy inventory_branch_read on public.inventory for select to authenticated
using (public.is_verified_user() and public.jbm_can_access_store(store_id) and public.jbm_has_permission(store_id,'inventory_view'));
create policy inventory_branch_insert on public.inventory for insert to authenticated
with check (public.is_verified_user() and public.jbm_can_access_store(store_id) and public.jbm_has_permission(store_id,'inventory_manage'));
create policy inventory_branch_update on public.inventory for update to authenticated
using (public.is_verified_user() and public.jbm_can_access_store(store_id) and public.jbm_has_permission(store_id,'inventory_manage'))
with check (public.is_verified_user() and public.jbm_can_access_store(store_id) and public.jbm_has_permission(store_id,'inventory_manage'));

drop policy if exists stock_transactions_branch_read on public.stock_transactions;
drop policy if exists stock_transactions_record on public.stock_transactions;
create policy stock_transactions_branch_read on public.stock_transactions for select to authenticated
using (public.is_verified_user() and public.jbm_can_access_store(store_id)
 and (public.jbm_has_permission(store_id,'inventory_view') or public.jbm_has_permission(store_id,'billing_view')));
create policy stock_transactions_record on public.stock_transactions for insert to authenticated
with check (public.is_verified_user() and public.jbm_can_access_store(store_id)
 and ((txn_type='IN' and public.jbm_has_permission(store_id,'stock_in'))
   or (txn_type='OUT' and public.jbm_has_permission(store_id,'stock_out')))
 and created_by=auth.uid());

drop policy if exists expenses_branch_read on public.expenses_hrms;
drop policy if exists expenses_branch_insert on public.expenses_hrms;
drop policy if exists expenses_branch_update on public.expenses_hrms;
create policy expenses_branch_read on public.expenses_hrms for select to authenticated
using (public.is_verified_user() and public.jbm_can_access_store(store_id) and public.jbm_has_permission(store_id,'hrms_view'));
create policy expenses_branch_insert on public.expenses_hrms for insert to authenticated
with check (public.is_verified_user() and public.jbm_can_access_store(store_id) and public.jbm_has_permission(store_id,'expenses_manage') and recorded_by=auth.uid());
create policy expenses_branch_update on public.expenses_hrms for update to authenticated
using (public.is_verified_user() and public.jbm_can_access_store(store_id) and public.jbm_has_permission(store_id,'expenses_manage'))
with check (public.is_verified_user() and public.jbm_can_access_store(store_id) and public.jbm_has_permission(store_id,'expenses_manage'));

drop policy if exists sales_invoice_read on public.sales_invoices;
create policy sales_invoice_read on public.sales_invoices for select to authenticated
using (public.is_verified_user() and public.jbm_can_access_store(store_id)
 and (public.jbm_has_permission(store_id,'billing_view') or public.jbm_has_permission(store_id,'billing_manage')));

drop policy if exists sales_invoice_items_read on public.sales_invoice_items;
create policy sales_invoice_items_read on public.sales_invoice_items for select to authenticated
using (exists(select 1 from public.sales_invoices si where si.id=sales_invoice_items.invoice_id
 and public.is_verified_user() and public.jbm_can_access_store(si.store_id)
 and (public.jbm_has_permission(si.store_id,'billing_view') or public.jbm_has_permission(si.store_id,'billing_manage'))));

drop policy if exists sales_invoice_payments_read on public.sales_invoice_payments;
create policy sales_invoice_payments_read on public.sales_invoice_payments for select to authenticated
using (exists(select 1 from public.sales_invoices si where si.id=sales_invoice_payments.invoice_id
 and public.is_verified_user() and public.jbm_can_access_store(si.store_id)
 and (public.jbm_has_permission(si.store_id,'billing_view') or public.jbm_has_permission(si.store_id,'billing_manage'))));

drop policy if exists stores_branch_read on public.stores;
create policy stores_branch_read on public.stores for select to authenticated
using (public.is_verified_user() and public.jbm_can_access_store(id)
 and (public.is_primary_owner() or public.jbm_has_permission(id,'branches_view') or public.jbm_has_permission(id,'dashboard_view')));

-- Replace the old global permission checks inside privileged operational RPCs.
do $block$
declare v_def text;
begin
  v_def := pg_get_functiondef('public.create_sales_invoice(uuid,text,text,text,text,jsonb,text)'::regprocedure);
  v_def := replace(v_def,
    'NOT public.can_access_store(p_store_id) OR NOT public.has_module_access(''billing_manage'')',
    'NOT public.jbm_can_access_store(p_store_id) OR NOT public.jbm_has_permission(p_store_id,''billing_manage'')');
  execute v_def;

  v_def := pg_get_functiondef('public.record_sales_invoice_payment(uuid,numeric,text,text,text)'::regprocedure);
  v_def := replace(v_def,
    'NOT public.can_access_store(v_invoice.store_id) OR NOT public.has_module_access(''billing_manage'')',
    'NOT public.jbm_can_access_store(v_invoice.store_id) OR NOT public.jbm_has_permission(v_invoice.store_id,''billing_manage'')');
  execute v_def;

  v_def := pg_get_functiondef('public.record_stock_in(uuid,uuid,jsonb,numeric,numeric,numeric,numeric,numeric,text)'::regprocedure);
  v_def := replace(v_def,
    'p_store_id IS NULL OR NOT public.can_access_store(p_store_id)',
    'p_store_id IS NULL OR NOT public.jbm_can_access_store(p_store_id)');
  v_def := replace(v_def,
    'IF NOT public.is_primary_owner() THEN
    IF v_profile.role = ''MAIN_ADMIN'' THEN
      IF NOT public.has_admin_permission(''stock_in'') THEN
        RAISE EXCEPTION ''Stock-in permission required'';
      END IF;
    ELSIF NOT COALESCE(v_profile.perm_stock_in, false) THEN
      RAISE EXCEPTION ''Stock-in permission required'';
    END IF;
  END IF;',
    'IF NOT public.jbm_has_permission(p_store_id,''stock_in'') THEN
      RAISE EXCEPTION ''Stock-in permission required'';
  END IF;');
  execute v_def;
end
$block$;

-- Prevent duplicate global grants (NULL branch) while allowing branch-specific grants.
create unique index if not exists jbm_user_permissions_global_unique
on public.jbm_user_permissions(user_id,permission_key) where store_id is null;
create unique index if not exists jbm_user_permissions_branch_unique
on public.jbm_user_permissions(user_id,permission_key,store_id) where store_id is not null;

-- Keep authorization tables inaccessible through direct client table writes.
alter table public.jbm_user_permissions enable row level security;
alter table public.admin_store_scope enable row level security;
alter table public.jbm_user_branch_scope enable row level security;
revoke all on public.jbm_user_permissions,public.admin_store_scope,public.jbm_user_branch_scope from anon,authenticated;

commit;