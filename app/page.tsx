"use client";

import React, { useEffect, useState } from "react";
import { supabase } from "../lib/supabase";
import {
  LayoutDashboard,
  Boxes,
  Receipt,
  Truck,
  Users,
  Store,
  ShieldCheck,
  Bell,
  ArrowDownRight,
  Package,
  Wallet,
  Menu,
  LogOut,
  CheckCircle2,
  XCircle,
  Lock,
  Plus,
  Trash2,
  Printer,
  UserPlus,
  EyeOff,
} from "lucide-react";

type StoreItem = {
  id: string;
  name: string;
  location: string;
  is_hq: boolean;
  currency: string;
};

type ProfileItem = {
  id: string;
  full_name: string;
  email: string;
  role: "MAIN_ADMIN" | "SUB_ADMIN" | "STAFF";
  is_verified: boolean;
  assigned_store_id: string | null;
  perm_view_dashboard: boolean;
  perm_billing: boolean;
  perm_stock_in: boolean;
  perm_view_landed_cost: boolean;
  perm_view_selling_price: boolean;
  perm_hrms_rent: boolean;
  perm_audit_logs: boolean;
  perm_manage_branches: boolean;
  perm_manage_users: boolean;
};

type InventoryItem = {
  id: string;
  store_id: string;
  sku: string;
  item_name: string;
  unit: string;
  current_stock: number;
  min_stock_alert: number;
  base_cost: number;
  transport_cost: number;
  labor_cost: number;
  sale_price: number;
};

type CartItem = {
  item: InventoryItem;
  qty: number;
  unitPrice: number;
};

type StockTransaction = {
  id: string;
  store_id: string;
  item_id: string | null;
  invoice_no: string | null;
  customer_trn: string | null;
  txn_type: "SALE" | "STOCK_IN" | "ADJUSTMENT";
  quantity: number;
  sale_price_aed: number;
  subtotal_aed: number;
  vat_amount_aed: number;
  total_amount_aed: number;
  customer_or_supplier: string | null;
  created_at: string;
};

type ExpenseHrmsItem = {
  id: string;
  store_id: string;
  category: "RENT" | "SALARY" | "TRANSPORT" | "UTILITY" | "OTHER";
  title: string;
  staff_name: string | null;
