# Production Stock Permission Error — Root Cause and Release Plan

## Confirmed root cause

The production deployment currently assigned to `julphar-building-erp.vercel.app` was built from commit `0477cfb251610f219a66932ee920fb4a963b9aed`.

That commit contains legacy browser-side inventory writes:

- Billing deducts stock with `supabase.from("inventory").update({ current_stock: ... })`.
- Stock In inserts or updates `inventory` directly from the browser.
- Stock transactions are then inserted separately, so the stock change and its audit/transaction record are not one atomic operation.

The live database intentionally does not grant direct `UPDATE` to `authenticated` on `public.inventory`. The resulting PostgREST PATCH request returns HTTP 403 / SQLSTATE 42501. The Supabase logs show the failing PATCH requests originate from the production referer `https://julphar-building-erp.vercel.app/`.

Do not resolve this by granting browser-side UPDATE on inventory. That would weaken the stock ledger boundary and permit stock changes outside the controlled transaction path.

## Corrected development implementation

The `development/erp-completion` branch replaces those legacy write paths:

- Invoice creation calls `create_sales_invoice` (or the discount-aware RPC when a discount is used). The database validates the invoice and writes stock-out transactions within the server-side transaction path.
- Stock In calls `record_stock_in`; inventory is updated by the existing stock-transaction trigger exactly once.
- Price changes call dedicated price-management RPCs.
- The browser only reads inventory; it does not PATCH inventory rows.

The preview deployment built from commit `d4512dee568da4c75ba17510402a8978190048d6` is READY. The corrected source must be promoted through review; the production alias has not been moved.

## Release gates still required

1. Test the corrected preview using a non-production/test branch and test data:
   - invoice with one and multiple items;
   - insufficient stock and concurrent invoice attempts;
   - stock receipt for an existing and a new item;
   - discounted invoice and VAT calculation;
   - partial payment and reversal/void paths.
2. Test RLS and RPC authorization for Master Owner, Main Admin, Sub Admin and Staff.
3. Test the staged migration on an isolated Supabase branch. It has not been applied to the live project.
4. Review and configure Google Drive OAuth server-side settings if Drive upload is part of the release.
5. Obtain explicit owner approval before applying any live migration, merging to `main`, or moving the production domain alias.

## Production safety

- Keep `authenticated` without direct UPDATE permission on `public.inventory`.
- Do not update `inventory.current_stock` from the browser.
- Do not update stock both directly and through the stock transaction trigger.
- Preserve stock transaction and audit history; correct mistakes through audited reversal operations.
- No production database change or production alias change is part of this correction.
