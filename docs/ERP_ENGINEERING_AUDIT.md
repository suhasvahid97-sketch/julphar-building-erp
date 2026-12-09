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


## 7. Detailed target operating model

### 7.1 Ownership and five Main Admin accounts

- Exactly one immutable Master Owner is designated by `system_ownership`.
- The target model is five Main Admin accounts in total: Master Owner plus up to four additional Main Admins.
- The Master Owner alone appoints additional Main Admins, grants their module and branch permissions, suspends them, and revokes their access.
- Revocation must atomically deactivate the target account, clear its verification, revoke delegated module grants and branch grants, and write an immutable audit record.
- The Master Owner cannot be removed through ordinary staff or admin workflows. Account recovery must be a separately controlled process with documented identity verification and recovery evidence.
- Sub Admins are not automatically global. They receive explicit branch grants and module permissions. Staff accounts are activated only after approval.
- Role names are not a substitute for permissions. Each operation is checked server-side against both the requested branch and permission key.

### 7.2 Permission matrix (baseline)

| Capability | Master Owner | Main Admin | Sub Admin | Staff |
|---|---|---|---|---|
| Appoint/revoke Main Admin | Yes | No | No | No |
| Manage branch grants | All | Only as explicitly delegated | Only if explicitly delegated | No |
| Approve new staff | Yes | Delegated | Delegated | No |
| View consolidated company figures | Yes | Explicit grant | No by default | No |
| Manage inventory | Yes | Delegated | Delegated | Explicit task permission |
| Record stock-in | Yes | Delegated | Delegated | Stock-in role + permission |
| Issue invoices | Yes | Delegated | Delegated | Billing permission |
| Approve discount | Yes | Separate grant | Separate grant | No by default |
| Receive payments | Yes | Delegated | Delegated | Separate billing collection grant |
| Change selling price | Yes | Separate grant | Separate grant | No by default |
| Change minimum price policy | Yes | Separate owner grant | No by default | No |
| Manage HRMS/payroll | Yes | Delegated | Delegated | Self-service only by default |
| Complete assigned task | Yes | Yes | Yes | Assigned worker only |
| Manage Google Drive integration | Yes | Explicit grant | No by default | No |
| View audit logs | Yes | Explicit grant | Explicit branch grant | No |

This is a starting matrix, not a claim that every permission is already active. The database migration must implement and test each permission key before release.

### 7.3 Inventory lifecycle and stock accounting

1. Product master: SKU, barcode, description, unit, category, reorder threshold, active/inactive state.
2. Opening balance: quantity, source, cost basis, transport/labour allocations and approver.
3. Purchase order: supplier, branch, lines, expected quantity, price and approvals.
4. Goods receipt: actual received quantity, damaged/short quantity, invoice/GRN attachment and receiver.
5. Stock-in posting: one atomic database transaction updates the stock ledger and weighted-average landed cost.
6. Stock availability: calculate branch balance from posted transactions; show reserved, damaged and available quantities separately.
7. Stock issue: sales invoice, internal consumption, damage or approved adjustment must each have a distinct reason.
8. Branch transfer: dispatch at source, in-transit status, receipt at destination and discrepancy handling. Do not make stock appear at destination before receipt.
9. Stock count: freeze/count snapshot, variance review, owner-authorized adjustment and audit entry.
10. Returns/reversals: link to the original movement/invoice; never delete a posted financial or stock record.

Core invariant: opening balance + posted receipts + accepted transfers in - sales/consumption - dispatches/transfers out - approved write-offs = physical ledger balance. Every movement has branch, item, quantity, unit, actor, timestamp, reference and reason.

### 7.4 Costing, price management and stock value

- Maintain purchase cost, allocated transport cost, allocated labour/handling, landed cost, current selling price and minimum permitted selling price separately.
- Use the existing stock trigger's weighted-average costing only after test cases confirm the intended accounting policy.
- A price change requires a reason and a permission. Minimum-price policy changes require a stronger permission than ordinary price changes.
- Invoice line price is validated server-side against the current minimum price and any discount policy. A client-side disabled button is not enforcement.
- Track old/new prices, actor, approval, effective time and reason.
- Report inventory at cost/landed value separately from potential retail value. Do not label retail value as accounting inventory value.
- Price increases/decreases and stock-value changes must be explainable by a ledger, not by overwritten fields.

### 7.5 Sales, billing and collections

- Build a quotation/order stage before invoice issuance if the business needs approval before a binding sale.
- Invoice includes branch, invoice number/date, customer details/TRN, line SKU/description/unit/quantity, list price, line discount, net taxable amount, VAT, total, payment status and creator.
- Discount workflow: requester enters amount/reason; the database validates separate apply/approve permissions and any maximum discount percentage/amount. Never let an ordinary billing permission imply discount approval.
- UAE standard VAT rate is currently represented as 5% in the existing invoice RPC; confirm tax treatment with the business's accountant for exempt/zero-rated cases before expanding tax categories.
- Payment collection supports cash/card/bank transfer/cheque/other, reference, receipt, partial payment and outstanding balance.
- Customer statement and ageing report should show invoice date, due date, total, paid, credit note and remaining balance.
- Returns and invoice cancellation must use controlled credit-note/reversal flows; do not delete issued invoices.

