-- Fix stock transaction trigger: generated inventory columns must never be assigned.
-- true_landed_cost and unsold_stock_value are GENERATED ALWAYS columns.
-- PostgreSQL recalculates them automatically when their source columns change.

CREATE OR REPLACE FUNCTION public.handle_stock_transaction()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public'
AS $function$
DECLARE
    v_old_stock NUMERIC(12,2);
    v_old_base NUMERIC(12,2);
    v_old_trans NUMERIC(12,2);
    v_old_labor NUMERIC(12,2);

    v_new_stock NUMERIC(12,2);
    v_new_base NUMERIC(12,2);
    v_new_trans NUMERIC(12,2);
    v_new_labor NUMERIC(12,2);
BEGIN
    IF NEW.quantity IS NULL OR NEW.quantity <= 0 THEN
        RAISE EXCEPTION 'Transaction quantity must be greater than zero';
    END IF;

    IF NEW.txn_type NOT IN ('IN', 'OUT') THEN
        RAISE EXCEPTION 'Invalid transaction type: %', NEW.txn_type;
    END IF;

    IF NEW.txn_type = 'IN' AND (
        COALESCE(NEW.base_unit_cost, 0) < 0
        OR COALESCE(NEW.total_transport_charge, 0) < 0
        OR COALESCE(NEW.total_labor_charge, 0) < 0
    ) THEN
        RAISE EXCEPTION 'Stock-in costs cannot be negative';
    END IF;

    SELECT current_stock, base_purchase_price, transport_cost_per_unit, labor_cost_per_unit
      INTO v_old_stock, v_old_base, v_old_trans, v_old_labor
      FROM public.inventory
     WHERE id = NEW.item_id
       AND store_id = NEW.store_id
     FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Inventory item does not exist in the specified store';
    END IF;

    v_old_stock := COALESCE(v_old_stock, 0);
    v_old_base := COALESCE(v_old_base, 0);
    v_old_trans := COALESCE(v_old_trans, 0);
    v_old_labor := COALESCE(v_old_labor, 0);

    IF v_old_stock < 0 THEN
        RAISE EXCEPTION 'Invalid existing stock balance';
    END IF;

    IF NEW.txn_type = 'IN' THEN
        v_new_stock := v_old_stock + NEW.quantity;

        v_new_base :=
            (v_old_stock * v_old_base
             + NEW.quantity * COALESCE(NEW.base_unit_cost, 0)) / v_new_stock;

        v_new_trans :=
            (v_old_stock * v_old_trans
             + COALESCE(NEW.total_transport_charge, 0)) / v_new_stock;

        v_new_labor :=
            (v_old_stock * v_old_labor
             + COALESCE(NEW.total_labor_charge, 0)) / v_new_stock;
    ELSE
        IF v_old_stock < NEW.quantity THEN
            RAISE EXCEPTION 'Insufficient stock. Available: %, Requested: %',
                v_old_stock, NEW.quantity;
        END IF;

        v_new_stock := v_old_stock - NEW.quantity;
        v_new_base := v_old_base;
        v_new_trans := v_old_trans;
        v_new_labor := v_old_labor;
    END IF;

    -- Do not assign true_landed_cost or unsold_stock_value here.
    -- They are GENERATED ALWAYS and derive from the columns below.
    UPDATE public.inventory
       SET current_stock = v_new_stock,
           base_purchase_price = v_new_base,
           transport_cost_per_unit = v_new_trans,
           labor_cost_per_unit = v_new_labor,
           base_cost = v_new_base,
           transport_cost = v_new_trans,
           labor_cost = v_new_labor,
           updated_at = now()
     WHERE id = NEW.item_id
       AND store_id = NEW.store_id;

    RETURN NEW;
END;
$function$;
