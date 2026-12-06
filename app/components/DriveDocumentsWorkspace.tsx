"use client";

import { useEffect, useState } from "react";
import { supabase } from "../../lib/supabase";

type DocumentRow = {
  id: string;
  entity_type: string;
  entity_id: string;
  file_name: string;
  mime_type: string | null;
  web_view_link: string | null;
  created_at: string;
};

const types = ["INVOICE", "PURCHASE", "STOCK_IN", "EMPLOYEE", "TASK", "EXPENSE", "OTHER"];

export default function DriveDocumentsWorkspace({ storeId, profileId }: { storeId: string; profileId: string }) {
  const [documents, setDocuments] = useState<DocumentRow[]>([]);
  const [entityType, setEntityType] = useState("OTHER");
  const [entityId, setEntityId] = useState("");
  const [file, setFile] = useState<File | null>(null);
  const [loading, setLoading] = useState(true);
  const [uploading, setUploading] = useState(false);
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");

  async function load() {
    if (!storeId) return;
    setLoading(true);
    const { data, error: queryError } = await supabase
      .from("drive_documents")
      .select("id,entity_type,entity_id,file_name,mime_type,web_view_link,created_at")
      .eq("store_id", storeId)
      .order("created_at", { ascending: false })
      .limit(100);
    if (queryError) setError(queryError.message);
    setDocuments((data || []) as DocumentRow[]);
    setLoading(false);
  }

  useEffect(() => { void load(); }, [storeId]);

  async function upload(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!file || !entityId.trim()) return setError("Choose a document and enter its linked record ID.");
    setUploading(true); setError(""); setNotice("");
    const form = new FormData();
    form.append("file", file);
    form.append("store_id", storeId);
    form.append("entity_type", entityType);
    form.append("entity_id", entityId.trim());
    const response = await fetch("/api/drive/upload", { method: "POST", body: form });
    const result = await response.json();
    if (!response.ok) setError(result.error || "Upload failed.");
    else {
      setNotice("Document uploaded and linked to the ERP record.");
      setFile(null); setEntityId("");
      await load();
    }
    setUploading(false);
  }

  return (
    <section className="space-y-5">
      <div><h3 className="text-lg font-bold">Google Drive Documents</h3><p className="text-sm text-slate-500">Attach invoices, purchase documents, GRNs, delivery proofs, employee files and receipts.</p></div>
      {error && <p className="rounded-lg border border-red-200 bg-red-50 p-3 text-sm text-red-700">{error}</p>}
      {notice && <p className="rounded-lg border border-emerald-200 bg-emerald-50 p-3 text-sm text-emerald-700">{notice}</p>}
      <form onSubmit={upload} className="grid gap-3 rounded-xl border border-slate-200 bg-white p-5 md:grid-cols-2">
        <label className="text-xs font-medium text-slate-600">Document category
          <select value={entityType} onChange={e=>setEntityType(e.target.value)} className="mt-1 w-full rounded-lg border border-slate-200 px-3 py-2 text-sm">{types.map(t=><option key={t}>{t}</option>)}</select>
        </label>
        <label className="text-xs font-medium text-slate-600">Linked record ID / invoice number
          <input value={entityId} onChange={e=>setEntityId(e.target.value)} required className="mt-1 w-full rounded-lg border border-slate-200 px-3 py-2 text-sm" placeholder="Invoice number, task number or employee code"/>
        </label>
        <label className="text-xs font-medium text-slate-600 md:col-span-2">File (PDF, JPG, PNG or WEBP; max 10 MB)
          <input type="file" accept=".pdf,.jpg,.jpeg,.png,.webp,application/pdf,image/jpeg,image/png,image/webp" onChange={e=>setFile(e.target.files?.[0] || null)} required className="mt-1 block w-full text-sm"/>
        </label>
        <button disabled={uploading || !file} className="rounded-lg bg-blue-600 px-4 py-2.5 text-sm font-semibold text-white disabled:opacity-50 md:col-span-2">{uploading ? "Uploading securely…" : "Upload to Google Drive"}</button>
      </form>
      <div className="overflow-hidden rounded-xl border border-slate-200 bg-white">
        <div className="flex items-center justify-between border-b px-5 py-4"><h4 className="font-semibold">Linked documents</h4><button onClick={()=>void load()} className="text-xs font-semibold text-blue-600">Refresh</button></div>
        {loading ? <p className="p-5 text-sm text-slate-500">Loading documents…</p> : <div className="overflow-x-auto"><table className="w-full text-left text-sm"><thead className="bg-slate-50 text-xs uppercase text-slate-500"><tr><th className="px-4 py-3">File</th><th className="px-4 py-3">Category</th><th className="px-4 py-3">Record</th><th className="px-4 py-3">Uploaded</th><th className="px-4 py-3">Open</th></tr></thead><tbody className="divide-y">{documents.map(d=><tr key={d.id}><td className="px-4 py-3 font-medium">{d.file_name}</td><td className="px-4 py-3">{d.entity_type}</td><td className="px-4 py-3">{d.entity_id}</td><td className="px-4 py-3 text-xs text-slate-500">{new Date(d.created_at).toLocaleString()}</td><td className="px-4 py-3">{d.web_view_link ? <a href={d.web_view_link} target="_blank" rel="noreferrer" className="text-blue-600 underline">Open Drive</a> : "—"}</td></tr>)}{!documents.length && <tr><td colSpan={5} className="px-4 py-8 text-center text-sm text-slate-500">No documents linked to this branch.</td></tr>}</tbody></table></div>}
      </div>
      <p className="text-xs text-slate-500">Uploads require the Drive OAuth settings and branch document permissions to be configured. OAuth credentials are kept server-side and never exposed in the browser.</p>
    </section>
  );
}
