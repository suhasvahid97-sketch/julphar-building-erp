-- Complete delegated access foundations: safe global grants, hierarchy, discount policy and coupons.
begin;

create table if not exists public.jbm_manager_assignments (
 manager_user_id uuid not null references public.profiles(id) on delete cascade,
 subordinate_user_id uuid primary key references public.profiles(id) on delete cascade,
 assigned_by uuid not null references public.profiles(id),
 created_at timestamptz not null default now(),
 check(manager_user_id <> subordinate_user_id)
);
alter table public.jbm_manager_assignments enable row level security;
revoke all on public.jbm_manager_assignments from anon,authenticated;

create table if not exists public.jbm_discount_policy (
 singleton boolean primary key default true check(singleton),
 approval_threshold_percent numeric(5,2) not null default 10 check(approval_threshold_percent between 0 and 100),
 updated_by uuid references public.profiles(id),
 updated_at timestamptz not null default now()
);
insert into public.jbm_discount_policy(singleton,approval_threshold_percent)
values(true,10) on conflict(singleton) do nothing;
alter table public.jbm_discount_policy enable row level security;
revoke all on public.jbm_discount_policy from anon,authenticated;

create table if not exists public.jbm_discount_approval_requests (
 id uuid primary key default gen_random_uuid(),
 store_id uuid not null references public.stores(id),
 invoice_id uuid references public.sales_invoices(id),
 requested_by uuid not null references public.profiles(id),
 approved_by uuid references public.profiles(id),
 discount_amount_aed numeric(14,2) not null check(discount_amount_aed > 0),
 discount_percent numeric(7,4) not null check(discount_percent > 0 and discount_percent <= 100),
 reason text not null,
 status text not null default 'PENDING' check(status in ('PENDING','APPROVED','REJECTED','CANCELLED')),
 created_at timestamptz not null default now(),
 decided_at timestamptz
);
alter table public.jbm_discount_approval_requests enable row level security;
revoke all on public.jbm_discount_approval_requests from anon,authenticated;

create table if not exists public.jbm_coupons (
 id uuid primary key default gen_random_uuid(),
 code text not null unique,
 description text,
 discount_type text not null check(discount_type in ('PERCENT','FIXED')),
 discount_value numeric(14,2) not null check(discount_value > 0),
 starts_at timestamptz not null default now(),
 expires_at timestamptz,
 usage_limit integer check(usage_limit is null or usage_limit > 0),
 per_customer_limit integer check(per_customer_limit is null or per_customer_limit > 0),
 active boolean not null default true,
 created_by uuid not null references public.profiles(id),
 created_at timestamptz not null default now(),
 check(expires_at is null or expires_at > starts_at),
 check(discount_type <> 'PERCENT' or discount_value <= 100)
);
create table if not exists public.jbm_coupon_branches (
 coupon_id uuid not null references public.jbm_coupons(id) on delete cascade,
 store_id uuid not null references public.stores(id) on delete cascade,
 primary key(coupon_id,store_id)
);
create table if not exists public.jbm_coupon_redemptions (
 id uuid primary key default gen_random_uuid(),
 coupon_id uuid not null references public.jbm_coupons(id),
 store_id uuid not null references public.stores(id),
 invoice_id uuid references public.sales_invoices(id),
 customer_phone text,
 discount_amount_aed numeric(14,2) not null check(discount_amount_aed >= 0),
 redeemed_by uuid not null references public.profiles(id),
 redeemed_at timestamptz not null default now()
);
alter table public.jbm_coupons enable row level security;
alter table public.jbm_coupon_branches enable row level security;
alter table public.jbm_coupon_redemptions enable row level security;
revoke all on public.jbm_coupons,public.jbm_coupon_branches,public.jbm_coupon_redemptions from anon,authenticated;

-- Null branch scope is unique under a partial index, not the nullable table-level unique constraint.
create unique index if not exists jbm_user_permissions_global_unique
on public.jbm_user_permissions(user_id,permission_key) where store_id is null;
create unique index if not exists jbm_user_permissions_branch_unique
on public.jbm_user_permissions(user_id,permission_key,store_id) where store_id is not null;

