# Julfar ERP — Engineering Audit and Completion Plan

**Status:** Development audit baseline — not production approval  
**Audit base:** `3c912231ad6cb6c620672184a8dac87e1b2e31f4` on `development/erp-completion`  
**Production branch:** `main` (must remain untouched during development)

## 1. Verified repository state

- Next.js App Router + TypeScript + Tailwind, Supabase JS client.
- The restored UI is concentrated in `app/page.tsx` (~88.5 KB).
- The page currently queries `stores`, `profiles`, `inventory`, `stock_transactions`, and `expenses_hrms`.
- The current frontend calls `create_sales_invoice` and `record_stock_in` RPCs for invoice creation and stock-in.
- The repair preview build reached Vercel READY. This is build evidence only, not evidence of correct live database behaviour.
- The repository handover explicitly says that complete HRMS/payroll/attendance/leave, four-admin hierarchy, partner accounting, and acceptance tests are incomplete.
- No Supabase connector is available in this development session. Live schema, RLS, triggers, RPC signatures and data cannot be verified directly here.

## 2. Confirmed gaps from source inspection

| Area | Current evidence | Required completion |
|---|---|---|
| Application architecture | One large page component | Split into route/layout, feature modules, typed data access and reusable UI |
| Billing | Invoice form + `create_sales_invoice` call | Verify RPC contract; payment ledger, partial/credit payments, customer balances, returns/voids, invoice search and print tests |
| Stock-in | Form + `record_stock_in` call | Verify migration and trigger on live schema; supplier/GRN history and cost recalculation |
| Inventory | Branch-filtered inventory query and dashboard totals | SKU catalogue, stock adjustments, transfers, returns, damaged/reserved stock, reorder alerts, valuation and movement traceability |
| Pricing | Selling price appears in inventory/billing | Price rules, minimum margin, discount authority, approvals and immutable price history |
| HRMS | Expenses/payroll label and expense entry; no attendance workflow found | Employee records, attendance check-in/out, live availability, shifts, leave approvals, payroll, advances, deductions and overtime |
| Branch control | Stores and assigned-store filtering exist | Validate all query/mutation boundaries, transfers and consolidated multi-branch reports |
| Permissions | Profile flags and UI checks exist | Server/database enforcement for every operation; multi-admin hierarchy and permission tests |
| Finance | Expense records and dashboard expense total | Cash/bank/payment reconciliation, receivables/payables, branch P&L and month-close |
| Partners | No partner/profit-sharing implementation found | Partner capital accounts, ownership/share by branch, profit allocation and statements |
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

## 5. Required owner-provided verification input

A read-only schema export is needed before changing database code. It should include:
- table columns, types, defaults, primary/foreign/unique constraints;
- indexes and triggers;
- function definitions and signatures;
- RLS enabled state and policy definitions;
- enum definitions.

Do not include row data, user credentials, access tokens or service-role secrets. If exporting from Supabase is not practical, provide screenshots/text of the relevant SQL definitions in manageable sections.

## 6. Current release decision

**Not production-ready.** The repaired page compiles in a preview, but database contracts and key business modules are not verified or complete. No merge to `main`, production deployment, or live migration is authorized by this plan.
