"use client";

import { useCallback, useEffect, useState } from "react";
import { supabase } from "../../lib/supabase";

type Item = { id:string; sku:string; item_name:string; unit:string; current_stock:number; sale_price:number; minimum_sale_price:number; };
type PriceChange = { id:string; inventory_id:string; old_sale_price:number; new_sale_price:number; reason:string; created_at:string; };

const input="w-full rounded-lg border border-slate-200 px-3 py-2 text-sm";
const money=(n:number)=>new Intl.NumberFormat("en-AE",{style:"currency",currency:"AED"}).format(n);

export default function PricingWorkspace({storeId}:{storeId:string}){
 const [items,setItems]=useState<Item[]>([]);
 const [history,setHistory]=useState<PriceChange[]>([]);
 const [selected,setSelected]=useState("");
 const [newPrice,setNewPrice]=useState("");
 const [minimum,setMinimum]=useState("");
 const [reason,setReason]=useState("");
 const [minimumReason,setMinimumReason]=useState("");
 const [loading,setLoading]=useState(true);
 const [saving,setSaving]=useState(false);
 const [error,setError]=useState("");
 const [notice,setNotice]=useState("");
 const [canManagePrice,setCanManagePrice]=useState(false);
 const [canManagePolicy,setCanManagePolicy]=useState(false);

 const load=useCallback(async()=>{
  if(!storeId)return;
  setLoading(true);setError("");
  const [i,h,pricePermission,policyPermission]=await Promise.all([
   supabase.from("inventory").select("id,sku,item_name,unit,current_stock,sale_price,minimum_sale_price").eq("store_id",storeId).order("item_name"),
   supabase.from("inventory_price_history").select("id,inventory_id,old_sale_price,new_sale_price,reason,created_at").eq("store_id",storeId).order("created_at",{ascending:false}).limit(100),
   supabase.rpc("jbm_has_permission",{p_store_id:storeId,p_permission_key:"pricing_manage"}),
   supabase.rpc("jbm_has_permission",{p_store_id:storeId,p_permission_key:"pricing_policy_manage"})
  ]);
  if(i.error)setError(i.error.message);else setItems((i.data||[]) as Item[]);
  if(h.error)setError(h.error.message);else setHistory((h.data||[]) as PriceChange[]);
  if(pricePermission.error)setError(pricePermission.error.message);
  if(policyPermission.error)setError(policyPermission.error.message);
  setCanManagePrice(pricePermission.data===true);
  setCanManagePolicy(policyPermission.data===true);
  setLoading(false);
 },[storeId]);
 useEffect(()=>{void load()},[load]);
 const current=items.find(i=>i.id===selected);
 useEffect(()=>{if(current){setNewPrice(String(current.sale_price));setMinimum(String(current.minimum_sale_price??0));setReason("");setMinimumReason("")}},[selected,current?.sale_price,current?.minimum_sale_price]);

 async function savePrice(e:React.FormEvent){
  e.preventDefault();if(!current)return;
  const price=Number(newPrice);
  if(!Number.isFinite(price)||price<0)return setError("Enter a valid selling price.");
  if(!reason.trim())return setError("A reason is required for the price change.");
  setSaving(true);setError("");setNotice("");
  const {error:e1}=await supabase.rpc("jbm_update_inventory_price",{p_inventory_id:current.id,p_new_sale_price:price,p_reason:reason.trim()});
  if(e1)setError(e1.message);else{setNotice("Selling price updated and audit history recorded.");await load();}
  setSaving(false);
 }
 async function saveMinimum(e:React.FormEvent){
  e.preventDefault();if(!current)return;
  const price=Number(minimum);
  if(!Number.isFinite(price)||price<0||price>Number(current.sale_price))return setError("Minimum must be between zero and the current selling price.");
  if(!minimumReason.trim())return setError("A reason is required for the minimum-price policy.");
  setSaving(true);setError("");setNotice("");
  const {error:e1}=await supabase.rpc("jbm_update_minimum_sale_price",{p_inventory_id:current.id,p_minimum_sale_price:price,p_reason:minimumReason.trim()});
  if(e1)setError(e1.message);else{setNotice("Minimum selling price policy updated.");await load();}
  setSaving(false);
 }

 return <section className="space-y-5">
  <div className="flex flex-wrap items-end justify-between gap-3"><div><h3 className="text-lg font-bold">Price Management</h3><p className="text-sm text-slate-500">Branch selling prices, minimum permitted price and traceable changes.</p></div><button onClick={()=>void load()} className="rounded-lg border px-3 py-2 text-xs font-semibold">Refresh</button></div>
  {error&&<p className="rounded-lg border border-red-200 bg-red-50 p-3 text-sm text-red-700">{error}</p>}
  {notice&&<p className="rounded-lg border border-emerald-200 bg-emerald-50 p-3 text-sm text-emerald-700">{notice}</p>}
  {loading?<p className="text-sm text-slate-500">Loading price book…</p>:<>
   <div className="grid gap-4 sm:grid-cols-3">
    <div className="rounded-xl border bg-white p-4"><p className="text-xs text-slate-500">Products in branch</p><p className="mt-2 text-2xl font-bold">{items.length}</p></div>
    <div className="rounded-xl border bg-white p-4"><p className="text-xs text-slate-500">Below minimum price</p><p className="mt-2 text-2xl font-bold">{items.filter(i=>Number(i.sale_price)<Number(i.minimum_sale_price||0)).length}</p></div>
    <div className="rounded-xl border bg-white p-4"><p className="text-xs text-slate-500">Recent price changes</p><p className="mt-2 text-2xl font-bold">{history.length}</p></div>
   </div>
   <div className="grid gap-5 xl:grid-cols-5">
    <div className="overflow-hidden rounded-xl border bg-white xl:col-span-3"><div className="border-b px-5 py-4"><h4 className="font-semibold">Branch price book</h4></div><div className="overflow-x-auto"><table className="w-full text-left text-sm"><thead className="bg-slate-50 text-xs uppercase text-slate-500"><tr><th className="px-4 py-3">SKU / material</th><th className="px-4 py-3">Available</th><th className="px-4 py-3">Selling price</th><th className="px-4 py-3">Minimum</th><th className="px-4 py-3">Select</th></tr></thead><tbody className="divide-y">{items.map(i=><tr key={i.id} className={selected===i.id?"bg-blue-50":""}><td className="px-4 py-3"><strong>{i.item_name}</strong><p className="text-xs text-slate-500">{i.sku}</p></td><td className="px-4 py-3">{Number(i.current_stock).toLocaleString()} {i.unit}</td><td className="px-4 py-3">{money(Number(i.sale_price))}</td><td className="px-4 py-3">{money(Number(i.minimum_sale_price||0))}</td><td className="px-4 py-3"><button onClick={()=>setSelected(i.id)} className="rounded border px-2 py-1 text-xs">Manage</button></td></tr>)}{!items.length&&<tr><td colSpan={5} className="p-6 text-center text-slate-500">No inventory items in this branch.</td></tr>}</tbody></table></div></div>
    <div className="space-y-4 xl:col-span-2">
     <div className="rounded-xl border bg-white p-5"><h4 className="font-semibold">Selected material</h4>{current?<><p className="mt-2 font-medium">{current.item_name}</p><p className="text-xs text-slate-500">{current.sku} · {Number(current.current_stock).toLocaleString()} {current.unit} available</p></>:<p className="mt-3 text-sm text-slate-500">Select a material from the price book.</p>}</div>
     {(canManagePrice||canManagePolicy)&&current&&<>{canManagePrice&&<form onSubmit={savePrice} className="space-y-3 rounded-xl border bg-white p-5"><h4 className="font-semibold">Change selling price</h4><label className="block text-xs text-slate-600">New price (AED)<input className={input+" mt-1"} type="number" min={current.minimum_sale_price||0} step="0.01" value={newPrice} onChange={e=>setNewPrice(e.target.value)}/></label><label className="block text-xs text-slate-600">Reason<input className={input+" mt-1"} value={reason} onChange={e=>setReason(e.target.value)} placeholder="Supplier cost change / promotion / approval reference"/></label><button disabled={saving} className="w-full rounded-lg bg-blue-600 px-4 py-2 text-sm font-semibold text-white disabled:opacity-50">Save selling price</button></form>}
     {canManagePolicy&&<form onSubmit={saveMinimum} className="space-y-3 rounded-xl border bg-white p-5"><h4 className="font-semibold">Set minimum permitted price</h4><label className="block text-xs text-slate-600">Minimum price (AED)<input className={input+" mt-1"} type="number" min="0" max={current.sale_price} step="0.01" value={minimum} onChange={e=>setMinimum(e.target.value)}/></label><label className="block text-xs text-slate-600">Policy reason<input className={input+" mt-1"} value={minimumReason} onChange={e=>setMinimumReason(e.target.value)} placeholder="Margin policy / owner approval"/></label><button disabled={saving} className="w-full rounded-lg border px-4 py-2 text-sm font-semibold disabled:opacity-50">Save minimum-price policy</button></form>}</>}
    </div>
   </div>
   <div className="overflow-hidden rounded-xl border bg-white"><div className="border-b px-5 py-4"><h4 className="font-semibold">Price change history</h4></div><div className="overflow-x-auto"><table className="w-full text-left text-sm"><thead className="bg-slate-50 text-xs uppercase text-slate-500"><tr><th className="px-4 py-3">Date</th><th className="px-4 py-3">Material</th><th className="px-4 py-3">Old price</th><th className="px-4 py-3">New price</th><th className="px-4 py-3">Reason</th></tr></thead><tbody className="divide-y">{history.map(h=><tr key={h.id}><td className="px-4 py-3 text-xs text-slate-500">{new Date(h.created_at).toLocaleString()}</td><td className="px-4 py-3">{items.find(i=>i.id===h.inventory_id)?.item_name||"Material"}</td><td className="px-4 py-3">{money(Number(h.old_sale_price))}</td><td className="px-4 py-3 font-semibold">{money(Number(h.new_sale_price))}</td><td className="px-4 py-3">{h.reason}</td></tr>)}{!history.length&&<tr><td colSpan={5} className="p-6 text-center text-slate-500">No price changes recorded.</td></tr>}</tbody></table></div></div>
  </>}
  <p className="text-xs text-slate-500">All price writes use database RPCs. The database verifies branch access, role permission, minimum-price limits and records an audit event. This screen does not update prices directly.</p>
 </section>;
}