create or replace function public.owner_set_user_permission(p_user_id uuid,p_permission_key text,p_store_id uuid,p_granted boolean)
returns void language plpgsql security definer set search_path=pg_catalog,public as $function$
begin
 if not public.is_primary_owner() then raise exception 'Primary Owner authorization required.'; end if;
 if p_user_id=auth.uid() then raise exception 'Owner permissions cannot be modified here.'; end if;
 if p_permission_key !~ '^[a-z][a-z0-9_]{2,63}$' then raise exception 'Invalid permission key.'; end if;
 if not exists(select 1 from public.profiles where id=p_user_id and is_active and is_verified) then raise exception 'Target account must be active and verified.'; end if;
 if p_store_id is not null and not exists(select 1 from public.stores where id=p_store_id) then raise exception 'Branch not found.'; end if;
 if p_store_id is null then
  insert into public.jbm_user_permissions(user_id,permission_key,store_id,granted,granted_by)
  values(p_user_id,p_permission_key,null,p_granted,auth.uid())
  on conflict(user_id,permission_key) where store_id is null
  do update set granted=excluded.granted,granted_by=excluded.granted_by,created_at=now();
 else
  insert into public.jbm_user_permissions(user_id,permission_key,store_id,granted,granted_by)
  values(p_user_id,p_permission_key,p_store_id,p_granted,auth.uid())
  on conflict(user_id,permission_key,store_id) where store_id is not null
  do update set granted=excluded.granted,granted_by=excluded.granted_by,created_at=now();
 end if;
 insert into public.admin_permission_audit(actor_id,target_user_id,action,permission_key,store_id,details)
 values(auth.uid(),p_user_id,case when p_granted then 'PERMISSION_GRANTED' else 'PERMISSION_REVOKED' end,p_permission_key,p_store_id,jsonb_build_object('scope',case when p_store_id is null then 'ALL_ASSIGNED_BRANCHES' else 'ONE_BRANCH' end));
end $function$;

create or replace function public.owner_set_user_branch_scope(p_user_id uuid,p_scope_type text,p_store_ids uuid[] default '{}')
returns void language plpgsql security definer set search_path=pg_catalog,public as $function$
declare v_store_id uuid;
begin
 if not public.is_primary_owner() then raise exception 'Primary Owner authorization required.'; end if;
 if p_user_id=auth.uid() then raise exception 'Owner branch scope cannot be modified here.'; end if;
 if not exists(select 1 from public.profiles where id=p_user_id and is_active and is_verified) then raise exception 'Target account must be active and verified.'; end if;
 if p_scope_type not in ('ALL_BRANCHES','SELECTED_BRANCHES','NONE') then raise exception 'Invalid branch scope.'; end if;
 if p_scope_type='ALL_BRANCHES' and cardinality(coalesce(p_store_ids,'{}'))>0 then raise exception 'All-branches scope cannot include explicit branch IDs.'; end if;
 if exists(select 1 from unnest(coalesce(p_store_ids,'{}')) x where not exists(select 1 from public.stores s where s.id=x)) then raise exception 'One or more selected branches do not exist.'; end if;
 delete from public.jbm_user_branch_scope where user_id=p_user_id;
 delete from public.admin_store_access where user_id=p_user_id;
 delete from public.admin_store_scope where user_id=p_user_id;
 if p_scope_type='ALL_BRANCHES' then
  insert into public.admin_store_scope(user_id,all_branches,granted_by) values(p_user_id,true,auth.uid())
  on conflict(user_id) do update set all_branches=true,granted_by=auth.uid(),updated_at=now();
 elsif p_scope_type='SELECTED_BRANCHES' then
  foreach v_store_id in array coalesce(p_store_ids,'{}') loop
   insert into public.admin_store_access(user_id,store_id,granted_by) values(p_user_id,v_store_id,auth.uid());
  end loop;
 end if;
 insert into public.admin_permission_audit(actor_id,target_user_id,action,details)
 values(auth.uid(),p_user_id,'BRANCH_SCOPE_REPLACED',jsonb_build_object('scope_type',p_scope_type,'store_ids',coalesce(p_store_ids,'{}')));
end $function$;

create or replace function public.owner_set_manager(p_manager_user_id uuid,p_subordinate_user_id uuid,p_assign boolean)
returns void language plpgsql security definer set search_path=pg_catalog,public as $function$
declare v_cycle boolean;
begin
 if not public.is_primary_owner() then raise exception 'Primary Owner authorization required.'; end if;
 if p_manager_user_id=p_subordinate_user_id then raise exception 'A user cannot manage themselves.'; end if;
 if not exists(select 1 from public.profiles where id=p_manager_user_id and is_active and is_verified) then raise exception 'Manager must be active and verified.'; end if;
 if not exists(select 1 from public.profiles where id=p_subordinate_user_id and is_active and is_verified) then raise exception 'Team member must be active and verified.'; end if;
 if p_assign then
  with recursive descendants(id) as (
   select subordinate_user_id from public.jbm_manager_assignments where manager_user_id=p_subordinate_user_id
   union all
   select a.subordinate_user_id from public.jbm_manager_assignments a join descendants d on a.manager_user_id=d.id
  ) select exists(select 1 from descendants where id=p_manager_user_id) into v_cycle;
  if v_cycle then raise exception 'This assignment would create a reporting cycle.'; end if;
  insert into public.jbm_manager_assignments(manager_user_id,subordinate_user_id,assigned_by)
  values(p_manager_user_id,p_subordinate_user_id,auth.uid())
  on conflict(subordinate_user_id) do update set manager_user_id=excluded.manager_user_id,assigned_by=excluded.assigned_by,created_at=now();
 else
  delete from public.jbm_manager_assignments where manager_user_id=p_manager_user_id and subordinate_user_id=p_subordinate_user_id;
 end if;
 insert into public.admin_permission_audit(actor_id,target_user_id,action,details)
 values(auth.uid(),p_subordinate_user_id,case when p_assign then 'MANAGER_ASSIGNED' else 'MANAGER_REMOVED' end,jsonb_build_object('manager_user_id',p_manager_user_id));
