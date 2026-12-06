# Julfar ERP — Engineering Audit and Completion Plan

**Status:** Development audit baseline — not production approval  
**Audit base:** `3c912231ad6cb6c620672184a8dac87e1b2e31f4` on `development/erp-completion`  
**Production branch:** `main` (must remain untouched during development)

## 1. Verified repository state

- Next.js App Router + TypeScript + Tailwind, Supabase JS client.
- The restored UI is concentrated in `app/page.tsx` (~88.5 KB).
- The page currently queries `stores`, `profiles`, `inventory`, `stock_transactions`, and `expenses_hrms`.
- The current frontend calls `create_sales_invoice` and `record_stock_in` RPCs for invoice creation and stock-in; the page does not call `record_sales_invoice_payment`.
- The repair preview build reached Vercel READY. This is build evidence only, not evidence of correct live database behaviour.
- Live DB contains 24 public tables including invoices, payments, purchase orders, suppliers, partners/branch shares/partner ledger, reversals, admin permissions and audit logs. There are 2 stores, 3 profiles and 5 inventory records; invoice, payment, purchase, partner, movement and expense ledgers have no rows at audit time (estimated row counts).
- Supabase live project `julfar-erp` (`ossqiczrjoiamsyanhnp`) is connected and `ACTIVE_HEALTHY`; the live schema, RLS policies, triggers, RPC signatures and estimated row counts were inspected read-only on 2026-12-06.

## 2. Confirmed gaps from source inspection

| Area | Current evidence | Required completion |
|---|---|---|
| Application architecture | One large page component | Split into route/layout, feature modules, typed data access and reusable UI |
| Billing | `sales_invoices`, `sales_invoice_items`, `sales_invoice_payments`; atomic `create_sales_invoice` and `record_sales_invoice_payment` RPCs exist. Frontend calls invoice RPC but not payment RPC | Add invoice list, payment collection, outstanding balance/ageing, receipt, returns/voids and acceptance tests |
| Stock-in | Form + `record_stock_in` call | Verify migration and trigger on live schema; supplier/GRN history and cost recalculation |
| Inventory | Branch-filtered inventory query and dashboard totals | SKU catalogue, stock adjustments, transfers, returns, damaged/reserved stock, reorder alerts, valuation and movement traceability |
| Pricing | Selling price appears in inventory/billing | Price rules, minimum margin, discount authority, approvals and immutable price history |
| HRMS | `expenses_hrms` supports expense entries (SHOP_RENT, STAFF_SALARY, UTILITIES, OTHER); no attendance/employee/leave/shift/payroll schema found. UI only lists/logs expenses | Add employee master, attendance, availability, shift planning, leave and payroll workflows |
| Branch control | Stores and assigned-store filtering exist | Validate all query/mutation boundaries, transfers and consolidated multi-branch reports |
| Permissions | `system_ownership`, `admin_permissions`, `admin_store_access`, and owner grant/revoke functions exist. `has_module_access()` maps several STAFF capabilities broadly; `can_access_store()` omits SUB_ADMIN. Several SECURITY DEFINER helpers are executable by anon/PUBLIC | Correct mappings, verify all SECURITY DEFINER grants, implement a least-privilege capability matrix and tests |
| Finance | Expense records and dashboard expense total | Cash/bank/payment reconciliation, receivables/payables, branch P&L and month-close |
| Partners | Live tables `partners`, `store_partners`, `partner_ledger` exist; frontend has no partner workflow | Build partner directory, branch share management, capital ledger, distributions and statements using existing tables |
| Audit/reporting | Audit-log permission appears in profile type; limited audit evidence | Complete actor/action/before-after log and exportable date/branch reports |

## 3. Non-negotiable design and safety rules

1. The database is authoritative for roles, branch access, stock balances, prices, VAT and financial totals. Hiding a button is not security.
2. Staff accounts remain blocked until verified and active. Users cannot approve, deactivate or delete themselves or other users unless explicitly authorized by a higher role.
3. A branch user may only read and mutate data for assigned branches. Main Admin/Owner access must be explicitly defined and tested.
4. Stock mutations must be atomic database operations. Do not update inventory in the browser in addition to a trigger/RPC.
5. Invoice, payment, stock and expense records should be retained with reversals/voids rather than destructive deletion.
6. Never commit secrets, service-role keys, database passwords or `.env.local`.
7. Never apply a SQL migration to the live Supabase project until its preconditions and effects are checked against the actual schema and a backup/rollback plan exists.