### 7.6 Procurement and finance

- Supplier master and supplier contacts/TRN.
- Purchase requisition → approval → purchase order → goods receipt → supplier invoice → payable record → payment allocation.
- Branch expenses: rent, salary, utilities, transport, labour, maintenance, fuel and other operating costs.
- Every expense has category, branch, month, date, amount, description, attachment, creator and approver where required.
- Cash/bank ledgers reconcile invoice payments and supplier/expense payments against payment method and bank reference.
- Branch P&L: net sales excluding VAT, cost of goods sold, gross profit, payroll, rent, transport, utilities and operating expenses.
- Partner capital/share and distributions must be derived from approved agreements and accounting periods; never assume revenue share equals profit share.

### 7.7 HRMS and workforce operations

- Employee profile: employee code, legal name, contact, branch, job role, employment status, joining/exit dates and linked login.
- Attendance: employee self check-in/out, manager corrections with reason, late/half-day/absent/leave/off statuses and Dubai-local business date.
- Availability board: working, absent, on leave, off duty, not reported, assigned to delivery/task.
- Shifts: branch schedule, start/end, break, overtime approval and roster history.
- Leave: request, supporting note, manager approval/rejection, leave balance and audit trail.
- Payroll: basic salary, allowances, overtime, advances, deductions, unpaid leave, payslip, payment reference and month close.
- Staff cannot approve their own leave, edit their own payroll, or change their own role/branch/verification status.
- Driver and cleaner workflows are task-specific; they do not expose sales price, purchase costs, payroll or other employee records.

### 7.8 PMP, tasks and operational accountability

- Projects can be used for branch renovation, stock take, warehouse improvement, supplier onboarding or company initiatives.
- Project fields: owner, branch/scope, objective, budget, start/due date, status, milestones, risks and attachments.
- Tasks have assignee, role, priority, due date, status, dependencies, evidence, cost and completion approval.
- Drivers receive delivery details, route/destination, delivery confirmation and proof-of-delivery attachment only.
- Cleaners receive location, checklist, schedule and completion evidence only.
- Sales staff see product availability and permitted selling price; they create quotes/orders but cannot alter inventory cost.
- Warehouse staff record receipts, picking, loading and stock counts within assigned branch.
- Task events are append-only where practical and record status changes, comments, attachments and actor.

### 7.9 Google Drive document architecture

- Use a company-owned Google Workspace account and dedicated Shared Drive, not an employee's personal My Drive.
- Server-side OAuth credentials only; never put client secret or refresh token in browser code, repository, database metadata or logs.
- Upload route validates user session, branch access, document permission, MIME type, file size and linked record.
- Drive folder hierarchy: company / branch / year / month / document type. Use opaque Drive IDs stored in Supabase, not paths as identity.
- Metadata in Supabase: Drive file ID, file name, MIME type, size, hash, branch, linked entity type/ID, uploader, timestamp and access policy.
- Files are private by default. Do not create public links. A user opens a file only after the ERP re-checks their branch and document permission.
- Store invoices, purchase orders, GRNs, delivery proof, expense receipts, employee documents, project files and reports.
- Define retention, legal hold, backup and deletion policy. Financial records should be archived rather than silently deleted.
- Configure Google OAuth consent, authorized redirect URI, scopes, Shared Drive ID and Vercel Preview/Production environment variables separately.

### 7.10 Reporting and management dashboards

- Owner: consolidated group view with branch drill-down, sales, purchases, gross margin, operating costs, stock valuation, cash/bank, receivables, payables, partner capital, HRMS and alerts.
- Main Admin: only delegated branches and modules.
- Sub Admin: assigned branches only.
- Staff: task-specific work queue and only the information needed to perform their job.
- All reports filter by branch, date range, month, employee, supplier, customer and product where applicable.
- Use consistent definitions: sales exclude VAT for revenue, VAT liability is separate, inventory at landed cost, and outstanding balances reconcile to invoice/payment ledgers.

### 7.11 Acceptance tests before production

- A pending staff account cannot read business tables or call operational RPCs.
- A driver cannot view price, payroll, employee directory or unrelated branch data.
- A cleaner cannot create invoice, change price or view financial reports.
- Sales staff can see availability and only their permitted selling-price fields.
- Stock-in updates inventory exactly once; duplicate submission is safely rejected/idempotent.
- Two simultaneous invoices cannot sell the same final unit twice.
- Discount application without separate approval fails in the database.
- Price cannot be changed below the active minimum without an authorized policy change.
- Sub Admin cannot access an unassigned branch by changing a request parameter.
- A Main Admin cannot remove another Main Admin or the Master Owner.
- Master Owner revocation immediately removes target admin permissions and branch access and writes an audit record.
- Employee can only check in/out for their own linked profile.
- Leave requester cannot approve their own leave.
- Task worker can only update their own assigned tasks.
- Google Drive upload without branch/document permission fails; Drive file remains private.
- Every issued invoice, payment, stock movement, price change and expense has an actor and audit reference.
- Branch and consolidated totals reconcile to source ledgers.

