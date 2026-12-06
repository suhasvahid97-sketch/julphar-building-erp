"use client";

import { useCallback, useEffect, useState } from "react";
import { supabase } from "../../lib/supabase";

type Invoice = {
  id: string;
  invoice_no: string;
  customer_name: string;
  invoice_date: string;
  total_amount_aed: number;
  amount_paid_aed: number;
  payment_status: string;
  store_id: string;
};

type Payment = {
  id: string;
  invoice_id: string;
  amount_aed: number;
  payment_method: string;
  payment_reference: string | null;
  received_at: string;
};

const money = (value: number) =>
  new Intl.NumberFormat("en-AE", { style: "currency", currency: "AED" }).format(value);

export default function BillingPaymentsWorkspace({ storeId, canManage }: { storeId: string; canManage: boolean }) {
  const [invoices, setInvoices] = useState<Invoice[]>([]);
  const [payments, setPayments] = useState<Payment[]>([]);
  const [selectedInvoice, setSelectedInvoice] = useState("");
  const [amount, setAmount] = useState("");
  const [method, setMethod] = useState("CASH");
  const [reference, setReference] = useState("");
  const [notes, setNotes] = useState("");
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");

  const load = useCallback(async () => {
    if (!storeId) return;
    setLoading(true);
    setError("");
    const { data, error: invoiceError } = await supabase
      .from("sales_invoices")
      .select("id,invoice_no,customer_name,invoice_date,total_amount_aed,amount_paid_aed,payment_status,store_id")
      .eq("store_id", storeId)
      .eq("invoice_status", "ISSUED")
      .order("invoice_date", { ascending: false })
      .limit(100);
    if (invoiceError) {
      setError(invoiceError.message);
      setInvoices([]);
    } else {
      const rows = (data || []) as Invoice[];
      setInvoices(rows);
      if (!selectedInvoice || !rows.some((row) => row.id === selectedInvoice)) {
        setSelectedInvoice(rows.find((row) => Number(row.total_amount_aed) > Number(row.amount_paid_aed))?.id || rows[0]?.id || "");
      }
    }
    const visibleInvoiceIds = (data || []).map((row) => row.id);
    const { data: paymentRows, error: paymentError } = visibleInvoiceIds.length
      ? await supabase
          .from("sales_invoice_payments")
          .select("id,invoice_id,amount_aed,payment_method,payment_reference,received_at")
          .in("invoice_id", visibleInvoiceIds)
          .order("received_at", { ascending: false })
          .limit(100)
      : { data: [], error: null };
    if (paymentError && !invoiceError) setError(paymentError.message);
    setPayments((paymentRows || []) as Payment[]);
    setLoading(false);
  }, [storeId, selectedInvoice]);

  useEffect(() => { void load(); }, [load]);

  const outstanding = invoices.reduce(
    (sum, invoice) => sum + Math.max(0, Number(invoice.total_amount_aed) - Number(invoice.amount_paid_aed)),
    0
  );
  const paid = invoices.reduce((sum, invoice) => sum + Number(invoice.amount_paid_aed), 0);
  const current = invoices.find((invoice) => invoice.id === selectedInvoice);
  const balance = current ? Math.max(0, Number(current.total_amount_aed) - Number(current.amount_paid_aed)) : 0;

  async function recordPayment(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const parsed = Number(amount);
    if (!selectedInvoice) return setError("Choose an invoice first.");
    if (!Number.isFinite(parsed) || parsed <= 0) return setError("Payment must be greater than zero.");
    if (parsed > balance + 0.0001) return setError("Payment cannot exceed the outstanding balance.");
    setSaving(true);
    setError("");
    setNotice("");
    const { error: rpcError } = await supabase.rpc("record_sales_invoice_payment", {
      p_invoice_id: selectedInvoice,
      p_amount: parsed,
      p_payment_method: method,
      p_reference: reference.trim() || null,
      p_notes: notes.trim() || null,
    });
    if (rpcError) {
      setError(rpcError.message);
    } else {
      setAmount("");
      setReference("");
      setNotes("");
      setNotice("Payment recorded. Invoice balance refreshed.");
      await load();
    }
    setSaving(false);
  }

  return (
    <section className="mt-7 space-y-5">
      <div className="flex flex-wrap items-end justify-between gap-3">
        <div>
          <h3 className="text-lg font-bold">Collections & Outstanding Invoices</h3>
          <p className="text-sm text-slate-500">Record full or partial payments against issued invoices.</p>
        </div>
        <button onClick={() => void load()} className="rounded-lg border border-slate-200 px-3 py-2 text-xs font-semibold hover:bg-slate-50">Refresh</button>
      </div>

      <div className="grid gap-4 sm:grid-cols-3">
        <div className="rounded-xl border border-slate-200 bg-white p-4">
          <p className="text-xs text-slate-500">Outstanding · selected branch</p>
          <p className="mt-2 text-xl font-bold text-amber-700">{money(outstanding)}</p>
        </div>
        <div className="rounded-xl border border-slate-200 bg-white p-4">
          <p className="text-xs text-slate-500">Payments allocated to listed invoices</p>
          <p className="mt-2 text-xl font-bold text-emerald-700">{money(paid)}</p>
        </div>
        <div className="rounded-xl border border-slate-200 bg-white p-4">
          <p className="text-xs text-slate-500">Issued invoices</p>
          <p className="mt-2 text-xl font-bold">{invoices.length}</p>
        </div>
      </div>

      {error && <p className="rounded-lg border border-red-200 bg-red-50 p-3 text-sm text-red-700">{error}</p>}
      {notice && <p className="rounded-lg border border-emerald-200 bg-emerald-50 p-3 text-sm text-emerald-700">{notice}</p>}

      <div className="grid gap-5 xl:grid-cols-5">
        {canManage && <form onSubmit={recordPayment} className="space-y-3 rounded-xl border border-slate-200 bg-white p-5 xl:col-span-2">
          <h4 className="font-semibold">Receive Payment</h4>
          <label className="block text-xs font-medium text-slate-600">Invoice
            <select value={selectedInvoice} onChange={(event) => setSelectedInvoice(event.target.value)} className="mt-1 w-full rounded-lg border border-slate-200 px-3 py-2 text-sm">
              {invoices.map((invoice) => (
                <option key={invoice.id} value={invoice.id}>{invoice.invoice_no} · {invoice.customer_name} · Due {money(Math.max(0, Number(invoice.total_amount_aed) - Number(invoice.amount_paid_aed)))}</option>
              ))}
            </select>
          </label>
          <div className="rounded-lg bg-slate-50 p-3 text-sm">
            <div className="flex justify-between"><span className="text-slate-500">Invoice total</span><strong>{current ? money(Number(current.total_amount_aed)) : money(0)}</strong></div>
            <div className="mt-1 flex justify-between"><span className="text-slate-500">Outstanding</span><strong className="text-amber-700">{money(balance)}</strong></div>
          </div>
          <label className="block text-xs font-medium text-slate-600">Payment amount (AED)
            <input type="number" min="0.01" max={balance} step="0.01" required value={amount} onChange={(event) => setAmount(event.target.value)} className="mt-1 w-full rounded-lg border border-slate-200 px-3 py-2 text-sm" />
          </label>
          <label className="block text-xs font-medium text-slate-600">Payment method
            <select value={method} onChange={(event) => setMethod(event.target.value)} className="mt-1 w-full rounded-lg border border-slate-200 px-3 py-2 text-sm">
              <option value="CASH">Cash</option><option value="CARD">Card</option><option value="BANK_TRANSFER">Bank transfer</option><option value="CHEQUE">Cheque</option><option value="OTHER">Other</option>
            </select>
          </label>
          <label className="block text-xs font-medium text-slate-600">Reference (optional)
            <input value={reference} onChange={(event) => setReference(event.target.value)} className="mt-1 w-full rounded-lg border border-slate-200 px-3 py-2 text-sm" />
          </label>
          <label className="block text-xs font-medium text-slate-600">Notes (optional)
            <textarea value={notes} onChange={(event) => setNotes(event.target.value)} rows={2} className="mt-1 w-full rounded-lg border border-slate-200 px-3 py-2 text-sm" />
          </label>
          <button disabled={saving || !selectedInvoice || balance <= 0} className="w-full rounded-lg bg-blue-600 px-4 py-2.5 text-sm font-semibold text-white disabled:opacity-50">{saving ? "Saving payment…" : "Record payment"}</button>
        </form>}

        <div className={`overflow-hidden rounded-xl border border-slate-200 bg-white ${canManage ? "xl:col-span-3" : "xl:col-span-5"}`}>
          <div className="border-b border-slate-200 px-5 py-4"><h4 className="font-semibold">Invoice balances</h4></div>
          {loading ? <p className="p-5 text-sm text-slate-500">Loading invoices…</p> : (
            <div className="overflow-x-auto">
              <table className="w-full text-left text-sm">
                <thead className="bg-slate-50 text-xs uppercase text-slate-500"><tr><th className="px-4 py-3">Invoice / customer</th><th className="px-4 py-3">Date</th><th className="px-4 py-3">Total</th><th className="px-4 py-3">Paid</th><th className="px-4 py-3">Due</th></tr></thead>
                <tbody className="divide-y divide-slate-100">
                  {invoices.map((invoice) => {
                    const due = Math.max(0, Number(invoice.total_amount_aed) - Number(invoice.amount_paid_aed));
                    return <tr key={invoice.id} className="cursor-pointer hover:bg-slate-50" onClick={() => setSelectedInvoice(invoice.id)}>
                      <td className="px-4 py-3"><strong>{invoice.invoice_no}</strong><p className="text-xs text-slate-500">{invoice.customer_name}</p></td>
                      <td className="px-4 py-3 text-xs text-slate-500">{new Date(invoice.invoice_date).toLocaleDateString()}</td>
                      <td className="px-4 py-3">{money(Number(invoice.total_amount_aed))}</td>
                      <td className="px-4 py-3 text-emerald-700">{money(Number(invoice.amount_paid_aed))}</td>
                      <td className="px-4 py-3 font-semibold text-amber-700">{money(due)}</td>
                    </tr>;
                  })}
                  {!invoices.length && <tr><td colSpan={5} className="px-4 py-8 text-center text-sm text-slate-500">No issued invoices in this branch yet.</td></tr>}
                </tbody>
              </table>
            </div>
          )}
        </div>
      </div>

      <div className="overflow-hidden rounded-xl border border-slate-200 bg-white">
        <div className="border-b border-slate-200 px-5 py-4"><h4 className="font-semibold">Recent payment entries</h4></div>
        <div className="overflow-x-auto">
          <table className="w-full text-left text-sm">
            <thead className="bg-slate-50 text-xs uppercase text-slate-500"><tr><th className="px-4 py-3">Received</th><th className="px-4 py-3">Invoice</th><th className="px-4 py-3">Method</th><th className="px-4 py-3">Reference</th><th className="px-4 py-3">Amount</th></tr></thead>
            <tbody className="divide-y divide-slate-100">
              {payments.filter((payment) => invoices.some((invoice) => invoice.id === payment.invoice_id)).slice(0, 20).map((payment) => (
                <tr key={payment.id}><td className="px-4 py-3 text-xs text-slate-500">{new Date(payment.received_at).toLocaleString()}</td><td className="px-4 py-3">{invoices.find((invoice) => invoice.id === payment.invoice_id)?.invoice_no || "—"}</td><td className="px-4 py-3">{payment.payment_method}</td><td className="px-4 py-3 text-xs text-slate-500">{payment.payment_reference || "—"}</td><td className="px-4 py-3 font-semibold">{money(Number(payment.amount_aed))}</td></tr>
              ))}
              {!payments.length && <tr><td colSpan={5} className="px-4 py-8 text-center text-sm text-slate-500">No payment entries yet.</td></tr>}
            </tbody>
          </table>
        </div>
      </div>
      <p className="text-xs text-slate-500">Payment posting uses the database RPC, which validates the invoice status, branch access and remaining balance. The UI does not directly edit invoice payment totals.</p>
    </section>
  );
}