end $function$;

create or replace function public.owner_set_discount_threshold(p_threshold numeric)
returns void language plpgsql security definer set search_path=pg_catalog,public as $function$
begin
 if not public.is_primary_owner() then raise exception 'Primary Owner authorization required.'; end if;
 if p_threshold is null or p_threshold<0 or p_threshold>100 then raise exception 'Threshold must be between 0 and 100.'; end if;
 update public.jbm_discount_policy set approval_threshold_percent=p_threshold,updated_by=auth.uid(),updated_at=now() where singleton=true;
 insert into public.admin_permission_audit(actor_id,action,details) values(auth.uid(),'DISCOUNT_THRESHOLD_UPDATED',jsonb_build_object('threshold_percent',p_threshold));
end $function$;

create or replace function public.owner_upsert_coupon(p_coupon jsonb,p_store_ids uuid[] default '{}')
returns uuid language plpgsql security definer set search_path=pg_catalog,public as $function$
declare v_id uuid; v_code text;
begin
 if not public.is_primary_owner() then raise exception 'Primary Owner authorization required.'; end if;
 if jsonb_typeof(p_coupon) is distinct from 'object' then raise exception 'Coupon details required.'; end if;
 v_code:=upper(trim(coalesce(p_coupon->>'code','')));
 if v_code='' then raise exception 'Coupon code is required.'; end if;
 if exists(select 1 from unnest(coalesce(p_store_ids,'{}')) x where not exists(select 1 from public.stores s where s.id=x)) then raise exception 'Invalid branch selection.'; end if;
 if p_coupon ? 'id' then
  update public.jbm_coupons set code=v_code,description=nullif(p_coupon->>'description',''),discount_type=p_coupon->>'discount_type',discount_value=(p_coupon->>'discount_value')::numeric,starts_at=coalesce((p_coupon->>'starts_at')::timestamptz,now()),expires_at=nullif(p_coupon->>'expires_at','')::timestamptz,usage_limit=nullif(p_coupon->>'usage_limit','')::integer,per_customer_limit=nullif(p_coupon->>'per_customer_limit','')::integer,active=coalesce((p_coupon->>'active')::boolean,true)
  where id=(p_coupon->>'id')::uuid returning id into v_id;
 else
  insert into public.jbm_coupons(code,description,discount_type,discount_value,starts_at,expires_at,usage_limit,per_customer_limit,active,created_by)
  values(v_code,nullif(p_coupon->>'description',''),p_coupon->>'discount_type',(p_coupon->>'discount_value')::numeric,coalesce((p_coupon->>'starts_at')::timestamptz,now()),nullif(p_coupon->>'expires_at','')::timestamptz,nullif(p_coupon->>'usage_limit','')::integer,nullif(p_coupon->>'per_customer_limit','')::integer,coalesce((p_coupon->>'active')::boolean,true),auth.uid()) returning id into v_id;
 end if;
 if v_id is null then raise exception 'Coupon not found.'; end if;
 delete from public.jbm_coupon_branches where coupon_id=v_id;
 insert into public.jbm_coupon_branches(coupon_id,store_id) select v_id,x from unnest(coalesce(p_store_ids,'{}')) x;
 insert into public.admin_permission_audit(actor_id,action,details) values(auth.uid(),'COUPON_UPSERTED',jsonb_build_object('coupon_id',v_id,'code',v_code));
 return v_id;
end $function$;

revoke all on function public.owner_set_user_permission(uuid,text,uuid,boolean) from public,anon;
revoke all on function public.owner_set_user_branch_scope(uuid,text,uuid[]) from public,anon;
revoke all on function public.owner_set_manager(uuid,uuid,boolean) from public,anon;
revoke all on function public.owner_set_discount_threshold(numeric) from public,anon;
revoke all on function public.owner_upsert_coupon(jsonb,uuid[]) from public,anon;
grant execute on function public.owner_set_user_permission(uuid,text,uuid,boolean) to authenticated;
grant execute on function public.owner_set_user_branch_scope(uuid,text,uuid[]) to authenticated;
grant execute on function public.owner_set_manager(uuid,uuid,boolean) to authenticated;
grant execute on function public.owner_set_discount_threshold(numeric) to authenticated;
grant execute on function public.owner_upsert_coupon(jsonb,uuid[]) to authenticated;

commit;