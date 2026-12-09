"use client";

import React, { useEffect, useState } from "react";
import { supabase } from "../lib/supabase";
import BillingPaymentsWorkspace from "./components/BillingPaymentsWorkspace";
import OperationsWorkspace from "./components/OperationsWorkspace";
import DriveDocumentsWorkspace from "./components/DriveDocumentsWorkspace";
import PricingWorkspace from "./components/PricingWorkspace";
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
  role: string;
  is_verified: boolean;
  is_active: boolean;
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
  description: string | null;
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
  txn_type: "IN" | "OUT";
  quantity: number;
  unit_sale_price: number;
  subtotal_aed: number;
  vat_amount_aed: number;
  customer_or_supplier: string | null;
  created_at: string;
};

type ExpenseHrmsItem = {
  id: string;
  store_id: string;
  category: "SHOP_RENT" | "STAFF_SALARY" | "UTILITIES" | "OTHER";
  title: string;
  staff_name: string | null;
  amount: number;
  expense_month: string;
};

export default function Home() {
  // Auth & Registration State
  const [session, setSession] = useState<any>(null);
  const [authLoading, setAuthLoading] = useState(true);
  const [authMode, setAuthMode] = useState<"LOGIN" | "REGISTER" | "RESET">("LOGIN");
  const [fullName, setFullName] = useState("");
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [authMessage, setAuthMessage] = useState("");
  const [authError, setAuthError] = useState("");

  // Navigation & Data State
  const [activeTab, setActiveTab] = useState("Dashboard");
  const [mobileMenuOpen, setMobileMenuOpen] = useState(false);
  const [stores, setStores] = useState<StoreItem[]>([]);
  const [selectedStoreId, setSelectedStoreId] = useState<string>(
    "11111111-1111-1111-1111-111111111111"
  );
  const [profiles, setProfiles] = useState<ProfileItem[]>([]);
  const [currentUserProfile, setCurrentUserProfile] =
    useState<ProfileItem | null>(null);
  const [inventory, setInventory] = useState<InventoryItem[]>([]);
  const [transactions, setTransactions] = useState<StockTransaction[]>([]);
  const [expenses, setExpenses] = useState<ExpenseHrmsItem[]>([]);
  const [statusMessage, setStatusMessage] = useState("");
  const [invoiceSaving, setInvoiceSaving] = useState(false);
  const [stockInSaving, setStockInSaving] = useState(false);
  const [isMasterOwner, setIsMasterOwner] = useState(false);
  const [delegatedPermissions, setDelegatedPermissions] = useState<Record<string, boolean>>({});
  const [permissionEngineStatus, setPermissionEngineStatus] = useState<"idle" | "checking" | "ready" | "missing" | "denied">("idle");
  // Keep grant selections keyed by user ID so editing one administrator never changes another row.
  const [adminGrantPermissions, setAdminGrantPermissions] = useState<Record<string, string>>({});
  const [adminGrantStores, setAdminGrantStores] = useState<Record<string, string>>({});
  const [adminAllBranchScope, setAdminAllBranchScope] = useState<Record<string, boolean>>({});
  const [adminAllBranchSaving, setAdminAllBranchSaving] = useState<Record<string, boolean>>({});
  const [adminSelectedBranches, setAdminSelectedBranches] = useState<Record<string, string[]>>({});
  const [adminAccessMatrix, setAdminAccessMatrix] = useState<any>({ permissions: [], branch_scopes: [], branch_grants: [], managers: [], coupons: [], discount_threshold: 10 });
  const [adminBulkPermissionKeys, setAdminBulkPermissionKeys] = useState<Record<string, string[]>>({});
  const [adminManagerSelections, setAdminManagerSelections] = useState<Record<string, string>>({});
  const [adminDiscountThreshold, setAdminDiscountThreshold] = useState("10");
  const [adminCouponCode, setAdminCouponCode] = useState("");
  const [adminCouponType, setAdminCouponType] = useState<"PERCENT" | "FIXED">("PERCENT");
  const [adminCouponValue, setAdminCouponValue] = useState("5");
  const [adminCouponExpiry, setAdminCouponExpiry] = useState("");
  const [adminCouponBranches, setAdminCouponBranches] = useState<string[]>([]);


  useEffect(() => { let active = true; supabase.rpc("is_primary_owner").then(({ data, error }) => { if (active && !error) setIsMasterOwner(data === true); }); return () => { active = false; }; }, []);

  async function loadAdminAccessMatrix() {
    if (!isMasterOwner) return;
    const { data, error } = await supabase.rpc("owner_get_access_matrix");
    if (error) { notify("Could not load detailed access matrix: " + error.message); return; }
    const matrix = data || {};
    setAdminAccessMatrix(matrix);
    setAdminDiscountThreshold(String(matrix.discount_threshold ?? 10));
    const all = Object.fromEntries((matrix.branch_scopes || []).map((x: any) => [x.user_id, Boolean(x.all_branches)]));
    setAdminAllBranchScope(all);
  }

  useEffect(() => {
    if (isMasterOwner && activeTab === "Admin & Permissions") void loadAdminAccessMatrix();
  }, [isMasterOwner, activeTab]);

  useEffect(() => {
    let active = true;
    const keys = ["dashboard_view","billing_view","billing_manage","stock_in","inventory_view","landed_cost_view","selling_price_view","pricing_view","tasks_view","hrms_view","expenses_manage","branches_view","branches_manage","staff_manage","audit_logs_view","documents_view","documents_manage","pricing_manage","pricing_policy_manage","employees_manage","tasks_manage","leave_approve","attendance_view","attendance_manage","purchasing_manage","billing_discount_apply","billing_discount_approve"];
    if (!session?.user?.id || !selectedStoreId) {
      setDelegatedPermissions({});
      setPermissionEngineStatus("idle");
      return () => { active = false; };
    }
    setPermissionEngineStatus("checking");
    void (async () => {
      const [branchResult, permissionResults] = await Promise.all([
        supabase.rpc("jbm_can_access_store", { p_store_id: selectedStoreId }),
        Promise.all(keys.map(async (key) => {
          const { data, error } = await supabase.rpc("jbm_has_permission", { p_store_id: selectedStoreId, p_permission_key: key });
          return { key, allowed: !error && data === true, error };
        })),
      ]);
      if (!active) return;
      setDelegatedPermissions(Object.fromEntries(permissionResults.map(({ key, allowed }) => [key, allowed])));
      const errors = [branchResult.error, ...permissionResults.map((entry) => entry.error)].filter(Boolean);
      const migrationMissing = errors.some((error) =>
        error?.code === "PGRST202" ||
        /could not find the function|function .* does not exist|schema cache/i.test(error?.message || "")
      );
      if (migrationMissing || errors.length > 0) {
        setPermissionEngineStatus("missing");
      } else {
        setPermissionEngineStatus(branchResult.data === true ? "ready" : "denied");
      }
    })();
    return () => { active = false; };
  }, [session?.user?.id, selectedStoreId, isMasterOwner]);

  // Multi-Item UAE VAT Billing State
  const [selectedBillItemId, setSelectedBillItemId] = useState("");
  const [billQty, setBillQty] = useState("1");
  const [billUnitPrice, setBillUnitPrice] = useState("");
  const [cart, setCart] = useState<CartItem[]>([]);
  const [customerName, setCustomerName] = useState("");
  const [customerPhone, setCustomerPhone] = useState("");
  const [customerEmail, setCustomerEmail] = useState("");
  const [customerTrn, setCustomerTrn] = useState("");
  const [billDiscount, setBillDiscount] = useState("0");
  const [billDiscountReason, setBillDiscountReason] = useState("");
  const [lastInvoice, setLastInvoice] = useState<{
    invoiceNo: string;
    date: string;
    storeName: string;
    storeLocation: string;
    customerName: string;
    customerTrn: string;
    items: CartItem[];
    subtotal: number;
    discount: number;
    discountReason: string;
    vat: number;
    grandTotal: number;
  } | null>(null);

  // Stock-In Form State
  const [stockMode, setStockMode] = useState<"EXISTING" | "NEW">("EXISTING");
  const [selectedItemId, setSelectedItemId] = useState("");
  const [newSku, setNewSku] = useState("");
  const [newItemName, setNewItemName] = useState("");
  const [newItemDescription, setNewItemDescription] = useState("");
  const [newUnit, setNewUnit] = useState("Bags");
  const [minAlertQty, setMinAlertQty] = useState("10");
  const [stockQty, setStockQty] = useState("");
  const [baseCost, setBaseCost] = useState("");
  const [transportCost, setTransportCost] = useState("0");
  const [laborCost, setLaborCost] = useState("0");
  const [salePrice, setSalePrice] = useState("");
  const [supplierName, setSupplierName] = useState("");

  // Branch & Expense Form State
  const [newBranchName, setNewBranchName] = useState("");
  const [newBranchLocation, setNewBranchLocation] = useState("");
  const [expCategory, setExpCategory] = useState<
    "SHOP_RENT" | "STAFF_SALARY" | "UTILITIES" | "OTHER"
  >("STAFF_SALARY");
  const [expTitle, setExpTitle] = useState("");
  const [expStaffName, setExpStaffName] = useState("");
  const [expAmount, setExpAmount] = useState("");
  const [expDate, setExpDate] = useState("");

  useEffect(() => {
    setExpDate(new Date().toISOString().split("T")[0]);

    supabase.auth.getSession().then(({ data: { session } }) => {
      setSession(session);
      setAuthLoading(false);
    });

    const {
      data: { subscription },
    } = supabase.auth.onAuthStateChange((event, session) => {
      setSession(session);
      if (event === "PASSWORD_RECOVERY") {
        setAuthMode("RESET");
        setAuthError("");
        setAuthMessage("Enter your new password below.");
      }
    });

    return () => subscription.unsubscribe();
  }, []);

  useEffect(() => {
    if (session?.user) {
      fetchAllData();
    }
  }, [session, selectedStoreId]);

  function notify(msg: string) {
    setStatusMessage(msg);
    setTimeout(() => setStatusMessage(""), 3500);
  }

  async function fetchAllData() {
    if (!session?.user?.id) return;

    const { data: storesData, error: storesError } = await supabase
      .from("stores")
      .select("*")
      .order("is_hq", { ascending: false });
    if (storesError) {
      notify(`Could not load branches: ${storesError.message}`);
    } else if (storesData) {
      setStores(storesData);
    }

    const { data: profilesData, error: profilesError } = await supabase
      .from("profiles")
      .select("*")
      .order("created_at", { ascending: true });
    if (profilesError) {
      notify(`Could not verify your ERP permissions: ${profilesError.message}`);
      return;
    }

    const profileRows = (profilesData || []) as ProfileItem[];
    setProfiles(profileRows);
    const me = profileRows.find((profile) => profile.id === session.user.id) || null;
    if (!me || !me.is_verified || !me.is_active) {
      await supabase.auth.signOut();
      setSession(null);
      setCurrentUserProfile(null);
      setInventory([]);
      setTransactions([]);
      setExpenses([]);
      setAuthError(
        !me
          ? "Your ERP profile is not provisioned. Contact the Main Admin."
          : !me.is_verified
            ? "Your account is awaiting administrator verification."
            : "Your account has been deactivated. Contact the Main Admin."
      );
      return;
    }

    setCurrentUserProfile(me);
    const effectiveStoreId =
      me.role === "STAFF" && me.assigned_store_id
        ? me.assigned_store_id
        : selectedStoreId;

    if (effectiveStoreId !== selectedStoreId) {
      setSelectedStoreId(effectiveStoreId);
    }

    const [
      { data: invData, error: inventoryError },
      { data: txnData, error: transactionError },
      { data: expData, error: expenseError },
    ] = await Promise.all([
      supabase
        .from("inventory")
        .select("*")
        .eq("store_id", effectiveStoreId)
        .order("item_name", { ascending: true }),
      supabase
        .from("stock_transactions")
        .select("*")
        .eq("store_id", effectiveStoreId)
        .order("created_at", { ascending: false })
        .limit(5000),
      supabase
        .from("expenses_hrms")
        .select("*")
        .eq("store_id", effectiveStoreId)
        .order("expense_month", { ascending: false }),
    ]);

    if (inventoryError) notify(`Could not load inventory: ${inventoryError.message}`);
    if (transactionError) notify(`Could not load stock history: ${transactionError.message}`);
    if (expenseError) notify(`Could not load expenses: ${expenseError.message}`);

    setInventory(invData || []);
    setTransactions(txnData || []);
    setExpenses(expData || []);

    if (invData && invData.length > 0) {
      if (!selectedItemId || !invData.some((item) => item.id === selectedItemId)) {
        setSelectedItemId(invData[0].id);
      }
      if (!selectedBillItemId || !invData.some((item) => item.id === selectedBillItemId)) {
        setSelectedBillItemId(invData[0].id);
        setBillUnitPrice(String(invData[0].sale_price));
      }
    } else {
      setSelectedItemId("");
      setSelectedBillItemId("");
      setBillUnitPrice("");
    }
  }

    async function handleAuthSubmit(e: React.FormEvent) {
    e.preventDefault();
    setAuthError("");
    setAuthMessage("");

    if (authMode === "RESET") {
      const { error } = await supabase.auth.updateUser({ password });
      if (error) setAuthError(error.message);
      else {
        setPassword("");
        setAuthMessage("Password updated. You can now sign in with your new password.");
        setAuthMode("LOGIN");
      }
      return;
    }

    if (authMode === "LOGIN") {
      const { error } = await supabase.auth.signInWithPassword({ email, password });
      if (error) setAuthError(error.message);
      return;
    }

    const redirectTo = typeof window !== "undefined" ? `${window.location.origin}/` : undefined;
    const { data, error } = await supabase.auth.signUp({
      email,
      password,
      options: {
        data: { full_name: fullName || email.split("@")[0] },
        emailRedirectTo: redirectTo,
      },
    });
    if (error) setAuthError(error.message);
    else if (data.session) setSession(data.session);
    else {
      setAuthMessage("Registration received. Check your email and confirm your address before signing in. Your ERP access may also require Main Admin approval.");
      setAuthMode("LOGIN");
    }
  }

  async function handleGoogleSignIn() {
    setAuthError("");
    const { error } = await supabase.auth.signInWithOAuth({
      provider: "google",
      options: { redirectTo: typeof window !== "undefined" ? window.location.origin : undefined },
    });
    if (error) setAuthError(error.message);
  }

  async function handleForgotPassword() {
    setAuthError("");
    setAuthMessage("");
    if (!email.trim()) {
      setAuthError("Enter your email address first.");
      return;
    }
    const redirectTo = typeof window !== "undefined" ? `${window.location.origin}/` : undefined;
    const { error } = await supabase.auth.resetPasswordForEmail(email, { redirectTo });
    if (error) setAuthError(error.message);
    else setAuthMessage("If an account exists for this email, a password-reset link has been sent.");
  }

  async function handleLogout() {
    await supabase.auth.signOut();
    setSession(null);
    setCurrentUserProfile(null);
  }

  async function setAdminAllBranchAccess(userId: string, enabled: boolean) {
    if (!isMasterOwner) return notify("Only the Primary Owner can change branch scope.");
    setAdminAllBranchSaving((current) => ({ ...current, [userId]: true }));
    const { error } = await supabase.rpc("owner_set_user_branch_scope", {
      p_user_id: userId, p_scope_type: enabled ? "ALL_BRANCHES" : "NONE", p_store_ids: [],
    });
    setAdminAllBranchSaving((current) => ({ ...current, [userId]: false }));
    if (error) return notify("Branch scope update failed: " + error.message);
    setAdminAllBranchScope((current) => ({ ...current, [userId]: enabled }));
    notify(enabled ? "All current and future branches granted." : "All-branch access removed.");
    await loadAdminAccessMatrix();
  }

  async function saveSelectedBranchScope(userId: string) {
    const selected = adminSelectedBranches[userId] || [];
    if (!selected.length) return notify("Select at least one branch.");
    const { error } = await supabase.rpc("owner_set_user_branch_scope", {
      p_user_id: userId, p_scope_type: "SELECTED_BRANCHES", p_store_ids: selected,
    });
    if (error) return notify("Selected branch scope failed: " + error.message);
    notify("Selected branch access saved.");
    await loadAdminAccessMatrix();
  }

  async function savePermissionMatrix(userId: string, permissionKey: string, enabled: boolean, storeId: string | null = null) {
    const { error } = await supabase.rpc("owner_set_user_permission", {
      p_user_id: userId, p_permission_key: permissionKey, p_store_id: storeId, p_granted: enabled,
    });
    if (error) return notify("Permission update failed: " + error.message);
    await loadAdminAccessMatrix();
  }

  async function saveBulkPermissions(userId: string, enabled: boolean) {
    const keys = adminBulkPermissionKeys[userId] || [];
    if (!keys.length) return notify("Select one or more permissions first.");
    const storesForUser = adminSelectedBranches[userId] || [];
    const targets: (string | null)[] = adminAllBranchScope[userId] ? [null] : storesForUser.length ? storesForUser : [null];
    for (const key of keys) for (const storeId of targets) {
      const { error } = await supabase.rpc("owner_set_user_permission", { p_user_id: userId, p_permission_key: key, p_store_id: storeId, p_granted: enabled });
      if (error) return notify("Bulk permission update stopped: " + error.message);
    }
    notify(enabled ? "Selected permissions granted." : "Selected permissions revoked.");
    await loadAdminAccessMatrix();
  }

  async function saveManager(userId: string, managerId: string, assign: boolean) {
    if (!managerId) return notify("Choose a manager first.");
    const { error } = await supabase.rpc("owner_set_manager", { p_manager_user_id: managerId, p_subordinate_user_id: userId, p_assign: assign });
    if (error) return notify("Reporting-line update failed: " + error.message);
    notify("Reporting line updated.");
    await loadAdminAccessMatrix();
  }

  async function saveDiscountThreshold() {
    const value = Number(adminDiscountThreshold);
    if (!Number.isFinite(value) || value < 0 || value > 100) return notify("Enter a threshold from 0 to 100.");
    const { error } = await supabase.rpc("owner_set_discount_threshold", { p_threshold: value });
    if (error) return notify("Discount policy update failed: " + error.message);
    notify("Discount approval threshold saved.");
    await loadAdminAccessMatrix();
  }

  async function saveCoupon() {
    if (!adminCouponCode.trim() || !Number.isFinite(Number(adminCouponValue)) || Number(adminCouponValue) <= 0) return notify("Enter a valid coupon code and discount.");
    const { error } = await supabase.rpc("owner_upsert_coupon", {
      p_coupon: { code: adminCouponCode.trim().toUpperCase(), discount_type: adminCouponType, discount_value: Number(adminCouponValue), expires_at: adminCouponExpiry || null, active: true },
      p_store_ids: adminCouponBranches,
    });
    if (error) return notify("Coupon save failed: " + error.message);
    setAdminCouponCode(""); setAdminCouponExpiry("");
    notify("Coupon created.");
    await loadAdminAccessMatrix();
  }

  async function grantAdminPermission(userId: string, permissionKey: string, grant: boolean) {
    if (!isMasterOwner) return notify("Only the Primary Owner can change user permissions.");
    const { error } = await supabase.rpc("owner_set_user_permission", {
      p_user_id: userId, p_permission_key: permissionKey,
      p_store_id: null, p_granted: grant,
    });
    if (error) return notify("Permission update failed: " + error.message);
    notify(grant ? "Permission granted." : "Permission revoked.");
    await fetchAllData();
  }

  async function grantAdminStore(userId: string, storeId: string, grant: boolean) {
    if (!isMasterOwner) return notify("Only the Primary Owner can change branch access.");
    if (!storeId) return notify("Select a branch first.");
    const rpc = grant ? "owner_grant_admin_store" : "owner_revoke_admin_store";
    const { error } = await supabase.rpc(rpc, { p_user_id: userId, p_store_id: storeId });
    if (error) return notify("Branch access update failed: " + error.message);
    notify(grant ? "Branch access granted." : "Branch access revoked.");
    await fetchAllData();
  }

  async function updateUserProfile(
    userId: string,
    updates: Partial<ProfileItem>
  ) {
    if (!isMasterOwner) return notify("Only the Primary Owner can change account access.");
    if (userId === currentUserProfile?.id) return notify("Your own owner account cannot be changed here.");
    let error: { message: string } | null = null;
    if (typeof updates.role === "string") {
      const result = await supabase.rpc("owner_set_user_role", { p_user_id: userId, p_role: updates.role });
      error = result.error;
    } else if (typeof updates.assigned_store_id !== "undefined") {
      const result = await supabase.rpc("owner_set_assigned_store", { p_user_id: userId, p_store_id: updates.assigned_store_id });
      error = result.error;
    } else {
      const entry = Object.entries(updates).find(([key, value]) =>
        ["is_verified","is_active","perm_view_dashboard","perm_billing","perm_stock_in","perm_view_landed_cost","perm_view_selling_price","perm_hrms_rent","perm_audit_logs","perm_manage_branches","perm_manage_users"].includes(key) && typeof value === "boolean"
      );
      if (!entry) return notify("No supported access change was selected.");
      const result = await supabase.rpc("owner_set_profile_access_flag", {
        p_user_id: userId, p_field: entry[0], p_value: entry[1],
      });
      error = result.error;
    }
    if (error) notify("Access update failed: " + error.message);
    else {
      notify("Account access updated.");
      await fetchAllData();
    }
  }

  // Add item to UAE VAT Bill Cart
  function handleAddToBillCart(e: React.FormEvent) {
    e.preventDefault();
    const item = inventory.find((i) => i.id === selectedBillItemId);
    const qty = Number(billQty);
    const price = Number(billUnitPrice);

    if (!item) return notify("Select a material");
    if (!Number.isFinite(qty) || qty <= 0) return notify("Quantity must be greater than 0");
    if (!Number.isFinite(price) || price < 0) return notify("Enter a valid selling price");

    const alreadyInCart =
      cart.find((c) => c.item.id === item.id)?.qty || 0;
    if (qty + alreadyInCart > Number(item.current_stock)) {
      return notify(
        `Insufficient stock! Available: ${item.current_stock} ${item.unit}`
      );
    }

    setCart((prev) => {
      const existingIndex = prev.findIndex((c) => c.item.id === item.id);
      if (existingIndex > -1) {
        const updated = [...prev];
        updated[existingIndex].qty += qty;
        updated[existingIndex].unitPrice = price;
        return updated;
      }
      return [...prev, { item, qty, unitPrice: price }];
    });

    setBillQty("1");
  }

  function removeFromCart(itemId: string) {
    setCart((prev) => prev.filter((c) => c.item.id !== itemId));
  }

  // Finalize UAE Tax Invoice
  async function handleFinalizeInvoice() {
    if (invoiceSaving) return;
    if (cart.length === 0) return notify("Add at least one item to the bill");
    if (!selectedStoreId) return notify("Select a branch before billing");
    const grossSubtotal = cart.reduce((sum, line) => sum + line.qty * line.unitPrice, 0);
    const discount = Number(billDiscount || 0);
    if (!Number.isFinite(discount) || discount < 0 || discount > grossSubtotal) return notify("Discount must be between zero and the invoice subtotal.");
    if (discount > 0 && !billDiscountReason.trim()) return notify("Enter a reason for the discount.");
    const subtotal = grossSubtotal - discount;
    const vat = Math.round(subtotal * 0.05 * 100) / 100;
    const grandTotal = subtotal + vat;
    setInvoiceSaving(true);
    try {
    const invoiceArgs = {
      p_store_id: selectedStoreId,
      p_customer_name: customerName.trim() || "Walk-in Customer",
      p_customer_phone: customerPhone.trim() || null,
      p_customer_email: customerEmail.trim() || null,
      p_customer_trn: customerTrn.trim() || null,
      p_items: cart.map((line) => ({ inventory_id: line.item.id, quantity: line.qty, unit_sale_price: line.unitPrice })),
      p_notes: "Created through Julfar ERP",
    };
    const { data: invoiceId, error } = discount > 0
      ? await supabase.rpc("create_discounted_sales_invoice", { ...invoiceArgs, p_discount_amount: discount, p_discount_reason: billDiscountReason.trim() })
      : await supabase.rpc("create_sales_invoice", invoiceArgs);
    if (error) return notify(`Billing failed: ${error.message}`);
    if (!invoiceId) return notify("Invoice was not created. No invoice ID was returned.");
    const { data: savedInvoice, error: invoiceReadError } = await supabase
      .from("sales_invoices")
      .select("invoice_no,subtotal_aed,discount_amount_aed,discount_reason,vat_amount_aed,total_amount_aed")
      .eq("id", invoiceId)
      .eq("store_id", selectedStoreId)
      .single();
    if (invoiceReadError || !savedInvoice) {
      return notify("Invoice was saved, but its official details could not be loaded. Do not create it again; contact an administrator with reference " + String(invoiceId));
    }
    const activeStore = stores.find((store) => store.id === selectedStoreId);
    const invoiceNo = savedInvoice.invoice_no;
    setLastInvoice({
      invoiceNo, date: new Date().toLocaleString(),
      storeName: activeStore?.name || "Julfar Building Materials LLC",
      storeLocation: activeStore?.location || "Ras Al Khaimah, UAE",
      customerName: customerName.trim() || "Walk-in Customer",
      customerTrn: customerTrn.trim() || "N/A",
      items: [...cart],
      subtotal: Number(savedInvoice.subtotal_aed),
      discount: Number(savedInvoice.discount_amount_aed || 0),
      discountReason: savedInvoice.discount_reason || "",
      vat: Number(savedInvoice.vat_amount_aed),
      grandTotal: Number(savedInvoice.total_amount_aed),
    });
    setCart([]);
    setCustomerName("");
    setCustomerPhone("");
    setCustomerEmail("");
    setCustomerTrn("");
    setBillDiscount("0");
    setBillDiscountReason("");
    notify(`Tax invoice ${invoiceNo} created successfully.`);
    await fetchAllData();
    } catch (invoiceError) {
      notify(`Invoice processing encountered an unexpected error: ${invoiceError instanceof Error ? invoiceError.message : "Unknown error"}. Check invoice history before retrying.`);
    } finally {
      setInvoiceSaving(false);
    }
  }

  async function handleStockIn(e: React.FormEvent) {
    e.preventDefault();
    if (stockInSaving) return;
    const qty = Number(stockQty), bCost = Number(baseCost), tCost = Number(transportCost);
    const lCost = Number(laborCost), sPrice = Number(salePrice);
    if (!selectedStoreId) return notify("Select a branch first");
    if (!Number.isFinite(qty) || qty <= 0) return notify("Quantity must be greater than 0");
    if ([bCost, tCost, lCost, sPrice].some((v) => !Number.isFinite(v) || v < 0)) return notify("Costs and selling price must be valid non-negative numbers");
    const isNewItem = stockMode === "NEW";
    if (isNewItem && (!newSku.trim() || !newItemName.trim() || !newUnit.trim())) return notify("Enter SKU, item name and unit for the new item");
    if (!isNewItem && !selectedItemId) return notify("Select an existing inventory item");
    setStockInSaving(true);
    try {
      const { data: itemId, error } = await supabase.rpc("record_stock_in", {
        p_store_id: selectedStoreId,
        p_inventory_id: isNewItem ? null : selectedItemId,
        p_new_item: isNewItem ? { sku: newSku.trim().toUpperCase(), item_name: newItemName.trim(), description: newItemDescription.trim() || null, unit: newUnit, min_stock_alert: Number(minAlertQty) || 10 } : null,
        p_quantity: qty,
        p_base_unit_cost: bCost,
        p_transport_per_unit: tCost,
        p_labor_per_unit: lCost,
        p_sale_price: sPrice,
        p_supplier: supplierName.trim() || null,
      });
      if (error) return notify(`Stock-In failed: ${error.message}`);
      if (!itemId) return notify("Stock-In did not return an inventory item ID");
      setStockQty("");
      setNewSku("");
      setNewItemName("");
      setNewItemDescription("");
      setSupplierName("");
      notify("Stock-In recorded successfully. Inventory was updated by the database transaction.");
      await fetchAllData();
    } catch (stockError) {
      notify(`Stock-In could not be completed: ${stockError instanceof Error ? stockError.message : "Unexpected error"}`);
    } finally {
      setStockInSaving(false);
    }
  }

  async function handleAddBranch(e: React.FormEvent) {
    e.preventDefault();
    if (!newBranchName.trim()) return;
    const { error } = await supabase.from("stores").insert({
      name: newBranchName,
      location: newBranchLocation || "UAE",
      is_hq: false,
      currency: "AED",
    });
    if (error) notify(`Error: ${error.message}`);
    else {
      setNewBranchName("");
      setNewBranchLocation("");
      notify("New branch added!");
      fetchAllData();
    }
  }

  async function handleAddExpense(e: React.FormEvent) {
    e.preventDefault();
    const amt = Number(expAmount);
    if (!expTitle.trim() || !Number.isFinite(amt) || amt <= 0)
      return notify("Enter a valid title and an amount greater than zero");

    const { error } = await supabase.from("expenses_hrms").insert({
      store_id: selectedStoreId,
      category: expCategory,
      title: expTitle.trim(),
      staff_name: expStaffName.trim() || null,
      amount: amt,
      expense_month: expDate.slice(0, 7),
      recorded_by: session.user.id,
    });

    if (error) return notify(`Error: ${error.message}`);

    setExpTitle("");
    setExpStaffName("");
    setExpAmount("");
    notify("Expense / HRMS record saved!");
    fetchAllData();
  }

  if (authLoading) {
    return (
      <div className="flex min-h-screen items-center justify-center bg-slate-950 text-white">
        Loading Julfar ERP...
      </div>
    );
  }

  // ==========================================================================
  // 1. LOGIN & SELF-REGISTRATION SCREEN
  // ==========================================================================
  if (!session) {
    return (
      <div className="flex min-h-screen items-center justify-center bg-slate-950 px-4">
        <div className="w-full max-w-md rounded-2xl border border-slate-800 bg-slate-900 p-8 text-white shadow-xl">
          <div className="mb-6 text-center">
            <div className="mx-auto mb-3 flex h-12 w-12 items-center justify-center rounded-xl bg-blue-600">
              {authMode === "LOGIN" ? <Lock size={24} /> : authMode === "REGISTER" ? <UserPlus size={24} /> : <Lock size={24} />}
            </div>
            <h1 className="text-2xl font-bold tracking-wide">JULFAR ERP</h1>
            <p className="mt-1 text-xs uppercase tracking-widest text-slate-400">
              Building Materials LLC · UAE
            </p>
          </div>

          {authMode !== "RESET" && <div className="mb-6 grid grid-cols-2 rounded-lg bg-slate-800 p-1 text-xs font-semibold">
            <button
              type="button"
              onClick={() => {
                setAuthMode("LOGIN");
                setAuthError("");
              }}
              className={`rounded-md py-2 ${
                authMode === "LOGIN"
                  ? "bg-blue-600 text-white"
                  : "text-slate-400"
              }`}
            >
              Sign In
            </button>
            <button
              type="button"
              onClick={() => {
                setAuthMode("REGISTER");
                setAuthError("");
              }}
              className={`rounded-md py-2 ${
                authMode === "REGISTER"
                  ? "bg-blue-600 text-white"
                  : "text-slate-400"
              }`}
            >
              Register Account
            </button>
          </div>}

          <form onSubmit={handleAuthSubmit} className="space-y-4">
            {authMode === "REGISTER" && (
              <div>
                <label className="block text-xs font-medium text-slate-400">
                  Full Name
                </label>
                <input
                  type="text"
                  required
                  value={fullName}
                  onChange={(e) => setFullName(e.target.value)}
                  placeholder="Enter your name"
                  className="mt-1 w-full rounded-lg border border-slate-700 bg-slate-800 px-3 py-2.5 text-sm text-white focus:border-blue-500 focus:outline-none"
                />
              </div>
            )}

            <div>
              <label className="block text-xs font-medium text-slate-400">
                Email Address
              </label>
              <input
                type="email"
                required
                value={email}
                onChange={(e) => setEmail(e.target.value)}
                placeholder="name@julfar.ae"
                className="mt-1 w-full rounded-lg border border-slate-700 bg-slate-800 px-3 py-2.5 text-sm text-white focus:border-blue-500 focus:outline-none"
              />
            </div>

            <div>
              <label className="block text-xs font-medium text-slate-400">
                Password
              </label>
              <input
                type="password"
                required
                minLength={8}
                value={password}
                onChange={(e) => setPassword(e.target.value)}
                placeholder="Minimum 8 characters"
                className="mt-1 w-full rounded-lg border border-slate-700 bg-slate-800 px-3 py-2.5 text-sm text-white focus:border-blue-500 focus:outline-none"
              />
            </div>

            {authError && (
              <p className="rounded-lg bg-red-500/10 p-3 text-xs text-red-400">
                {authError}
              </p>
            )}
            {authMessage && (
              <p className="rounded-lg bg-green-500/10 p-3 text-xs text-green-400">
                {authMessage}
              </p>
            )}

            {authMode === "LOGIN" && (
              <div className="flex items-center justify-between gap-3 text-xs">
                <button type="button" onClick={handleForgotPassword} className="text-blue-400 hover:text-blue-300">Forgot password?</button>
                <button type="button" onClick={handleGoogleSignIn} className="text-slate-300 hover:text-white">Continue with Google</button>
              </div>
            )}
            {authMode === "RESET" && (
              <button type="button" onClick={() => { setAuthMode("LOGIN"); setAuthError(""); setAuthMessage(""); }} className="w-full text-xs text-slate-400 hover:text-white">Back to sign in</button>
            )}
            <button type="submit" className="w-full rounded-lg bg-blue-600 py-2.5 text-sm font-semibold text-white hover:bg-blue-500">
              {authMode === "LOGIN" ? "Sign In to ERP" : authMode === "REGISTER" ? "Create Account" : "Update Password"}
            </button>
          </form>
        </div>
      </div>
    );
  }

  // ==========================================================================
  // 2. UNVERIFIED USER VIEW (ONLY PRODUCT AVAILABILITY - ZERO PRICES/COSTS)
  // ==========================================================================
  if (currentUserProfile && !currentUserProfile.is_verified) {
    return (
      <main className="min-h-screen bg-slate-100 text-slate-900">
        <header className="flex items-center justify-between border-b border-slate-200 bg-white px-6 py-4">
          <div>
            <h1 className="text-lg font-bold">
              JULFAR BUILDING MATERIALS LLC
            </h1>
            <p className="text-xs text-amber-600">
              Account Pending Admin Verification · Catalog View Only (Prices
              Hidden)
            </p>
          </div>
          <div className="flex items-center gap-3">
            <select
              value={selectedStoreId}
              onChange={(e) => setSelectedStoreId(e.target.value)}
              className="rounded-lg border border-slate-200 bg-slate-50 px-3 py-2 text-xs font-medium"
            >
              {stores.map((s) => (
                <option key={s.id} value={s.id}>
                  {s.name}
                </option>
              ))}
            </select>
            <button
              onClick={handleLogout}
              className="flex items-center gap-1 rounded-lg bg-slate-900 px-3 py-2 text-xs text-white"
            >
              <LogOut size={14} /> Sign Out
            </button>
          </div>
        </header>

        <div className="mx-auto max-w-5xl p-6">
          <div className="mb-6 flex items-center gap-3 rounded-xl border border-amber-200 bg-amber-50 p-4 text-amber-900">
            <EyeOff size={20} className="flex-shrink-0 text-amber-600" />
            <div className="text-xs">
              <p className="font-bold">
                Welcome, {currentUserProfile.full_name}!
              </p>
              <p className="mt-0.5">
                Your credentials are created. Until the Main Admin verifies your
                account and assigns your branch/permissions, you can only view
                available stock quantities. All purchase costs, selling prices,
                billing, and financial data are restricted.
              </p>
            </div>
          </div>

          <div className="overflow-hidden rounded-2xl border border-slate-200 bg-white shadow-sm">
            <div className="border-b border-slate-200 px-6 py-4">
              <h2 className="font-bold">Available Building Materials</h2>
            </div>
            <table className="w-full text-left text-sm">
              <thead className="bg-slate-50 text-xs uppercase text-slate-500">
                <tr>
                  <th className="px-6 py-3">SKU</th>
                  <th className="px-6 py-3">Material Name</th>
                  <th className="px-6 py-3">Available Quantity</th>
                  <th className="px-6 py-3">Status</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-100">
                {inventory.map((item) => (
                  <tr key={item.id}>
                    <td className="px-6 py-4 text-slate-500">{item.sku}</td>
                    <td className="px-6 py-4 font-medium">{item.item_name}</td>
                    <td className="px-6 py-4">
                      {item.current_stock} {item.unit}
                    </td>
                    <td className="px-6 py-4">
                      <span
                        className={`rounded-full px-3 py-1 text-xs font-medium ${
                          Number(item.current_stock) > 0
                            ? "bg-green-100 text-green-700"
                            : "bg-red-100 text-red-700"
                        }`}
                      >
                        {Number(item.current_stock) > 0
                          ? "In Stock"
                          : "Out of Stock"}
                      </span>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </div>
      </main>
    );
  }

  // ==========================================================================
  // 3. VERIFIED USER ERP (DYNAMICALLY FILTERED BY ADMIN-ASSIGNED PERMISSIONS)
  // ==========================================================================
  const isMainAdmin = currentUserProfile?.role === "MAIN_ADMIN" && isMasterOwner;
  const canViewLandedCost = isMainAdmin || delegatedPermissions.landed_cost_view === true || Boolean(currentUserProfile?.perm_view_landed_cost);
  const canViewSellingPrice = isMainAdmin || delegatedPermissions.selling_price_view === true || Boolean(currentUserProfile?.perm_view_selling_price);
  const canViewPriceBook = canViewSellingPrice || delegatedPermissions.pricing_view === true;
  const canViewTasks = isMainAdmin || delegatedPermissions.tasks_view === true || delegatedPermissions.tasks_manage === true;
  const canBilling = isMainAdmin || delegatedPermissions.billing_manage === true || Boolean(currentUserProfile?.perm_billing);
  const canViewBilling = canBilling || delegatedPermissions.billing_view === true;
  // Applying and approving discounts are separate authorities; the invoice RPC enforces the threshold.
  const canApplyDiscount = isMainAdmin || delegatedPermissions.billing_discount_apply === true;
  const canManageDocuments = isMainAdmin || delegatedPermissions.documents_manage === true;
  const canViewDocuments = isMainAdmin || delegatedPermissions.documents_view === true || canManageDocuments;
  const canStockIn = isMainAdmin || delegatedPermissions.stock_in === true || Boolean(currentUserProfile?.perm_stock_in);
  const canHrmsRent = isMainAdmin || delegatedPermissions.hrms_view === true || delegatedPermissions.employees_view === true || Boolean(currentUserProfile?.perm_hrms_rent);
  const canManageBranches = isMainAdmin || delegatedPermissions.branches_manage === true || Boolean(currentUserProfile?.perm_manage_branches);
  const canManageUsers = isMainAdmin || delegatedPermissions.staff_manage === true || Boolean(currentUserProfile?.perm_manage_users);

  const visibleMenu = [
    { name: "Dashboard", icon: LayoutDashboard, allowed: true },
    { name: "Billing", icon: Receipt, allowed: canViewBilling },
    { name: "Inventory", icon: Boxes, allowed: true },
    { name: "Stock In", icon: Truck, allowed: canStockIn },
    { name: "Price Management", icon: Wallet, allowed: canViewPriceBook },
    { name: "Employees & HRMS", icon: Users, allowed: canHrmsRent || canViewTasks },
    { name: "Documents", icon: Package, allowed: canViewDocuments },
    { name: "Branches", icon: Store, allowed: canManageBranches },
    { name: "Admin & Permissions", icon: ShieldCheck, allowed: canManageUsers },
  ].filter((m) => m.allowed);

  const lowStockItems = inventory.filter(
    (item) => Number(item.current_stock) <= Number(item.min_stock_alert)
  );
  const totalUnsoldValue = inventory.reduce(
    (sum, item) => sum + Number(item.current_stock) * Number(item.sale_price),
    0
  );
  const totalSalesAed = transactions
    .filter((t) => t.txn_type === "OUT")
    .reduce((sum, t) => sum + Number(t.subtotal_aed || 0) + Number(t.vat_amount_aed || 0), 0);
  const totalVatCollected = transactions
    .filter((t) => t.txn_type === "OUT")
    .reduce((sum, t) => sum + Number(t.vat_amount_aed || 0), 0);
  const stockReceivedQty = transactions
    .filter((t) => t.txn_type === "IN")
    .reduce((sum, t) => sum + Number(t.quantity || 0), 0);
  const stockSoldQty = transactions
    .filter((t) => t.txn_type === "OUT")
    .reduce((sum, t) => sum + Number(t.quantity || 0), 0);
  const soldVsReceivedPercent = stockReceivedQty > 0
    ? (stockSoldQty / stockReceivedQty) * 100
    : 0;
  const totalAvailableQty = inventory.reduce(
    (sum, item) => sum + Number(item.current_stock || 0), 0
  );
  const totalExpensesAed = expenses.reduce(
    (sum, e) => sum + Number(e.amount),
    0
  );

  const currentStoreName =
    stores.find((s) => s.id === selectedStoreId)?.name ||
    "Ras Al Khaimah Main HQ";

  // Cart totals
  const cartGrossSubtotal = cart.reduce((s, c) => s + c.qty * c.unitPrice, 0);
  const requestedDiscount = Math.min(cartGrossSubtotal, Math.max(0, Number(billDiscount) || 0));
  const cartSubtotal = cartGrossSubtotal - requestedDiscount;
  const cartVat = Math.round(cartSubtotal * 0.05 * 100) / 100;
  const cartGrandTotal = cartSubtotal + cartVat;

  return (
    <main className="min-h-screen bg-slate-100 text-slate-900">
      <div className="flex min-h-screen">
        {/* SIDEBAR */}
        <aside
          className={`${
            mobileMenuOpen ? "fixed inset-y-0 left-0 z-50 flex" : "hidden"
          } w-64 flex-shrink-0 flex-col bg-slate-950 text-white lg:flex`}
        >
          <div className="border-b border-slate-800 px-6 py-6">
            <h1 className="text-xl font-bold tracking-wide">JULFAR</h1>
            <p className="mt-1 text-xs text-slate-400">
              BUILDING MATERIALS LLC
            </p>
          </div>

          <div className="px-4 py-5">
            <p className="mb-3 px-3 text-xs font-semibold uppercase tracking-widest text-slate-500">
              Authorized Modules
            </p>
            <nav className="space-y-1">
              {visibleMenu.map((item) => {
                const Icon = item.icon;
                const isActive = activeTab === item.name;
                return (
                  <button
                    key={item.name}
                    onClick={() => {
                      setActiveTab(item.name);
                      setMobileMenuOpen(false);
                    }}
                    className={`flex w-full items-center gap-3 rounded-lg px-3 py-3 text-left text-sm transition ${
                      isActive
                        ? "bg-blue-600 text-white"
                        : "text-slate-300 hover:bg-slate-800"
                    }`}
                  >
                    <Icon size={18} />
                    <span>{item.name}</span>
                  </button>
                );
              })}
            </nav>
          </div>

          <div className="mt-auto border-t border-slate-800 p-5">
            <p className="text-sm font-medium">
              {currentUserProfile?.full_name}
            </p>
            <p className="mt-0.5 text-xs text-blue-400">
              {currentUserProfile?.role}
            </p>
            <button
              onClick={handleLogout}
              className="mt-4 flex w-full items-center justify-center gap-2 rounded-lg border border-slate-700 px-3 py-2 text-xs text-slate-300 hover:bg-slate-800"
            >
              <LogOut size={14} /> Sign Out
            </button>
          </div>
        </aside>

        {/* MAIN CONTENT */}
        <div className="min-w-0 flex-1">
          <header className="flex items-center justify-between border-b border-slate-200 bg-white px-5 py-4 lg:px-8">
            <div className="flex items-center gap-3">
              <button
                onClick={() => setMobileMenuOpen(!mobileMenuOpen)}
                className="rounded-lg border border-slate-200 p-2 lg:hidden"
              >
                <Menu size={20} />
              </button>
              <div>
                <h2 className="text-xl font-bold">{activeTab}</h2>
                <p className="text-sm text-slate-500">{currentStoreName}</p>
              </div>
            </div>

            <div className="flex items-center gap-3">
              {/* Branch Switcher (Locked if admin assigned a specific branch to non-MAIN_ADMIN) */}
              <div className="flex items-center gap-2 rounded-lg border border-slate-200 bg-slate-50 px-3 py-2">
                <Store size={16} className="text-blue-600" />
                {isMasterOwner || currentUserProfile?.role === "MAIN_ADMIN" || currentUserProfile?.role === "SUB_ADMIN" || !currentUserProfile?.assigned_store_id ? (
                  <select
                    value={selectedStoreId}
                    onChange={(e) => setSelectedStoreId(e.target.value)}
                    className="bg-transparent text-sm font-medium focus:outline-none"
                  >
                    {stores.map((store) => (
                      <option key={store.id} value={store.id}>
                        {store.name}
                      </option>
                    ))}
                  </select>
                ) : (
                  <span className="text-sm font-medium">
                    {currentStoreName} (Assigned)
                  </span>
                )}
              </div>

              <button className="relative rounded-lg border border-slate-200 p-2">
                <Bell size={18} />
                {lowStockItems.length > 0 && (
                  <span className="absolute right-1 top-1 h-2 w-2 rounded-full bg-red-500" />
                )}
              </button>
            </div>
          </header>

          <div className="p-5 lg:p-8">
            {statusMessage && (
              <div className="mb-5 rounded-xl bg-blue-600 px-4 py-3 text-sm font-medium text-white shadow">
                {statusMessage}
              </div>
            )}
            {permissionEngineStatus === "missing" && !isMainAdmin && (
              <div role="alert" className="mb-5 rounded-xl border border-amber-300 bg-amber-50 px-4 py-3 text-sm text-amber-950">
                <p className="font-semibold">ERP database permission upgrade is not installed.</p>
                <p className="mt-1">Stock-in and billing are protected by database permissions. The staged Supabase migration must be tested and applied before delegated administrators or staff can use these operations. Do not bypass this check or write stock directly from the browser.</p>
              </div>
            )}
            {permissionEngineStatus === "denied" && !isMainAdmin && (
              <div role="alert" className="mb-5 rounded-xl border border-amber-300 bg-amber-50 px-4 py-3 text-sm text-amber-950">
                <p className="font-semibold">This account has no access to the selected branch.</p>
                <p className="mt-1">The Master Owner must grant this administrator access to the branch and the required modules. An unassigned branch does not mean access to every branch.</p>
              </div>
            )}
            {permissionEngineStatus === "ready" && !isMainAdmin && currentUserProfile && (
              (!delegatedPermissions.billing_manage && !currentUserProfile.perm_billing) ||
              (!delegatedPermissions.stock_in && !currentUserProfile.perm_stock_in)
            ) && (
              <div role="status" className="mb-5 rounded-xl border border-sky-200 bg-sky-50 px-4 py-3 text-sm text-sky-950">
                <p className="font-semibold">Branch access is active, but some operations are not enabled.</p>
                <p className="mt-1">Ask the Master Owner to enable the missing Billing or Stock In module for this account.</p>
              </div>
            )}

            {/* 1. DASHBOARD */}
            {activeTab === "Dashboard" && (
              <>
                <div className="mb-5 grid gap-5 sm:grid-cols-2 xl:grid-cols-4">
                  <div className="rounded-2xl border border-slate-200 bg-white p-5 shadow-sm">
                    <p className="text-sm text-slate-500">Available Stock (Total Units)</p>
                    <h3 className="mt-3 text-2xl font-bold">{totalAvailableQty.toLocaleString()}</h3>
                    <p className="mt-1 text-xs text-slate-500">Current selected branch</p>
                  </div>
                  <div className="rounded-2xl border border-slate-200 bg-white p-5 shadow-sm">
                    <p className="text-sm text-slate-500">Stock Received</p>
                    <h3 className="mt-3 text-2xl font-bold text-emerald-700">{stockReceivedQty.toLocaleString()}</h3>
                    <p className="mt-1 text-xs text-slate-500">From recorded stock-in transactions</p>
                  </div>
                  <div className="rounded-2xl border border-slate-200 bg-white p-5 shadow-sm">
                    <p className="text-sm text-slate-500">Stock Issued / Out</p>
                    <h3 className="mt-3 text-2xl font-bold text-blue-700">{stockSoldQty.toLocaleString()}</h3>
                    <p className="mt-1 text-xs text-slate-500">From recorded OUT transactions</p>
                  </div>
                  <div className="rounded-2xl border border-slate-200 bg-white p-5 shadow-sm">
                    <p className="text-sm text-slate-500">Sold vs Received</p>
                    <h3 className="mt-3 text-2xl font-bold">{soldVsReceivedPercent.toFixed(1)}%</h3>
                    <p className="mt-1 text-xs text-slate-500">OUT quantity ÷ received quantity; includes all recorded stock-out activity</p>
                  </div>
                </div>
                <div className="grid gap-5 sm:grid-cols-2 xl:grid-cols-4">
                  {canViewSellingPrice && (
                    <div className="rounded-2xl border border-slate-200 bg-white p-5 shadow-sm">
                      <div className="flex items-center justify-between">
                        <p className="text-sm text-slate-500">
                          Recorded OUT Value (Incl. VAT)
                        </p>
                        <Receipt className="text-blue-600" size={20} />
                      </div>
                      <h3 className="mt-4 text-2xl font-bold">
                        AED {totalSalesAed.toLocaleString()}
                      </h3>
                      <p className="mt-2 text-xs text-slate-500">
                        VAT on recorded OUT transactions: AED{" "}
                        {totalVatCollected.toFixed(2)}
                      </p>
                    </div>
                  )}

                  {canViewSellingPrice && (
                    <div className="rounded-2xl border border-slate-200 bg-white p-5 shadow-sm">
                      <div className="flex items-center justify-between">
                        <p className="text-sm text-slate-500">
                          Potential Sales Value
                        </p>
                        <Package className="text-indigo-600" size={20} />
                      </div>
                      <h3 className="mt-4 text-2xl font-bold">
                        AED {totalUnsoldValue.toLocaleString()}
                      </h3>
                      <p className="mt-2 text-xs text-slate-500">
                        {inventory.length} active materials
                      </p>
                    </div>
                  )}

                  <div className="rounded-2xl border border-slate-200 bg-white p-5 shadow-sm">
                    <div className="flex items-center justify-between">
                      <p className="text-sm text-slate-500">Stock Alerts</p>
                      <Boxes className="text-orange-600" size={20} />
                    </div>
                    <h3 className="mt-4 text-2xl font-bold">
                      {lowStockItems.length} Items
                    </h3>
                    <p className="mt-2 flex items-center gap-1 text-xs text-orange-600">
                      <ArrowDownRight size={14} />
                      Low stock items
                    </p>
                  </div>

                  {canHrmsRent && (
                    <div className="rounded-2xl border border-slate-200 bg-white p-5 shadow-sm">
                      <div className="flex items-center justify-between">
                        <p className="text-sm text-slate-500">
                          HRMS & Shop Expenses
                        </p>
                        <Wallet className="text-emerald-600" size={20} />
                      </div>
                      <h3 className="mt-4 text-2xl font-bold">
                        AED {totalExpensesAed.toLocaleString()}
                      </h3>
                      <p className="mt-2 text-xs text-slate-500">
                        Rent & staff salaries
                      </p>
                    </div>
                  )}
                </div>

                {/* INVENTORY TABLE ON DASHBOARD */}
                <div className="mt-8 overflow-hidden rounded-2xl border border-slate-200 bg-white shadow-sm">
                  <div className="border-b border-slate-200 px-5 py-4">
                    <h3 className="font-semibold">
                      Branch Stock ({currentStoreName})
                    </h3>
                  </div>
                  <div className="overflow-x-auto">
                    <table className="w-full text-left text-sm">
                      <thead className="bg-slate-50 text-xs uppercase text-slate-500">
                        <tr>
                          <th className="px-5 py-3">Item</th>
                          <th className="px-5 py-3">SKU</th>
                          <th className="px-5 py-3">Available</th>
                          {canViewSellingPrice && (
                            <th className="px-5 py-3">Selling Price</th>
                          )}
                          <th className="px-5 py-3">Status</th>
                        </tr>
                      </thead>
                      <tbody>
                        {inventory.map((item) => {
                          const isLow =
                            Number(item.current_stock) <=
                            Number(item.min_stock_alert);
                          return (
                            <tr
                              key={item.id}
                              className="border-t border-slate-100"
                            >
                              <td className="px-5 py-4 font-medium">
                                {item.item_name}
                                {item.description && <p className="mt-1 max-w-xs text-xs font-normal text-slate-500">{item.description}</p>}
                              </td>
                              <td className="px-5 py-4 text-slate-500">
                                {item.sku}
                              </td>
                              <td className="px-5 py-4">
                                {item.current_stock} {item.unit}
                              </td>
                              {canViewSellingPrice && (
                                <td className="px-5 py-4 font-medium">
                                  AED {Number(item.sale_price).toFixed(2)}
                                </td>
                              )}
                              <td className="px-5 py-4">
                                <span
                                  className={`rounded-full px-3 py-1 text-xs font-medium ${
                                    isLow
                                      ? "bg-orange-100 text-orange-700"
                                      : "bg-green-100 text-green-700"
                                  }`}
                                >
                                  {isLow ? "Low Stock" : "Available"}
                                </span>
                              </td>
                            </tr>
                          );
                        })}
                      </tbody>
                    </table>
                  </div>
                </div>
              </>
            )}

            {/* 2. UAE 5% VAT BILLING & TAX INVOICE */}
            {activeTab === "Billing" && canViewBilling && (
              <>
{canBilling && (
              <div className="grid gap-6 xl:grid-cols-12">
                {/* LEFT: ADD ITEMS TO INVOICE */}
                <div className="space-y-6 xl:col-span-5">
                  <div className="rounded-2xl border border-slate-200 bg-white p-6 shadow-sm">
                    <h3 className="text-lg font-bold">
                      Add Materials to UAE Tax Invoice
                    </h3>
                    <form
                      onSubmit={handleAddToBillCart}
                      className="mt-4 space-y-4"
                    >
                      <div>
                        <label className="block text-xs font-medium text-slate-600">
                          Select Material (Shows Available Stock)
                        </label>
                        <select
                          value={selectedBillItemId}
                          onChange={(e) => {
                            setSelectedBillItemId(e.target.value);
                            const found = inventory.find(
                              (i) => i.id === e.target.value
                            );
                            if (found)
                              setBillUnitPrice(String(found.sale_price));
                          }}
                          className="mt-1 w-full rounded-lg border border-slate-200 px-3 py-2 text-sm"
                        >
                          {inventory.map((item) => (
                            <option key={item.id} value={item.id}>
                              {item.item_name} — Available:{" "}
                              {item.current_stock} {item.unit} (AED{" "}
                              {item.sale_price})
                            </option>
                          ))}
                        </select>
                      </div>

                      <div className="grid grid-cols-2 gap-3">
                        <div>
                          <label className="block text-xs font-medium text-slate-600">
                            Units to Sell
                          </label>
                          <input
                            type="number"
                            min="1"
                            step="any"
                            required
                            value={billQty}
                            onChange={(e) => setBillQty(e.target.value)}
                            className="mt-1 w-full rounded-lg border border-slate-200 px-3 py-2 text-sm"
                          />
                        </div>
                        <div>
                          <label className="block text-xs font-medium text-slate-600">
                            Unit Selling Price (AED)
                          </label>
                          <input
                            type="number"
                            step="0.01"
                            required
                            value={billUnitPrice}
                            onChange={(e) => setBillUnitPrice(e.target.value)}
                            className="mt-1 w-full rounded-lg border border-slate-200 px-3 py-2 text-sm"
                          />
                        </div>
                      </div>

                      <button
                        type="submit"
                        className="flex w-full items-center justify-center gap-2 rounded-lg bg-slate-900 py-2.5 text-sm font-semibold text-white hover:bg-slate-800"
                      >
                        <Plus size={16} /> Add Line to Bill
                      </button>
                    </form>
                  </div>

                  {/* CUSTOMER & VAT SETTINGS */}
                  <div className="rounded-2xl border border-slate-200 bg-white p-6 shadow-sm">
                    <h3 className="font-bold">Customer & UAE VAT Details</h3>
                    <div className="mt-4 space-y-3">
                      <div>
                        <label className="block text-xs font-medium text-slate-600">
                          Customer / Company Name
                        </label>
                        <input
                          type="text"
                          value={customerName}
                          onChange={(e) => setCustomerName(e.target.value)}
                          placeholder="e.g., Al Hamra Construction LLC"
                          className="mt-1 w-full rounded-lg border border-slate-200 px-3 py-2 text-sm"
                        />
                      </div>

                      <div>
                        <label className="block text-xs font-medium text-slate-600">Customer Phone</label>
                        <input type="tel" value={customerPhone} onChange={(e) => setCustomerPhone(e.target.value)} placeholder="+971..." className="mt-1 w-full rounded-lg border border-slate-200 px-3 py-2 text-sm" />
                      </div>
                      <div>
                        <label className="block text-xs font-medium text-slate-600">Customer Email</label>
                        <input type="email" value={customerEmail} onChange={(e) => setCustomerEmail(e.target.value)} placeholder="accounts@customer.ae" className="mt-1 w-full rounded-lg border border-slate-200 px-3 py-2 text-sm" />
                      </div>
                      <div>
                        <label className="block text-xs font-medium text-slate-600">
                          Customer TRN (Tax Registration No. - Optional)
                        </label>
                        <input
                          type="text"
                          value={customerTrn}
                          onChange={(e) => setCustomerTrn(e.target.value)}
                          placeholder="100XXXXXXXXXXXX"
                          className="mt-1 w-full rounded-lg border border-slate-200 px-3 py-2 text-sm"
                        />
                      </div>

                      <p className="rounded-lg bg-blue-50 px-3 py-2 text-xs font-medium text-blue-800">UAE standard VAT is applied at 5% by the secure invoice function.</p>
                    </div>
                  </div>
                </div>

                {/* RIGHT: LIVE UAE TAX INVOICE PREVIEW */}
                <div className="space-y-6 xl:col-span-7">
                  <div className="rounded-2xl border border-slate-200 bg-white p-6 shadow-sm">
                    <div className="flex items-center justify-between border-b border-slate-200 pb-4">
                      <div>
                        <h3 className="text-lg font-bold">
                          TAX INVOICE (UAE VAT)
                        </h3>
                        <p className="text-xs text-slate-500">
                          {currentStoreName}
                        </p>
                      </div>
                      <span className="rounded-full bg-blue-100 px-3 py-1 text-xs font-bold text-blue-700">
                        AED Currency
                      </span>
                    </div>

                    <div className="mt-4 overflow-x-auto">
                      <table className="w-full text-left text-sm">
                        <thead className="bg-slate-50 text-xs uppercase text-slate-500">
                          <tr>
                            <th className="px-3 py-2">Material</th>
                            <th className="px-3 py-2">Avail.</th>
                            <th className="px-3 py-2">Sell Qty</th>
                            <th className="px-3 py-2">Rate</th>
                            <th className="px-3 py-2">VAT (5%)</th>
                            <th className="px-3 py-2">Total</th>
                            <th className="px-3 py-2"></th>
                          </tr>
                        </thead>
                        <tbody className="divide-y divide-slate-100">
                          {cart.map((line) => {
                            const lineSub = line.qty * line.unitPrice;
                            const lineVat = lineSub * 0.05;
                            return (
                              <tr key={line.item.id}>
                                <td className="px-3 py-3 font-medium">
                                  {line.item.item_name}
                                  {line.item.description && <p className="mt-1 text-xs font-normal text-slate-500">{line.item.description}</p>}
                                </td>
                                <td className="px-3 py-3 text-xs text-slate-500">
                                  {line.item.current_stock} {line.item.unit}
                                </td>
                                <td className="px-3 py-3 font-semibold">
                                  {line.qty} {line.item.unit}
                                </td>
                                <td className="px-3 py-3">
                                  AED {line.unitPrice.toFixed(2)}
                                </td>
                                <td className="px-3 py-3 text-slate-500">
                                  AED {lineVat.toFixed(2)}
                                </td>
                                <td className="px-3 py-3 font-bold">
                                  AED {(lineSub + lineVat).toFixed(2)}
                                </td>
                                <td className="px-3 py-3">
                                  <button
                                    onClick={() => removeFromCart(line.item.id)}
                                    className="text-red-500 hover:text-red-700"
                                  >
                                    <Trash2 size={15} />
                                  </button>
                                </td>
                              </tr>
                            );
                          })}
                          {cart.length === 0 && (
                            <tr>
                              <td
                                colSpan={7}
                                className="py-8 text-center text-xs text-slate-400"
                              >
                                No items in current bill yet. Add materials from
                                the left panel.
                              </td>
                            </tr>
                          )}
                        </tbody>
                      </table>
                    </div>

                    {/* UAE VAT BREAKDOWN */}
                    <div className="mt-6 border-t border-slate-200 pt-4 text-sm">
                      <div className="ml-auto max-w-xs space-y-2">
                        <div className="flex justify-between text-slate-600">
                          <span>Taxable Subtotal (Excl. VAT):</span>
                          <span>AED {cartSubtotal.toFixed(2)}</span>
                        </div>
                        <div className="mb-3 space-y-2 rounded-lg border border-slate-200 p-3">
                          {canApplyDiscount ? <label className="block text-xs font-semibold text-slate-600">Invoice discount (AED)
                            <input type="number" min="0" max={cartGrossSubtotal} step="0.01" value={billDiscount} onChange={(e) => setBillDiscount(e.target.value)} className="mt-1 w-full rounded-lg border border-slate-200 px-3 py-2 text-sm" />
                          </label> : <p className="text-xs text-slate-500">Discount entry requires separate apply and approval permissions.</p>}
                          {requestedDiscount > 0 && <label className="block text-xs font-semibold text-slate-600">Discount reason (required)
                            <input value={billDiscountReason} onChange={(e) => setBillDiscountReason(e.target.value)} placeholder="Reason and customer approval reference" className="mt-1 w-full rounded-lg border border-slate-200 px-3 py-2 text-sm" />
                          </label>}
                          <p className="text-xs text-slate-500">Discount approval is enforced by the database. Final taxable amount and VAT are recalculated by the invoice function.</p>
                        </div>
                        <div className="flex justify-between text-slate-600"><span>Gross subtotal:</span><span>AED {cartGrossSubtotal.toFixed(2)}</span></div>
                        <div className="flex justify-between text-slate-600"><span>Discount:</span><span>- AED {requestedDiscount.toFixed(2)}</span></div>
                        <div className="flex justify-between text-slate-600"><span>Net taxable subtotal:</span><span>AED {cartSubtotal.toFixed(2)}</span></div>
                        <div className="flex justify-between text-slate-600">
                          <span>UAE VAT (5%):</span>
                          <span>AED {cartVat.toFixed(2)}</span>
                        </div>
                        <div className="flex justify-between border-t border-slate-200 pt-2 text-base font-bold text-slate-900">
                          <span>Grand Total (Incl. VAT):</span>
                          <span className="text-blue-600">
                            AED {cartGrandTotal.toFixed(2)}
                          </span>
                        </div>
                      </div>

                      <button
                        onClick={handleFinalizeInvoice}
                        disabled={cart.length === 0 || invoiceSaving}
                        className="mt-5 w-full rounded-xl bg-blue-600 py-3 text-sm font-bold text-white hover:bg-blue-500 disabled:opacity-40"
                      >
                        {invoiceSaving ? "Creating Invoice..." : "Generate UAE Tax Invoice & Deduct Stock"}
                      </button>
                    </div>
                  </div>

                  {/* PRINTABLE RECEIPT CARD AFTER GENERATING */}
                  {lastInvoice && (
                    <div className="rounded-2xl border-2 border-blue-600 bg-white p-6 shadow-md">
                      <div className="flex items-center justify-between">
                        <div>
                          <span className="rounded bg-green-100 px-2 py-0.5 text-xs font-bold text-green-700">
                            TAX INVOICE
                          </span>
                          <h4 className="mt-1 text-lg font-bold">
                            {lastInvoice.invoiceNo}
                          </h4>
                          <p className="text-xs text-slate-500">
                            {lastInvoice.storeName} · {lastInvoice.date}
                          </p>
                          <p className="mt-1 text-xs">
                            Customer: <strong>{lastInvoice.customerName}</strong>{" "}
                            | TRN: {lastInvoice.customerTrn}
                          </p>
                        </div>
                        <button
                          onClick={() => window.print()}
                          className="flex items-center gap-1 rounded-lg bg-slate-900 px-3 py-2 text-xs font-semibold text-white"
                        >
                          <Printer size={14} /> Print Bill
                        </button>
                      </div>

                      <div className="mt-4 border-t border-slate-200 pt-3 text-xs">
                        {lastInvoice.items.map((it) => (
                          <div
                            key={it.item.id}
                            className="flex justify-between py-1"
                          >
                            <span>
                              {it.item.item_name} ({it.qty} {it.item.unit} × AED{" "}
                              {it.unitPrice.toFixed(2)})
                              {it.item.description && <p className="mt-1 text-xs text-slate-500">{it.item.description}</p>}
                            </span>
                            <span className="font-semibold">
                              AED {(it.qty * it.unitPrice).toFixed(2)}
                            </span>
                          </div>
                        ))}
                        <div className="mt-2 border-t border-slate-100 pt-2 text-right">
                          <p>Net subtotal: AED {lastInvoice.subtotal.toFixed(2)}</p>
                          {lastInvoice.discount > 0 && <p>Discount: - AED {lastInvoice.discount.toFixed(2)} · {lastInvoice.discountReason}</p>}
                          <p>VAT (5%): AED {lastInvoice.vat.toFixed(2)}</p>
                          <p className="text-sm font-bold text-blue-600">
                            Total Paid: AED {lastInvoice.grandTotal.toFixed(2)}
                          </p>
                        </div>
                      </div>
                    </div>
                  )}
                </div>
              </div>
              )}
              {!canBilling && <p className="rounded-xl border border-slate-200 bg-white p-4 text-sm text-slate-600">You have read-only billing access. Invoice creation and payment collection require billing management permission.</p>}
              <BillingPaymentsWorkspace storeId={selectedStoreId} canManage={canBilling} />
              </>
            )}

            {activeTab === "Price Management" && canViewPriceBook && (
              <PricingWorkspace
                storeId={selectedStoreId}
              />
            )}

            {/* 3. INVENTORY (RESPECTS PURCHASE & SELLING PRICE VISIBILITY) */}
            {activeTab === "Inventory" && (
              <div className="overflow-hidden rounded-2xl border border-slate-200 bg-white shadow-sm">
                <div className="flex items-center justify-between border-b border-slate-200 px-6 py-4">
                  <div>
                    <h3 className="text-lg font-bold">
                      Inventory ({currentStoreName})
                    </h3>
                    {canViewSellingPrice && (
                      <p className="text-xs text-slate-500">
                        Unsold Stock Value:{" "}
                        <strong>AED {totalUnsoldValue.toLocaleString()}</strong>
                      </p>
                    )}
                  </div>
                  {canStockIn && (
                    <button
                      onClick={() => setActiveTab("Stock In")}
                      className="flex items-center gap-1 rounded-lg bg-blue-600 px-3 py-2 text-xs font-semibold text-white"
                    >
                      <Plus size={14} /> Add / Restock
                    </button>
                  )}
                </div>

                <div className="overflow-x-auto">
                  <table className="w-full text-left text-sm">
                    <thead className="bg-slate-50 text-xs uppercase text-slate-500">
                      <tr>
                        <th className="px-4 py-3">SKU</th>
                        <th className="px-4 py-3">Material</th>
                        <th className="px-4 py-3">Available Stock</th>
                        {canViewLandedCost && (
                          <>
                            <th className="px-4 py-3">Purchase Cost</th>
                            <th className="px-4 py-3">Transp. + Labor</th>
                            <th className="px-4 py-3">Landed Cost</th>
                          </>
                        )}
                        {canViewSellingPrice && (
                          <>
                            <th className="px-4 py-3">Selling Price</th>
                            <th className="px-4 py-3">Unsold Value</th>
                          </>
                        )}
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-slate-100">
                      {inventory.map((item) => {
                        const landed =
                          Number(item.base_cost) +
                          Number(item.transport_cost) +
                          Number(item.labor_cost);
                        const unsold =
                          Number(item.current_stock) * Number(item.sale_price);
                        return (
                          <tr key={item.id}>
                            <td className="px-4 py-3.5 text-slate-500">
                              {item.sku}
                            </td>
                            <td className="px-4 py-3.5 font-medium">
                              {item.item_name}
                              {item.description && <p className="mt-1 max-w-xs text-xs font-normal text-slate-500">{item.description}</p>}
                            </td>
                            <td className="px-4 py-3.5 font-semibold">
                              {item.current_stock} {item.unit}
                            </td>
                            {canViewLandedCost && (
                              <>
                                <td className="px-4 py-3.5">
                                  AED {Number(item.base_cost).toFixed(2)}
                                </td>
                                <td className="px-4 py-3.5">
                                  AED{" "}
                                  {(
                                    Number(item.transport_cost) +
                                    Number(item.labor_cost)
                                  ).toFixed(2)}
                                </td>
                                <td className="px-4 py-3.5 font-medium text-amber-700">
                                  AED {landed.toFixed(2)}
                                </td>
                              </>
                            )}
                            {canViewSellingPrice && (
                              <>
                                <td className="px-4 py-3.5 font-medium text-blue-600">
                                  AED {Number(item.sale_price).toFixed(2)}
                                </td>
                                <td className="px-4 py-3.5 font-bold">
                                  AED {unsold.toLocaleString()}
                                </td>
                              </>
                            )}
                          </tr>
                        );
                      })}
                    </tbody>
                  </table>
                </div>
              </div>
            )}

            {/* 4. STOCK IN */}
            {activeTab === "Stock In" && canStockIn && (
              <div className="mx-auto max-w-2xl rounded-2xl border border-slate-200 bg-white p-6 shadow-sm">
                <h3 className="text-lg font-bold">
                  Stock In & Purchase Entry ({currentStoreName})
                </h3>
                <div className="mt-4 flex gap-2">
                  <button
                    type="button"
                    onClick={() => setStockMode("EXISTING")}
                    className={`rounded-lg px-4 py-2 text-xs font-semibold ${
                      stockMode === "EXISTING"
                        ? "bg-slate-900 text-white"
                        : "bg-slate-100 text-slate-600"
                    }`}
                  >
                    Restock Existing Item
                  </button>
                  <button
                    type="button"
                    onClick={() => setStockMode("NEW")}
                    className={`rounded-lg px-4 py-2 text-xs font-semibold ${
                      stockMode === "NEW"
                        ? "bg-slate-900 text-white"
                        : "bg-slate-100 text-slate-600"
                    }`}
                  >
                    Add New Material
                  </button>
                </div>

                <form onSubmit={handleStockIn} className="mt-5 space-y-4">
                  {stockMode === "EXISTING" ? (
                    <div>
                      <label className="block text-xs font-medium text-slate-600">
                        Select Material
                      </label>
                      <select
                        value={selectedItemId}
                        onChange={(e) => {
                          setSelectedItemId(e.target.value);
                          const selected = inventory.find((item) => item.id === e.target.value);
                          if (selected && (isMasterOwner || delegatedPermissions.pricing_manage === true)) setSalePrice(String(selected.sale_price));
                        }}
                        className="mt-1 w-full rounded-lg border border-slate-200 px-3 py-2 text-sm"
                      >
                        {inventory.map((item) => (
                          <option key={item.id} value={item.id}>
                            {item.item_name} ({item.sku}) - Current:{" "}
                            {item.current_stock} {item.unit}
                          </option>
                        ))}
                      </select>
                    </div>
                  ) : (
                    <div className="grid gap-3 sm:grid-cols-3">
                      <div>
                        <label className="block text-xs font-medium text-slate-600">
                          SKU Code
                        </label>
                        <input
                          type="text"
                          required
                          value={newSku}
                          onChange={(e) => setNewSku(e.target.value)}
                          placeholder="BLK-001"
                          className="mt-1 w-full rounded-lg border border-slate-200 px-3 py-2 text-sm"
                        />
                      </div>
                      <div className="sm:col-span-2">
                        <label className="block text-xs font-medium text-slate-600">
                          Material Name
                        </label>
                        <input
                          type="text"
                          required
                          value={newItemName}
                          onChange={(e) => setNewItemName(e.target.value)}
                          placeholder="Concrete Hollow Block 8-inch"
                          className="mt-1 w-full rounded-lg border border-slate-200 px-3 py-2 text-sm"
                        />
                      </div>
                      <div>
                        <label className="block text-xs font-medium text-slate-600">
                          Unit
                        </label>
                        <input
                          type="text"
                          required
                          value={newUnit}
                          onChange={(e) => setNewUnit(e.target.value)}
                          className="mt-1 w-full rounded-lg border border-slate-200 px-3 py-2 text-sm"
                        />
                      </div>
                      <div>
                        <label className="block text-xs font-medium text-slate-600">
                          Low Stock Alert
                        </label>
                        <input
                          type="number"
                          value={minAlertQty}
                          onChange={(e) => setMinAlertQty(e.target.value)}
                          className="mt-1 w-full rounded-lg border border-slate-200 px-3 py-2 text-sm"
                        />
                      </div>
                    </div>
                  )}

                  {stockMode === "NEW" && (
                    <div>
                      <label className="block text-xs font-medium text-slate-600">Product Description</label>
                      <textarea
                        value={newItemDescription}
                        onChange={(e) => setNewItemDescription(e.target.value)}
                        maxLength={500}
                        rows={2}
                        placeholder="Material grade, size, brand, specification or other useful details"
                        className="mt-1 w-full rounded-lg border border-slate-200 px-3 py-2 text-sm"
                      />
                    </div>
                  )}

                  <div className="grid gap-3 sm:grid-cols-2">
                    <div>
                      <label className="block text-xs font-medium text-slate-600">
                        Quantity Received
                      </label>
                      <input
                        type="number"
                        min="1"
                        step="any"
                        required
                        value={stockQty}
                        onChange={(e) => setStockQty(e.target.value)}
                        className="mt-1 w-full rounded-lg border border-slate-200 px-3 py-2 text-sm"
                      />
                    </div>
                    <div>
                      <label className="block text-xs font-medium text-slate-600">
                        Supplier Name
                      </label>
                      <input
                        type="text"
                        value={supplierName}
                        onChange={(e) => setSupplierName(e.target.value)}
                        className="mt-1 w-full rounded-lg border border-slate-200 px-3 py-2 text-sm"
                      />
                    </div>
                  </div>

                  <div className="grid gap-3 sm:grid-cols-4">
                    <div>
                      <label className="block text-xs font-medium text-slate-600">
                        Purchase Cost
                      </label>
                      <input
                        type="number"
                        step="0.01"
                        required
                        value={baseCost}
                        onChange={(e) => setBaseCost(e.target.value)}
                        className="mt-1 w-full rounded-lg border border-slate-200 px-3 py-2 text-sm"
                      />
                    </div>
                    <div>
                      <label className="block text-xs font-medium text-slate-600">
                        Transport
                      </label>
                      <input
                        type="number"
                        step="0.01"
                        value={transportCost}
                        onChange={(e) => setTransportCost(e.target.value)}
                        className="mt-1 w-full rounded-lg border border-slate-200 px-3 py-2 text-sm"
                      />
                    </div>
                    <div>
                      <label className="block text-xs font-medium text-slate-600">
                        Labor
                      </label>
                      <input
                        type="number"
                        step="0.01"
                        value={laborCost}
                        onChange={(e) => setLaborCost(e.target.value)}
                        className="mt-1 w-full rounded-lg border border-slate-200 px-3 py-2 text-sm"
                      />
                    </div>
                    <div>
                      <label className="block text-xs font-medium text-slate-600">
                        Selling Price
                      </label>
                      <input
                        type="number"
                        step="0.01"
                        required
                        value={salePrice}
                        disabled={!isMasterOwner && delegatedPermissions.pricing_manage !== true}
                        onChange={(e) => setSalePrice(e.target.value)}
                        placeholder={!isMasterOwner && delegatedPermissions.pricing_manage !== true ? "Price managed by authorized admin" : "Selling price"}
                        className="mt-1 w-full rounded-lg border border-slate-200 px-3 py-2 text-sm disabled:bg-slate-100 disabled:text-slate-500"
                      />
                    </div>
                  </div>

                  <button
                    type="submit"
                    disabled={stockInSaving}
                    className="w-full rounded-lg bg-blue-600 py-2.5 text-sm font-semibold text-white hover:bg-blue-500 disabled:cursor-not-allowed disabled:opacity-60"
                  >
                    {stockInSaving ? "Recording stock…" : "Save Stock In Entry"}
                  </button>
                </form>
              </div>
            )}

            {/* 5. EMPLOYEES & HRMS */}
            {activeTab === "Employees & HRMS" && (canHrmsRent || canViewTasks) && (
              <>
              <div className="grid gap-6 lg:grid-cols-3">
                <div className="rounded-2xl border border-slate-200 bg-white p-6 shadow-sm">
                  <h3 className="text-lg font-bold">
                    Log Salary, Rent & Expenses
                  </h3>
                  <form onSubmit={handleAddExpense} className="mt-4 space-y-4">
                    <div>
                      <label className="block text-xs font-medium text-slate-600">
                        Category
                      </label>
                      <select
                        value={expCategory}
                        onChange={(e) => setExpCategory(e.target.value as any)}
                        className="mt-1 w-full rounded-lg border border-slate-200 px-3 py-2 text-sm"
                      >
                        <option value="STAFF_SALARY">Staff Salary</option>
                        <option value="SHOP_RENT">Monthly Shop Rent</option>
                        <option value="UTILITIES">Utilities / Electricity / Water</option>
                        <option value="OTHER">Transport / Other Operational Cost</option>
                      </select>
                    </div>
                    <div>
                      <label className="block text-xs font-medium text-slate-600">
                        Title / Description
                      </label>
                      <input
                        type="text"
                        required
                        value={expTitle}
                        onChange={(e) => setExpTitle(e.target.value)}
                        className="mt-1 w-full rounded-lg border border-slate-200 px-3 py-2 text-sm"
                      />
                    </div>
                    <div>
                      <label className="block text-xs font-medium text-slate-600">
                        Staff Name (Optional)
                      </label>
                      <input
                        type="text"
                        value={expStaffName}
                        onChange={(e) => setExpStaffName(e.target.value)}
                        className="mt-1 w-full rounded-lg border border-slate-200 px-3 py-2 text-sm"
                      />
                    </div>
                    <div className="grid grid-cols-2 gap-3">
                      <div>
                        <label className="block text-xs font-medium text-slate-600">
                          Amount (AED)
                        </label>
                        <input
                          type="number"
                          step="0.01"
                          required
                          value={expAmount}
                          onChange={(e) => setExpAmount(e.target.value)}
                          className="mt-1 w-full rounded-lg border border-slate-200 px-3 py-2 text-sm"
                        />
                      </div>
                      <div>
                        <label className="block text-xs font-medium text-slate-600">
                          Date
                        </label>
                        <input
                          type="date"
                          required
                          value={expDate}
                          onChange={(e) => setExpDate(e.target.value)}
                          className="mt-1 w-full rounded-lg border border-slate-200 px-3 py-2 text-sm"
                        />
                      </div>
                    </div>
                    <button
                      type="submit"
                      className="w-full rounded-lg bg-slate-900 py-2.5 text-sm font-semibold text-white"
                    >
                      Save Expense
                    </button>
                  </form>
                </div>

                <div className="overflow-hidden rounded-2xl border border-slate-200 bg-white shadow-sm lg:col-span-2">
                  <div className="border-b border-slate-200 px-5 py-4">
                    <h3 className="font-semibold">
                      Expenses & Payroll ({currentStoreName})
                    </h3>
                  </div>
                  <div className="overflow-x-auto">
                    <table className="w-full text-left text-sm">
                      <thead className="bg-slate-50 text-xs uppercase text-slate-500">
                        <tr>
                          <th className="px-5 py-3">Date</th>
                          <th className="px-5 py-3">Category</th>
                          <th className="px-5 py-3">Title</th>
                          <th className="px-5 py-3">Staff</th>
                          <th className="px-5 py-3">Amount (AED)</th>
                        </tr>
                      </thead>
                      <tbody className="divide-y divide-slate-100">
                        {expenses.map((exp) => (
                          <tr key={exp.id}>
                            <td className="px-5 py-3.5 text-xs text-slate-500">
                              {exp.expense_month}
                            </td>
                            <td className="px-5 py-3.5">{exp.category}</td>
                            <td className="px-5 py-3.5 font-medium">
                              {exp.title}
                            </td>
                            <td className="px-5 py-3.5 text-slate-500">
                              {exp.staff_name || "—"}
                            </td>
                            <td className="px-5 py-3.5 font-bold text-red-600">
                              AED {Number(exp.amount).toFixed(2)}
                            </td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                </div>
              </div>
                <div className="mt-6 rounded-2xl border border-slate-200 bg-white p-6 shadow-sm">
                  <OperationsWorkspace storeId={selectedStoreId} profileId={session.user.id} />
                </div>
              </>
            )}

            {activeTab === "Documents" && canViewDocuments && (
              <DriveDocumentsWorkspace storeId={selectedStoreId} profileId={session.user.id} />
            )}

            {/* 6. BRANCHES */}
            {activeTab === "Branches" && canManageBranches && (
              <div className="grid gap-6 md:grid-cols-2">
                <div className="rounded-2xl border border-slate-200 bg-white p-6 shadow-sm">
                  <h3 className="text-lg font-bold">UAE Branches</h3>
                  <div className="mt-4 space-y-3">
                    {stores.map((store) => (
                      <div
                        key={store.id}
                        className="flex items-center justify-between rounded-xl border border-slate-100 bg-slate-50 p-4"
                      >
                        <div>
                          <p className="font-semibold">{store.name}</p>
                          <p className="text-xs text-slate-500">
                            {store.location} · {store.currency}
                          </p>
                        </div>
                        {store.is_hq && (
                          <span className="rounded-full bg-blue-100 px-3 py-1 text-xs font-medium text-blue-700">
                            Main HQ
                          </span>
                        )}
                      </div>
                    ))}
                  </div>
                </div>

                <div className="rounded-2xl border border-slate-200 bg-white p-6 shadow-sm">
                  <h3 className="text-lg font-bold">Add New Branch</h3>
                  <form onSubmit={handleAddBranch} className="mt-4 space-y-4">
                    <div>
                      <label className="block text-xs font-medium text-slate-500">
                        Branch Name
                      </label>
                      <input
                        type="text"
                        required
                        value={newBranchName}
                        onChange={(e) => setNewBranchName(e.target.value)}
                        className="mt-1 w-full rounded-lg border border-slate-200 px-3 py-2 text-sm"
                      />
                    </div>
                    <div>
                      <label className="block text-xs font-medium text-slate-500">
                        Location
                      </label>
                      <input
                        type="text"
                        value={newBranchLocation}
                        onChange={(e) => setNewBranchLocation(e.target.value)}
                        className="mt-1 w-full rounded-lg border border-slate-200 px-3 py-2 text-sm"
                      />
                    </div>
                    <button
                      type="submit"
                      className="flex items-center gap-2 rounded-lg bg-slate-900 px-4 py-2.5 text-sm font-medium text-white"
                    >
                      <Plus size={16} /> Create Branch
                    </button>
                  </form>
                </div>
              </div>
            )}

            {/* 7. ADMIN & PERMISSIONS (SHARED ADMIN POWER + FIELD VISIBILITY) */}
            {activeTab === "Admin & Permissions" && canManageUsers && (
              <div className="rounded-2xl border border-slate-200 bg-white p-6 shadow-sm">
                <h3 className="text-lg font-bold">
                  Admin Control: Verification, Branch Lock, Price Visibility &
                  Shared Admin Power
                </h3>
                <p className="mt-1 text-xs text-slate-500">
                  Unverified users only see stock quantities. Once verified,
                  choose which branch they can view and toggle whether they can
                  see Purchase Price, Selling Price, Billing, Stores, or share
                  Admin Power.
                </p>

                <div className="mt-6 overflow-x-auto">
                  <table className="w-full text-left text-xs">
                    <thead className="bg-slate-50 uppercase text-slate-500">
                      <tr>
                        <th className="px-3 py-3">User</th>
                        <th className="px-3 py-3">Status</th>
                        <th className="px-3 py-3">Role</th>
                        <th className="px-3 py-3">Branch Access</th>
                        <th className="px-2 py-3 text-center">Purchase Cost</th>
                        <th className="px-2 py-3 text-center">Selling Price</th>
                        <th className="px-2 py-3 text-center">Billing</th>
                        <th className="px-2 py-3 text-center">Stock In</th>
                        <th className="px-2 py-3 text-center">HRMS/Rent</th>
                        <th className="px-2 py-3 text-center">Stores</th>
                        <th className="px-2 py-3 text-center">Module Grant</th>
                        <th className="px-2 py-3 text-center">Branch Grant</th>
                        <th className="px-2 py-3 text-center">
                          Share Admin
                        </th>
                        <th className="px-2 py-3 text-center">Revoke Admin</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-slate-100">
                      {profiles.map((user) => (
                        <tr key={user.id}>
                          <td className="px-3 py-4">
                            <p className="font-bold">{user.full_name}</p>
                            <p className="text-slate-500">{user.email}</p>
                          </td>

                          <td className="px-3 py-4">
                            <button
                              disabled={!isMasterOwner || user.id === currentUserProfile?.id}
                              onClick={() =>
                                updateUserProfile(user.id, {
                                  is_verified: !user.is_verified,
                                })
                              }
                              className={`flex items-center gap-1 rounded-full px-2.5 py-1 font-semibold disabled:opacity-40 ${
                                user.is_verified
                                  ? "bg-green-100 text-green-700"
                                  : "bg-amber-100 text-amber-700"
                              }`}
                            >
                              {user.is_verified ? (
                                <>
                                  <CheckCircle2 size={13} /> Verified
                                </>
                              ) : (
                                <>
                                  <XCircle size={13} /> Pending
                                </>
                              )}
                            </button>
                          </td>

                          <td className="px-3 py-4">
                            <select
                              disabled={!isMasterOwner || user.id === currentUserProfile?.id}
                              title={isMasterOwner ? "Only the Master Owner may change roles" : "Only the Master Owner may change roles"}
                              value={user.role}
                              onChange={(e) =>
                                updateUserProfile(user.id, {
                                  role: e.target.value as any,
                                })
                              }
                              className="rounded border border-slate-200 bg-white px-2 py-1 font-medium"
                            >
                                                            <option value="MAIN_ADMIN">MAIN_ADMIN</option>
                              <option value="SUB_ADMIN">SUB_ADMIN</option>
                              <option value="STORE_MANAGER">STORE_MANAGER</option>
                              <option value="PERSONNEL_MANAGER">PERSONNEL_MANAGER</option>
                              <option value="STORE_LEAD">STORE_LEAD</option>
                              <option value="SALES_MANAGER">SALES_MANAGER</option>
                              <option value="SALES_LEAD">SALES_LEAD</option>
                              <option value="SALES_EXECUTIVE">SALES_EXECUTIVE</option>
                              <option value="BILLING_EXECUTIVE">BILLING_EXECUTIVE</option>
                              <option value="PURCHASING_MANAGER">PURCHASING_MANAGER</option>
                              <option value="STOCK_CONTROLLER">STOCK_CONTROLLER</option>
                              <option value="ACCOUNTANT">ACCOUNTANT</option>
                              <option value="STAFF">STAFF</option></select>
                          </td>

                          <td className="px-3 py-4">
                            <select
                              disabled={user.id === currentUserProfile?.id || (!isMasterOwner && user.role === "MAIN_ADMIN")}
                              title={user.role === "MAIN_ADMIN" ? "Additional Main Admins receive explicit branch grants below" : "A Sub Admin or Staff account needs one assigned branch"}
                              value={user.assigned_store_id || ""}
                              onChange={(e) =>
                                updateUserProfile(user.id, {
                                  assigned_store_id: e.target.value || null,
                                })
                              }
                              className="rounded border border-slate-200 bg-white px-2 py-1"
                            >
                              <option value="">{user.role === "MAIN_ADMIN" ? "Use explicit branch grants" : "Unassigned — no branch access"}</option>
                              {stores.map((s) => (
                                <option key={s.id} value={s.id}>
                                  {s.name}
                                </option>
                              ))}
                            </select>
                          </td>

                          {(
                            [
                              "perm_view_landed_cost",
                              "perm_view_selling_price",
                              "perm_billing",
                              "perm_stock_in",
                              "perm_hrms_rent",
                              "perm_manage_branches",
                              "perm_manage_users",
                            ] as const
                          ).map((permKey) => (
                            <td key={permKey} className="px-2 py-4 text-center">
                              <input
                                type="checkbox"
                                disabled={(!isMasterOwner && user.role === "MAIN_ADMIN") || user.id === currentUserProfile?.id}
                                checked={Boolean(user[permKey])}
                                onChange={(e) =>
                                  updateUserProfile(user.id, {
                                    [permKey]: e.target.checked,
                                  })
                                }
                                className="h-4 w-4 rounded border-slate-300 text-blue-600 disabled:opacity-40"
                              />
                            </td>
                          ))}
                          <td className="px-2 py-3">
                            {isMasterOwner && user.id !== currentUserProfile?.id ? (
                              <div className="flex min-w-52 flex-col gap-1">
                                <select value={adminGrantPermissions[user.id] || "billing_manage"} onChange={(e) => setAdminGrantPermissions((current) => ({ ...current, [user.id]: e.target.value }))} className="rounded border px-2 py-1 text-xs">
                                  <option value="dashboard_view">Dashboard</option>
                                  <option value="billing_view">Billing view</option>
                                  <option value="billing_manage">Billing manage</option>
                                  <option value="billing_discount_apply">Discount apply</option>
                                  <option value="billing_discount_approve">Discount approve</option>
                                  <option value="stock_in">Stock in</option>
                                  <option value="stock_out">Stock out</option>
                                  <option value="inventory_view">Inventory view</option>
                                  <option value="inventory_manage">Inventory manage</option>
                                  <option value="landed_cost_view">Landed cost view</option>
                                  <option value="selling_price_view">Selling price view</option>
                                  <option value="pricing_view">Price book view</option>
                                  <option value="pricing_manage">Price manage</option>
                                  <option value="pricing_policy_manage">Minimum price policy</option>
                                  <option value="purchasing_view">Purchasing view</option>
                                  <option value="purchasing_manage">Purchasing manage</option>
                                  <option value="employees_view">Employees view</option>
                                  <option value="employees_manage">Employees manage</option>
                                  <option value="attendance_view">Attendance view</option>
                                  <option value="attendance_manage">Attendance manage</option>
                                  <option value="leave_view">Leave view</option>
                                  <option value="leave_request">Leave request</option>
                                  <option value="leave_approve">Leave approve</option>
                                  <option value="shifts_view">Shifts view</option>
                                  <option value="shifts_manage">Shifts manage</option>
                                  <option value="tasks_view">Tasks view</option>
                                  <option value="tasks_manage">Tasks manage</option>
                                  <option value="expenses_manage">Expenses manage</option>
                                  <option value="documents_view">Documents view</option>
                                  <option value="documents_manage">Documents manage</option>
                                  <option value="branches_view">Branches view</option>
                                  <option value="branches_manage">Branches manage</option>
                                  <option value="staff_manage">Staff manage</option>
                                  <option value="audit_logs_view">Audit logs</option>
                                </select>
                                <div className="flex gap-1">
                                  <button onClick={() => void grantAdminPermission(user.id,adminGrantPermissions[user.id] || "billing_manage",true)} className="rounded bg-blue-600 px-2 py-1 text-xs text-white">Grant</button>
                                  <button onClick={() => void grantAdminPermission(user.id,adminGrantPermissions[user.id] || "billing_manage",false)} className="rounded border px-2 py-1 text-xs">Revoke</button>
                                </div>
                              </div>
                            ) : "—"}
                          </td>
                          <td className="px-2 py-3">
                            {isMasterOwner && user.id !== currentUserProfile?.id ? (
                              <div className="flex min-w-52 flex-col gap-2">
                                <label className="flex items-center gap-2 font-semibold text-slate-700">
                                  <input
                                    type="checkbox"
                                    checked={Boolean(adminAllBranchScope[user.id])}
                                    disabled={!user.is_verified || Boolean(adminAllBranchSaving[user.id])}
                                    onChange={(e) => void setAdminAllBranchAccess(user.id, e.target.checked)}
                                    className="h-4 w-4 rounded border-slate-300 text-blue-600"
                                  />
                                  All branches (including future branches)
                                </label>
                                <div className="max-h-28 space-y-1 overflow-y-auto rounded border border-slate-200 p-2">
                                  {stores.map((store) => (
                                    <label key={store.id} className="flex items-center gap-2 text-xs">
                                      <input
                                        type="checkbox"
                                        checked={(adminSelectedBranches[user.id] || []).includes(store.id)}
                                        onChange={(e) => setAdminSelectedBranches((current) => ({
                                          ...current,
                                          [user.id]: e.target.checked
                                            ? [...(current[user.id] || []), store.id]
                                            : (current[user.id] || []).filter((id) => id !== store.id),
                                        }))}
                                        className="h-4 w-4 rounded border-slate-300 text-blue-600"
                                      />
                                      {store.name}
                                    </label>
                                  ))}
                                </div>
                                <select value={adminGrantStores[user.id] || ""} onChange={(e) => setAdminGrantStores((current) => ({ ...current, [user.id]: e.target.value }))} className="rounded border px-2 py-1 text-xs">
                                  <option value="">Choose branch to grant/revoke</option>
                                  {stores.map((store) => <option key={store.id} value={store.id}>{store.name}</option>)}
                                </select>
                                <div className="flex gap-1">
                                  <button onClick={() => void grantAdminStore(user.id,adminGrantStores[user.id] || "",true)} className="rounded bg-blue-600 px-2 py-1 text-xs text-white">Grant branch</button>
                                  <button onClick={() => void grantAdminStore(user.id,adminGrantStores[user.id] || "",false)} className="rounded border px-2 py-1 text-xs">Revoke branch</button>
                                </div>
                                <button
                                  onClick={async () => {
                                    const selected = adminSelectedBranches[user.id] || [];
                                    if (!selected.length) return notify("Tick at least one branch first.");
                                    for (const storeId of selected) await grantAdminStore(user.id, storeId, true);
                                    setAdminSelectedBranches((current) => ({ ...current, [user.id]: [] }));
                                  }}
                                  className="rounded border border-blue-200 px-2 py-1 text-xs font-semibold text-blue-700"
                                >Grant selected branches</button>
                              </div>
                            ) : "—"}
                          </td>
                          <td className="px-2 py-4 text-center">{isMasterOwner && (user.role === "MAIN_ADMIN" || user.role === "SUB_ADMIN") && user.id !== currentUserProfile?.id ? <button onClick={async () => { if (!window.confirm("Revoke this Main Admin access now? Their account will be deactivated and branch/module grants removed.")) return; const { error } = await supabase.rpc("owner_revoke_main_admin", { p_user_id: user.id, p_reason: "Revoked by Master Owner from Admin & Permissions" }); if (error) notify("Revocation failed: " + error.message); else { notify("Main Admin access revoked."); fetchAllData(); } }} className="rounded-lg border border-red-200 px-2 py-1 text-xs font-semibold text-red-700">Revoke access</button> : "—"}</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              </div>
            )}
          </div>
        </div>
      </div>
    </main>
  );
}
