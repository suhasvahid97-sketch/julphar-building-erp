# Julfar ERP — Operational Workflows and Integration Contract

This is the implementation contract for the multi-branch ERP. It is not a claim that every workflow is already deployed.

## 1. Role and duty model

Account role controls authority; job role controls the default work queue. A driver must not inherit billing permissions because they are an employee. A cleaner must not see customer invoices or selling prices by default.

| Job role | Workspace | Core duties |
|---|---|---|
| Sales | Product catalogue / sales orders | View available stock and approved selling prices; prepare orders |
| Billing | Billing desk | Issue invoices, apply permitted discounts, record payments and print receipts |
| Stock-in | Receiving / GRN | Record supplier, received quantity, purchase rate, transport, labour and proposed selling rate |
| Warehouse | Inventory / picking | Pick, pack, count and report stock discrepancies |
| Driver | Transport / delivery | See assigned jobs; update pickup, dispatch, delivery and proof-of-delivery |
| Cleaner | Cleaning / maintenance | See assigned cleaning tasks; update status and report issues |
| Branch manager | Branch operations | Manage delegated staff/workflows and branch reports |
| Main Admin / Owner | Consolidated control centre | Manage users, permissions, branches and consolidated financial/operational reports |

## 2. Billing and discounts

1. Select branch and customer; show active products, SKU, unit, available stock and approved selling price.
2. Add multiple invoice lines and validate quantity. Database must lock/revalidate stock.
3. Store list price and discount separately, with discount amount, reason, actor and approver. Do not silently replace list price.
4. Calculate net subtotal, standard UAE VAT (5%), invoice total, amount paid and balance due server-side.
5. Create invoice and stock OUT movements atomically.
6. Record multiple payments through the existing payment RPC; show partial payments and outstanding balances.
7. Consolidated invoice view includes branch, invoice number/date, customer, SKU/quantity/rate/discount, subtotal, VAT, total, payments, balance, issuer, approver and stock references.
8. Returns, credit notes and voids are reversal records. Never delete issued invoices or stock history.

Live database already has create_sales_invoice and record_sales_invoice_payment. The current frontend does not expose payment collection. A new server RPC must persist list prices, discounts, reasons and approvals; browser-calculated totals are not trusted.

## 3. Stock-in and inventory

- Stock-in records branch, SKU, supplier, quantity, purchase unit cost, transport allocation, labour allocation and selling rate.
- Display received quantity and before/after stock. Repeated receipts accumulate through the database transaction trigger.
- Use record_stock_in; never update inventory.current_stock directly from the browser.
- Landed cost and unsold stock valuation remain database-calculated.
- Price changes require reason, authority and append-only price history.
- Branch transfers must create paired OUT/IN movements in one database transaction and preserve cost basis.

## 4. Transport, cleaning and work orders

Transport, delivery, cleaning, maintenance, loading and warehouse tasks are branch-scoped, assigned to employees and time-stamped. Drivers see only assigned transport/delivery jobs; cleaners see only assigned cleaning jobs. Each state change records actor, timestamp and note. A delivery can reference a sales invoice. Transport costs must reference a purchase, stock-in or delivery to avoid double-counting.

## 5. HRMS

Employee master is separate from login profiles; link them when an employee needs ERP access. Attendance is one employee/day with check-in/out. Availability is derived from today's shift, attendance and approved leave, not manually typed. Leave requests have reviewer history. Shifts, salary, advances, deductions, overtime and payslips are distinct from generic expenses. Payroll posting must link to an expense ledger so salary is not counted twice.

## 6. Consolidated owner dashboard

Aggregate branch records for sales subtotal, discounts, VAT, invoice total, payments, receivables, purchases, stock-in quantities, landed-cost valuation, unsold stock, rent, salaries, transport, labour, utilities, operating expenses, branch result, attendance, task status, employee availability, partner capital/shares/distributions and audit events. VAT collected is not revenue. Dashboard totals must use database aggregates or paginated queries, not only currently loaded browser rows.

## 7. Google Drive

The Google Drive connector is disabled by the organization administrator in this ChatGPT workspace, so I cannot connect the Drive account through that connector here. Direct app integration is still possible after the business configures Google Cloud OAuth.

Target folder groups: company / branch / financial year / invoices, purchases, GRNs, delivery proofs, expenses, employee documents and reports. Store Drive file ID, entity type/ID, branch, file name, MIME type, link, uploader and timestamp in drive_documents. OAuth tokens must remain server-side encrypted; never expose them to browser code, commit them to Git, or store refresh tokens in public database tables. Upload and link retrieval must enforce branch permissions and avoid public sharing of sensitive records.

Required configuration: Google Cloud project, Drive API enabled, OAuth consent screen, web OAuth client, authorized callback URL, server-only client ID/secret and encrypted refresh-token storage, and a business-owned shared Drive folder.

## 8. Release gates

Apply the staged migration only to an isolated Supabase branch first. Test owner, Main Admin, Sub Admin, billing, stock-in, sales, driver and cleaner accounts across at least two branches. Test discounts, 5% VAT, partial payments, insufficient stock, concurrent stock-out, weighted-average stock-in, task assignment, attendance, leave approval and monthly consolidation. Verify Drive access by branch. Owner acceptance is required before production migration or merge.
