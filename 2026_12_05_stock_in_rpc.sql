-- JULFAR ERP — Migration 07: secure atomic Stock-In RPC
-- Apply in Supabase SQL Editor after reviewing. This migration does not alter/delete existing stock.
-- It relies on the existing BEFORE INSERT stock_transactions trigger
-- public.handle_stock_transaction() to update inventory exactly once.

DO $$
BEGIN
  IF to_regprocedure('public.handle_stock_transaction()') IS NULL THEN
    RAISE EXCEPTION 'Required stock trigger function public.handle_stock_transaction() is missing';
  END IF;
  IF NOT EXISTS (
    SELECT 1
    FROM pg_trigger t
    JOIN pg_class c ON c.oid = t.tgrelid
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public'
      AND c.relname = 'stock_transactions'
      AND NOT t.tgisinternal
      AND (t.tgtype & 2) = 2       -- BEFORE
      AND (t.tgtype & 4) = 4       -- INSERT
      AND t.tgfoid = 'public.handle_stock_transaction()'::regprocedure
  ) THEN
    RAISE EXCEPTION 'Required BEFORE INSERT trigger using handle_stock_transaction() is missing on stock_transactions';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.record_stock_in(
  p_store_id uuid,
  p_inventory_id uuid,
  p_new_item jsonb,
  p_quantity numeric,
  p_base_unit_cost numeric,
  p_transport_per_unit numeric,
  p_labor_per_unit numeric,
  p_sale_price numeric,
  p_supplier text
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_profile public.profiles%ROWTYPE;
  v_item_id uuid;
  v_item public.inventory%ROWTYPE;
  v_sku text;
  v_name text;
  v_unit text;
  v_min_alert numeric;
  v_base numeric := COALESCE(p_base_unit_cost, 0);
  v_transport numeric := COALESCE(p_transport_per_unit, 0);
  v_labor numeric := COALESCE(p_labor_per_unit, 0);
  v_sale numeric := COALESCE(p_sale_price, 0);
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required';
  END IF;

  SELECT * INTO v_profile
  FROM public.profiles
  WHERE id = v_uid;

  IF NOT FOUND OR NOT COALESCE(v_profile.is_verified, false)
     OR NOT COALESCE(v_profile.is_active, false) THEN
    RAISE EXCEPTION 'Account is not approved and active';
  END IF;

  IF p_store_id IS NULL OR NOT public.can_access_store(p_store_id) THEN
    RAISE EXCEPTION 'You do not have access to this branch';
  END IF;

  -- Primary Owner bypasses module permissions. Additional Main Admins need
  -- the explicit stock_in permission. Staff/Sub Admins use their legacy grant.
  IF NOT public.is_primary_owner() THEN
    IF v_profile.role = 'MAIN_ADMIN' THEN
      IF NOT public.has_admin_permission('stock_in') THEN
        RAISE EXCEPTION 'Stock-in permission required';
      END IF;
    ELSIF NOT COALESCE(v_profile.perm_stock_in, false) THEN
      RAISE EXCEPTION 'Stock-in permission required';
    END IF;
  END IF;

  IF p_quantity IS NULL OR p_quantity <= 0 THEN
    RAISE EXCEPTION 'Quantity must be greater than zero';
  END IF;
  IF v_base < 0 OR v_transport < 0 OR v_labor < 0 OR v_sale < 0 THEN
    RAISE EXCEPTION 'Costs and sale price cannot be negative';
  END IF;
  IF p_inventory_id IS NOT NULL AND p_new_item IS NOT NULL THEN
    RAISE EXCEPTION 'Provide either an existing inventory item or new item details, not both';
  END IF;

  IF p_inventory_id IS NULL THEN
    IF jsonb_typeof(p_new_item) IS DISTINCT FROM 'object' THEN
      RAISE EXCEPTION 'New item details are required';
    END IF;

    v_sku := upper(trim(COALESCE(p_new_item->>'sku', '')));
    v_name := trim(COALESCE(p_new_item->>'item_name', ''));
    v_unit := trim(COALESCE(p_new_item->>'unit', ''));
    IF v_sku = '' OR v_name = '' OR v_unit = '' THEN
      RAISE EXCEPTION 'New item requires SKU, item name and unit';
    END IF;

    BEGIN
      v_min_alert := COALESCE(NULLIF(p_new_item->>'min_stock_alert', '')::numeric, 10);
    EXCEPTION WHEN invalid_text_representation THEN
      RAISE EXCEPTION 'Minimum stock alert must be numeric';
    END;
    IF v_min_alert < 0 THEN
      RAISE EXCEPTION 'Minimum stock alert cannot be negative';
    END IF;

    -- Unique (store_id, sku) constraint prevents duplicate branch SKUs.
    -- Start at zero; the stock transaction trigger applies the received quantity.
    INSERT INTO public.inventory (
      store_id, sku, item_name, unit, current_stock, min_stock_alert,
      base_purchase_price, transport_cost_per_unit, labor_cost_per_unit,
      true_landed_cost, base_cost, transport_cost, labor_cost, sale_price,
      unsold_stock_value, updated_at
    ) VALUES (
      p_store_id, v_sku, v_name, v_unit, 0, v_min_alert,
      0, 0, 0, 0, 0, 0, 0, v_sale, 0, now()
    ) RETURNING id INTO v_item_id;
  ELSE
    SELECT * INTO v_item
    FROM public.inventory
    WHERE id = p_inventory_id
      AND store_id = p_store_id
    FOR UPDATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Inventory item not found in the selected branch';
    END IF;
    v_item_id := v_item.id;

    IF v_sale > 0 THEN
      UPDATE public.inventory
      SET sale_price = v_sale,
          updated_at = now()
      WHERE id = v_item_id;
    END IF;
  END IF;

  -- Transport and labour inputs are per-unit; transaction columns store totals.
  -- Do not update current_stock here: handle_stock_transaction() does that once.
  INSERT INTO public.stock_transactions (
    store_id, item_id, txn_type, quantity, base_unit_cost,
    total_transport_charge, total_labor_charge, unit_sale_price,
    customer_or_supplier, created_by, subtotal_aed, vat_rate, vat_amount_aed
  ) VALUES (
    p_store_id, v_item_id, 'IN', p_quantity, v_base,
    v_transport * p_quantity, v_labor * p_quantity, v_sale,
    NULLIF(trim(COALESCE(p_supplier, '')), ''), v_uid,
    (v_base + v_transport + v_labor) * p_quantity, 0, 0
  );

  INSERT INTO public.audit_logs (
    actor_id, store_id, action, entity_type, entity_id, details
  ) VALUES (
    v_uid, p_store_id, 'STOCK_IN', 'INVENTORY', v_item_id::text,
    jsonb_build_object(
      'quantity', p_quantity,
      'base_unit_cost', v_base,
      'transport_per_unit', v_transport,
      'labor_per_unit', v_labor,
      'sale_price', v_sale,
      'supplier', p_supplier,
      'source', 'record_stock_in'
    )
  );

  RETURN v_item_id;
END;
$$;

REVOKE ALL ON FUNCTION public.record_stock_in(uuid,uuid,jsonb,numeric,numeric,numeric,numeric,numeric,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.record_stock_in(uuid,uuid,jsonb,numeric,numeric,numeric,numeric,numeric,text) FROM anon;
GRANT EXECUTE ON FUNCTION public.record_stock_in(uuid,uuid,jsonb,numeric,numeric,numeric,numeric,numeric,text) TO authenticated;

COMMENT ON FUNCTION public.record_stock_in(uuid,uuid,jsonb,numeric,numeric,numeric,numeric,numeric,text)
IS 'Atomically records stock-in for an existing or new branch inventory item; stock is updated only by handle_stock_transaction trigger.';
