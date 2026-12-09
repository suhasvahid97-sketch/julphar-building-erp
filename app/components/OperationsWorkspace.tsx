"use client";

import { useCallback, useEffect, useState } from "react";
import { supabase } from "../../lib/supabase";

type Employee = {
  id: string;
  employee_code: string;
  full_name: string;
  job_role: string;
  employment_status: string;
  profile_id: string | null;
};
type ProfileOption = { id: string; full_name: string; email: string; };
type Task = {
  id: string;
  task_number: string;
  task_type: string;
  title: string;
  assigned_employee_id: string | null;
  status: string;
  scheduled_for: string | null;
  destination: string | null;
  cost_aed: number;
};
type Attendance = {
  id: string;
  employee_id: string;
  work_date: string;
  check_in_at: string | null;
  check_out_at: string | null;
  attendance_status: string;
};
type Leave = {
  id: string;
  employee_id: string;
  leave_type: string;
  start_date: string;
  end_date: string;
  status: string;
  reason: string | null;
};

const field = "w-full rounded-lg border border-slate-200 px-3 py-2 text-sm";
const roleOptions = ["SALES", "BILLING", "STOCK_IN", "WAREHOUSE", "DRIVER", "CLEANER", "BRANCH_MANAGER", "OTHER"];

export default function OperationsWorkspace({ storeId, profileId }: { storeId: string; profileId: string }) {
  const [employees, setEmployees] = useState<Employee[]>([]);
  const [profileOptions, setProfileOptions] = useState<ProfileOption[]>([]);
  const [canManageEmployees, setCanManageEmployees] = useState(false);
  const [canManageTasks, setCanManageTasks] = useState(false);
  const [canApproveLeave, setCanApproveLeave] = useState(false);
  const [tasks, setTasks] = useState<Task[]>([]);
  const [attendance, setAttendance] = useState<Attendance[]>([]);
  const [leave, setLeave] = useState<Leave[]>([]);
  const [name, setName] = useState("");
  const [code, setCode] = useState("");
  const [job, setJob] = useState("SALES");
  const [phone, setPhone] = useState("");
  const [employeeLink, setEmployeeLink] = useState("");
  const [taskType, setTaskType] = useState("DELIVERY");
  const [taskTitle, setTaskTitle] = useState("");
  const [taskAssignee, setTaskAssignee] = useState("");
  const [taskDestination, setTaskDestination] = useState("");
  const [taskCost, setTaskCost] = useState("0");
  const [leaveEmployee, setLeaveEmployee] = useState("");
  const [leaveType, setLeaveType] = useState("ANNUAL");
  const [leaveStart, setLeaveStart] = useState("");
  const [leaveEnd, setLeaveEnd] = useState("");
  const [leaveReason, setLeaveReason] = useState("");
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");

  const load = useCallback(async () => {
    if (!storeId) return;
    setLoading(true);
    setError("");
    const [e, t, a, l, empPerm, taskPerm, leavePerm] = await Promise.all([
      supabase.from("employees").select("id,employee_code,full_name,job_role,employment_status,profile_id").eq("store_id", storeId).order("full_name"),
      supabase.from("operational_tasks").select("id,task_number,task_type,title,assigned_employee_id,status,scheduled_for,destination,cost_aed").eq("store_id", storeId).order("created_at", { ascending: false }).limit(100),
      supabase.from("employee_attendance").select("id,employee_id,work_date,check_in_at,check_out_at,attendance_status").eq("store_id", storeId).eq("work_date", new Date().toISOString().slice(0, 10)).order("created_at", { ascending: false }),
      supabase.from("employee_leave_requests").select("id,employee_id,leave_type,start_date,end_date,status,reason").eq("store_id", storeId).order("created_at", { ascending: false }).limit(100),
      supabase.rpc("jbm_has_permission", { p_store_id: storeId, p_permission_key: "employees_manage" }),
      supabase.rpc("jbm_has_permission", { p_store_id: storeId, p_permission_key: "tasks_manage" }),
      supabase.rpc("jbm_has_permission", { p_store_id: storeId, p_permission_key: "leave_approve" }),
    ]);
    const firstError = e.error || t.error || a.error || l.error || empPerm.error || taskPerm.error || leavePerm.error;
    if (firstError) setError(firstError.message);
    setEmployees((e.data || []) as Employee[]);
    setTasks((t.data || []) as Task[]);
    setAttendance((a.data || []) as Attendance[]);
    setLeave((l.data || []) as Leave[]);
    if (empPerm.data === true) {
      const { data: profiles, error: profileError } = await supabase
        .from("profiles")
        .select("id,full_name,email")
        .eq("assigned_store_id", storeId)
        .order("full_name");
      if (profileError) setError(profileError.message);
      setProfileOptions((profiles || []) as ProfileOption[]);
    } else {
      setProfileOptions([]);
    }
    setCanManageEmployees(empPerm.data === true);
    setCanManageTasks(taskPerm.data === true);
    setCanApproveLeave(leavePerm.data === true);
    const linkedEmployee = (e.data || []).find((employee) => employee.profile_id === profileId);
    if (!canApproveLeave && linkedEmployee) setLeaveEmployee(linkedEmployee.id);
    else if (!leaveEmployee && e.data?.[0]) setLeaveEmployee(e.data[0].id);
    if (!taskAssignee && e.data?.[0]) setTaskAssignee(e.data[0].id);
    setLoading(false);
  }, [storeId, leaveEmployee, taskAssignee]);

  useEffect(() => { void load(); }, [load]);

  async function addEmployee(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!name.trim() || !code.trim()) return setError("Employee name and employee code are required.");
    setSaving(true); setError(""); setNotice("");
    const { error: insertError } = await supabase.from("employees").insert({
      store_id: storeId, employee_code: code.trim().toUpperCase(), full_name: name.trim(),
      phone: phone.trim() || null, job_role: job, profile_id: employeeLink || null,
      created_by: profileId,
    });
    if (insertError) setError(insertError.message);
    else { setName(""); setCode(""); setPhone(""); setEmployeeLink(""); setNotice("Employee record created."); await load(); }
    setSaving(false);
  }

  async function addTask(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!taskTitle.trim()) return setError("Enter a task title.");
    setSaving(true); setError(""); setNotice("");
    const serial = `OPS-${new Intl.DateTimeFormat("en-CA", { timeZone: "Asia/Dubai", year: "numeric", month: "2-digit", day: "2-digit" }).format(new Date()).replaceAll("-","")}-${Math.random().toString(36).slice(2,7).toUpperCase()}`;
    const { data, error: insertError } = await supabase.from("operational_tasks").insert({
      store_id: storeId, task_number: serial, task_type: taskType, title: taskTitle.trim(),
      assigned_employee_id: taskAssignee || null, destination: taskDestination.trim() || null,
      cost_aed: Number(taskCost) || 0, created_by: profileId,
      status: taskAssignee ? "ASSIGNED" : "OPEN",
    }).select("id").single();
    if (insertError) setError(insertError.message);
    else {
      if (data?.id) await supabase.from("operational_task_events").insert({ task_id: data.id, event_type: "CREATED", note: "Task created", created_by: profileId });
      setTaskTitle(""); setTaskDestination(""); setTaskCost("0"); setNotice("Task created and assigned."); await load();
    }
    setSaving(false);
  }

  async function updateTask(task: Task, status: "IN_PROGRESS" | "COMPLETED") {
    setError(""); setNotice("");
    const { error: rpcError } = await supabase.rpc("jbm_update_assigned_task", {
      p_task_id: task.id, p_new_status: status, p_note: null,
    });
    if (rpcError) setError(rpcError.message);
    else { setNotice(`${task.task_number} updated.`); await load(); }
  }

  async function punch(_employee: Employee, type: "IN" | "OUT") {
    setError(""); setNotice("");
    const { error: rpcError } = await supabase.rpc("jbm_record_my_attendance", {
      p_action: type,
    });
    if (rpcError) setError(rpcError.message);
    else { setNotice(type === "IN" ? "Attendance check-in recorded." : "Attendance check-out recorded."); await load(); }
  }

  async function requestLeave(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!leaveEmployee || !leaveStart || !leaveEnd) return setError("Choose an employee and leave dates.");
    setError(""); setNotice(""); setSaving(true);
    const { error: leaveError } = await supabase.from("employee_leave_requests").insert({
      store_id: storeId, employee_id: leaveEmployee, leave_type: leaveType,
      start_date: leaveStart, end_date: leaveEnd, reason: leaveReason.trim() || null,
    });
    if (leaveError) setError(leaveError.message);
    else { setLeaveReason(""); setNotice("Leave request submitted."); await load(); }
    setSaving(false);
  }

  async function reviewLeave(id: string, status: "APPROVED" | "REJECTED") {
    const { error: reviewError } = await supabase.from("employee_leave_requests").update({
      status, reviewed_by: profileId, reviewed_at: new Date().toISOString(),
    }).eq("id", id);
    if (reviewError) setError(reviewError.message);
    else { setNotice(`Leave request ${status.toLowerCase()}.`); await load(); }
  }

  const today = new Intl.DateTimeFormat("en-CA", { timeZone: "Asia/Dubai", year: "numeric", month: "2-digit", day: "2-digit" }).format(new Date());
  const myEmployee = employees.find((employee) => employee.profile_id === profileId);
  const myTasks = tasks.filter((task) => task.assigned_employee_id === myEmployee?.id);
  const todayAttendance = attendance.find((row) => row.employee_id === myEmployee?.id);

  return (
    <section className="space-y-6">
      <div className="flex flex-wrap items-end justify-between gap-3">
        <div><h3 className="text-lg font-bold">Employees & Operations</h3><p className="text-sm text-slate-500">Staff directory, attendance, transport, delivery and cleaning work queues.</p></div>
        <button onClick={() => void load()} className="rounded-lg border border-slate-200 px-3 py-2 text-xs font-semibold">Refresh</button>
      </div>
      {error && <p className="rounded-lg border border-red-200 bg-red-50 p-3 text-sm text-red-700">{error}</p>}
      {notice && <p className="rounded-lg border border-emerald-200 bg-emerald-50 p-3 text-sm text-emerald-700">{notice}</p>}
      {loading ? <p className="text-sm text-slate-500">Loading branch operations…</p> : (
        <>
          <div className="grid gap-4 sm:grid-cols-4">
            <div className="rounded-xl border bg-white p-4"><p className="text-xs text-slate-500">Employees</p><p className="mt-2 text-2xl font-bold">{employees.filter(e => e.employment_status === "ACTIVE").length}</p></div>
            <div className="rounded-xl border bg-white p-4"><p className="text-xs text-slate-500">Open work orders</p><p className="mt-2 text-2xl font-bold">{tasks.filter(t => ["OPEN","ASSIGNED","IN_PROGRESS"].includes(t.status)).length}</p></div>
            <div className="rounded-xl border bg-white p-4"><p className="text-xs text-slate-500">Present today</p><p className="mt-2 text-2xl font-bold">{attendance.filter(a => a.attendance_status === "PRESENT").length}</p></div>
            <div className="rounded-xl border bg-white p-4"><p className="text-xs text-slate-500">Pending leave</p><p className="mt-2 text-2xl font-bold">{leave.filter(l => l.status === "PENDING").length}</p></div>
          </div>

          {myEmployee && <div className="rounded-xl border border-blue-200 bg-blue-50 p-5">
            <div className="flex flex-wrap items-center justify-between gap-3"><div><h4 className="font-semibold">My attendance · {myEmployee.full_name}</h4><p className="text-xs text-slate-600">{today} · {todayAttendance?.check_in_at ? `Checked in ${new Date(todayAttendance.check_in_at).toLocaleTimeString()}` : "Not checked in"}</p></div>
              <div className="flex gap-2"><button disabled={Boolean(todayAttendance?.check_in_at)} onClick={() => void punch(myEmployee,"IN")} className="rounded-lg bg-blue-600 px-3 py-2 text-xs font-semibold text-white disabled:opacity-40">Check in</button><button disabled={!todayAttendance?.check_in_at || Boolean(todayAttendance?.check_out_at)} onClick={() => void punch(myEmployee,"OUT")} className="rounded-lg border border-blue-300 px-3 py-2 text-xs font-semibold disabled:opacity-40">Check out</button></div>
            </div>
          </div>}

          <div className="grid gap-5 xl:grid-cols-2">
            <form onSubmit={addEmployee} className="space-y-3 rounded-xl border bg-white p-5">
              <h4 className="font-semibold">Add employee</h4>
              <div className="grid gap-3 sm:grid-cols-2"><input className={field} placeholder="Employee code" value={code} onChange={e=>setCode(e.target.value)} required/><input className={field} placeholder="Full name" value={name} onChange={e=>setName(e.target.value)} required/></div>
              <div className="grid gap-3 sm:grid-cols-2"><select className={field} value={job} onChange={e=>setJob(e.target.value)}>{roleOptions.map(r=><option key={r}>{r}</option>)}</select><input className={field} placeholder="Phone" value={phone} onChange={e=>setPhone(e.target.value)}/></div>
              <select className={field} value={employeeLink} onChange={e=>setEmployeeLink(e.target.value)}><option value="">No ERP login linked</option>{profileOptions.map(p=><option key={p.id} value={p.id}>{p.full_name} · {p.email}</option>)}</select>
              <p className="text-xs text-slate-500">Link an ERP login later from Admin & Permissions. Job role does not automatically grant system permissions.</p>
              <button disabled={saving || !canManageEmployees} className="rounded-lg bg-slate-900 px-4 py-2 text-sm font-semibold text-white disabled:opacity-50">{canManageEmployees ? "Save employee" : "Employee management permission required"}</button>
            </form>

            <form onSubmit={addTask} className="space-y-3 rounded-xl border bg-white p-5">
              <h4 className="font-semibold">Create work order</h4>
              <div className="grid gap-3 sm:grid-cols-2"><select className={field} value={taskType} onChange={e=>setTaskType(e.target.value)}><option value="DELIVERY">Delivery</option><option value="TRANSPORT">Transport</option><option value="CLEANING">Cleaning</option><option value="MAINTENANCE">Maintenance</option><option value="LOADING">Loading</option><option value="OTHER">Other</option></select><select className={field} value={taskAssignee} onChange={e=>setTaskAssignee(e.target.value)}><option value="">Unassigned</option>{employees.map(e=><option key={e.id} value={e.id}>{e.full_name} · {e.job_role}</option>)}</select></div>
              <input className={field} placeholder="Task title / customer reference" value={taskTitle} onChange={e=>setTaskTitle(e.target.value)} required/>
              <div className="grid gap-3 sm:grid-cols-2"><input className={field} placeholder="Destination / location" value={taskDestination} onChange={e=>setTaskDestination(e.target.value)}/><input className={field} type="number" min="0" step="0.01" placeholder="Cost (AED)" value={taskCost} onChange={e=>setTaskCost(e.target.value)}/></div>
              <button disabled={saving || !canManageTasks} className="rounded-lg bg-blue-600 px-4 py-2 text-sm font-semibold text-white disabled:opacity-50">{canManageTasks ? "Create task" : "Task management permission required"}</button>
            </form>
          </div>

          <div className="overflow-hidden rounded-xl border bg-white">
            <div className="border-b px-5 py-4"><h4 className="font-semibold">Branch work queue</h4></div>
            <div className="overflow-x-auto"><table className="w-full text-left text-sm"><thead className="bg-slate-50 text-xs uppercase text-slate-500"><tr><th className="px-4 py-3">Task</th><th className="px-4 py-3">Assigned to</th><th className="px-4 py-3">Destination</th><th className="px-4 py-3">Status</th><th className="px-4 py-3">Update</th></tr></thead><tbody className="divide-y">
              {tasks.map(task=>{const assignee=employees.find(e=>e.id===task.assigned_employee_id);const mine=task.assigned_employee_id===myEmployee?.id;return <tr key={task.id}><td className="px-4 py-3"><strong>{task.task_number}</strong><p className="text-xs text-slate-500">{task.task_type} · {task.title}</p></td><td className="px-4 py-3">{assignee?.full_name || "Unassigned"}</td><td className="px-4 py-3">{task.destination || "—"}</td><td className="px-4 py-3">{task.status}</td><td className="px-4 py-3">{mine && task.status==="ASSIGNED" && <button onClick={()=>void updateTask(task,"IN_PROGRESS")} className="rounded border px-2 py-1 text-xs">Start</button>}{mine && task.status==="IN_PROGRESS" && <button onClick={()=>void updateTask(task,"COMPLETED")} className="rounded border px-2 py-1 text-xs">Complete</button>}</td></tr>;})}
              {!tasks.length && <tr><td colSpan={5} className="p-6 text-center text-sm text-slate-500">No tasks recorded in this branch.</td></tr>}
            </tbody></table></div>
          </div>

          <div className="grid gap-5 xl:grid-cols-2">
            <form onSubmit={requestLeave} className="space-y-3 rounded-xl border bg-white p-5">
              <h4 className="font-semibold">Leave request</h4>
              {canApproveLeave ? <select className={field} value={leaveEmployee} onChange={e=>setLeaveEmployee(e.target.value)}>{employees.map(e=><option key={e.id} value={e.id}>{e.full_name}</option>)}</select> : <div className={field+" bg-slate-50"}>{myEmployee?.full_name || "Your employee profile is not linked yet."}</div>}
              <div className="grid gap-3 sm:grid-cols-3"><select className={field} value={leaveType} onChange={e=>setLeaveType(e.target.value)}><option value="ANNUAL">Annual</option><option value="SICK">Sick</option><option value="EMERGENCY">Emergency</option><option value="UNPAID">Unpaid</option><option value="OTHER">Other</option></select><input className={field} type="date" value={leaveStart} onChange={e=>setLeaveStart(e.target.value)} required/><input className={field} type="date" value={leaveEnd} onChange={e=>setLeaveEnd(e.target.value)} required/></div>
              <input className={field} placeholder="Reason" value={leaveReason} onChange={e=>setLeaveReason(e.target.value)}/>
              <button disabled={saving} className="rounded-lg bg-slate-900 px-4 py-2 text-sm font-semibold text-white">Submit leave</button>
            </form>
            <div className="rounded-xl border bg-white p-5"><h4 className="font-semibold">Leave requests</h4><div className="mt-3 space-y-2">{leave.map(item=><div key={item.id} className="rounded-lg border p-3 text-sm"><div className="flex justify-between"><strong>{employees.find(e=>e.id===item.employee_id)?.full_name || "Employee"}</strong><span>{item.status}</span></div><p className="text-xs text-slate-500">{item.leave_type} · {item.start_date} to {item.end_date}</p>{item.reason && <p className="mt-1 text-xs">{item.reason}</p>}{canApproveLeave && item.status==="PENDING" && <div className="mt-2 flex gap-2"><button onClick={()=>void reviewLeave(item.id,"APPROVED")} className="rounded bg-emerald-600 px-2 py-1 text-xs text-white">Approve</button><button onClick={()=>void reviewLeave(item.id,"REJECTED")} className="rounded border px-2 py-1 text-xs">Reject</button></div>}</div>)}{!leave.length && <p className="text-sm text-slate-500">No leave requests.</p>}</div></div>
          </div>
        </>
      )}
    </section>
  );
}