## 4. Implementation sequence

### Phase A — Stabilize and establish contracts
- Keep work on this development branch.
- Inventory all SQL migrations, tables, triggers, policies, functions and constraints.
- Verify the live database contract with a read-only schema export supplied by the owner or a secure Supabase connection.
- Add typed domain models and a single data-access boundary.
- Add tests for role/branch access and the stock/invoice RPC contracts.

### Phase B — Refactor without changing business behaviour
- Extract app shell, navigation, auth/session gate, dashboard and feature pages.
- Add loading, empty, validation and error states.
- Preserve current working screens and existing data.

### Phase C — Core ERP
- Inventory catalogue, stock movements, transfers, stock counts and valuation.
- Sales invoices, payment allocations, receivables, returns and customer ledger.
- Purchase/GRN and supplier ledger.
- Pricing rules and approval workflow.

### Phase D — HRMS and owner finance
- Employee profiles and branch assignments.
- Attendance and availability board (working, absent, on leave, off duty, not reported).
- Shifts, leave, payroll, advances, deductions and overtime.
- Rent, utilities, transport, labour and other expense ledgers.
- Branch P&L and consolidated owner dashboard.

### Phase E — Governance and partners
- Explicit owner/admin/sub-admin/staff capability matrix.
- Partner capital/share records and branch-specific profit allocation.
- Audit trail, monthly close, reports and exports.

### Phase F — Release readiness
- Unit, integration and role-based end-to-end tests.
- Test on isolated/staging data and test accounts.
- Verify Vercel preview and Supabase policies/RPCs.
- Owner acceptance before production merge or migration.

## 5. Live Supabase findings (read-only audit, 2026-12-06)

- Project status: `ACTIVE_HEALTHY`, Postgres 17.12, region `ap-northeast-1`.
- Tables inspected: 24 public tables. RLS is enabled on all listed public tables.
- Existing security foundation: `system_ownership`, owner-controlled `owner_grant_admin_permission`, `owner_grant_admin_store` and corresponding revoke functions; profile trigger protects verification/activation and prevents self-administration.
- `can_access_store()` does not include `SUB_ADMIN`; this must be corrected with a tested role contract before assigning branch admins.
- `has_module_access()` maps staff `billing_view` and `billing_manage` to the same legacy flag, `stock_out` to billing, and `inventory_manage` to stock-in. This is too broad for least-privilege staff access.
- The live `record_stock_in` and `create_sales_invoice` RPCs are `SECURITY DEFINER` and require authenticated users; `create_sales_invoice` validates verified status, store access and `billing_manage`, calculates 5% VAT server-side, locks inventory rows, and inserts stock OUT transactions through the stock trigger.
- `record_sales_invoice_payment` exists and enforces verified status, branch access, billing_manage, positive payment, issued-invoice status and outstanding balance. The frontend currently does not expose it.
- `handle_stock_transaction` is a BEFORE INSERT trigger and atomically updates stock and weighted-average costs for IN/OUT. Direct browser-side inventory updates must not duplicate that behaviour.
- Some read-only helper functions (including `can_access_store`, `has_module_access`, `is_verified_user`, `get_my_role`) have EXECUTE available to `anon`/PUBLIC. The app's privileged write RPCs are not executable by anon. Review/adjust helper grants only after checking every dependency and intended PostgREST use.
- The profile security trigger contains a designated owner UUID and older trigger helper `protect_profile_security_fields` that still blocks additional MAIN_ADMIN roles. There are two BEFORE triggers on profiles: inspect interaction/order before changing admin hierarchy.
- HRMS-specific objects (attendance, employee, leave, shift, payroll, salary, price rules) were not found. `expenses_hrms` currently has only basic shop rent/salary/utilities/other expense rows.
- Supabase advisors report missing covering indexes for multiple foreign keys and RLS init-plan/permissive-policy performance warnings. Address only after workload-aware review; do not drop existing indexes based only on unused-index warnings.
- Estimated rows: stores 2; profiles 3; inventory 5; security_vault 4; core transaction ledgers, expenses, partner and purchase records currently estimated at 0.

No live database migration or DDL has been applied in this audit.

## 6. Current release decision

**Not production-ready.** The repaired page compiles in a preview, but database contracts and key business modules are not verified or complete. No merge to `main`, production deployment, or live migration is authorized by this plan.
