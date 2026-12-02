JULFAR ERP - CURRENT WORKING SOURCE BUNDLE

IMPORTANT STATUS
This is a consolidated working source bundle based on the latest uploaded To.zip and the prepared page revision. It is NOT a completed or production-approved ERP release.

BUSINESS DATA
Your live business records remain in your Supabase project. They are NOT copied into this ZIP. This is intentional: no live database data export was supplied, and credentials/secrets must not be packaged. Do not expect this ZIP to contain customer records, invoices, staff personal data, stock balances, or passwords.

WHAT IS INCLUDED
- Next.js source project and lockfile from To.zip.
- Latest prepared app/page.tsx revision.
- Existing SQL migration marked REFERENCE ONLY because it was already executed previously; DO NOT RUN IT AGAIN.
- Additive product-description migration (review against live schema before applying).
- Read-only schema audit SQL.

KNOWN BLOCKERS BEFORE LIVE USE
1. Billing still needs to be changed to use the live stock_transactions columns: base_unit_cost, total_transport_charge, total_labor_charge, unit_sale_price, subtotal_aed, vat_rate, vat_amount_aed. The frontend must not send base_cost_aed.
2. The database trigger handle_stock_transaction() updates inventory for IN/OUT. The frontend must not separately update stock. Invoice creation must be one atomic database operation.
3. Four-admin owner hierarchy has not yet been implemented and tested. Existing triggers hard-code one Main Admin UUID. Do not appoint additional Main Admins using this bundle.
4. OTP delivery, including WhatsApp, requires provider/server-side integration and credentials configured outside the source code.
5. Project management, full HRMS/payroll/attendance/leave, complete partner accounting, and all acceptance tests are not complete.
6. A successful dependency install, lint, TypeScript check, production build and end-to-end tests have not been confirmed.

SAFE HANDOVER
- Do not replace the live GitHub project with this bundle yet.
- Do not run the reference migration again.
- Do not run the product-description migration until its effects are checked against the live database.
- Keep all environment secrets in Vercel/Supabase settings, never in GitHub.
- Cloud backup/recovery is excluded as requested.
