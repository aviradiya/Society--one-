"use client";

import { FormEvent, useState } from "react";
import { PanelProps, StatusPill, STATUS_LABELS, dateTime } from "@/lib/shared";

type Complaint = {
  complaintId: string; title: string; description: string; category: string; status: string; priority: string;
  unitNumber: string | null; createdByName: string | null; isAnonymous?: boolean; createdAt: string; commentCount?: number;
  comments?: { commentId: string; body: string; authorName: string | null; createdAt: string }[];
};

const COMPLAINT_STATUSES = ["open", "assigned", "in_progress", "resolved", "closed", "reopened"];
const NEXT_STATUSES = ["assigned", "in_progress", "resolved", "closed", "reopened"];
const PRIORITY_LABELS: Record<string, string> = { low: "Low", normal: "Normal", high: "High", urgent: "Urgent" };

export default function ComplaintsPanel({ api, busy, run, units }: PanelProps) {
  const [items, setItems] = useState<Complaint[]>([]);
  const [filter, setFilter] = useState("");
  const [selected, setSelected] = useState<Complaint | null>(null);
  const [comment, setComment] = useState("");
  const [form, setForm] = useState({ title: "", description: "", category: "Maintenance", priority: "normal", unitId: "" });

  const reload = async () => setItems((await api(`/society/complaints?pageSize=100${filter ? `&status=${filter}` : ""}`)).items);
  const load = () => run(reload);
  const open = (id: string) => run(async () => setSelected(await api(`/society/complaints/${id}`)));

  const create = (e: FormEvent) => { e.preventDefault(); run(async () => {
    await api("/society/complaints", { method: "POST", body: JSON.stringify({ ...form, unitId: form.unitId || null }) });
    setForm({ ...form, title: "", description: "" });
    await reload();
  }, "Complaint recorded."); };

  const addComment = (e: FormEvent) => { e.preventDefault(); if (!selected) return; run(async () => {
    await api(`/society/complaints/${selected.complaintId}/comments`, { method: "POST", body: JSON.stringify({ body: comment }) });
    setComment(""); setSelected(await api(`/society/complaints/${selected.complaintId}`));
  }, "Reply added."); };

  const changeStatus = (status: string) => { if (!selected || !status) return; run(async () => {
    await api(`/society/complaints/${selected.complaintId}/status`, { method: "PATCH", body: JSON.stringify({ status }) });
    setSelected(await api(`/society/complaints/${selected.complaintId}`));
    await reload();
  }, "Status updated."); };

  return <>
    <section className="panel">
      <div className="section-title"><h2>Complaints</h2><span>{items.length} shown</span></div>
      <div className="inline">
        <select value={filter} onChange={e => setFilter(e.target.value)} aria-label="Status filter">
          <option value="">All complaints</option>
          {COMPLAINT_STATUSES.map(s => <option key={s} value={s}>{STATUS_LABELS[s]}</option>)}
        </select>
        <button className="secondary" onClick={load} disabled={busy}>Load</button>
      </div>
      <div className="table-wrap"><table><thead><tr><th>Subject</th><th>Flat</th><th>Priority</th><th>Status</th><th>Raised</th></tr></thead>
        <tbody>{items.map(c => <tr key={c.complaintId} className="clickable" onClick={() => open(c.complaintId)}>
          <td>{c.title}<div className="hint">{c.category} · {c.commentCount ?? 0} replies</div></td><td>{c.isAnonymous ? "Anonymous" : c.unitNumber ?? "Common area"}</td>
          <td>{PRIORITY_LABELS[c.priority] ?? c.priority}</td><td><StatusPill value={c.status} /></td><td>{dateTime(c.createdAt)}</td></tr>)}
        {!items.length && <tr><td colSpan={5} className="empty">Press Load to see complaints.</td></tr>}</tbody></table></div>
    </section>

    {selected && <section className="panel">
      <div className="section-title"><h2>{selected.title}</h2><button className="secondary" onClick={() => setSelected(null)}>Close</button></div>
      <p>{selected.description}</p>
      <p className="hint">{selected.isAnonymous ? "Anonymous member" : `${selected.unitNumber ?? "Common area"} · ${selected.createdByName ?? "—"}`} · {dateTime(selected.createdAt)} · <StatusPill value={selected.status} /></p>
      <label>Change status</label>
      <select value="" onChange={e => changeStatus(e.target.value)} disabled={busy}>
        <option value="">Choose…</option>
        {NEXT_STATUSES.filter(s => s !== selected.status).map(s => <option key={s} value={s}>{STATUS_LABELS[s]}</option>)}
      </select>
      <h3>Replies</h3>
      {(selected.comments ?? []).map(c => <div key={c.commentId} className="comment"><strong>{c.authorName ?? "—"}</strong> <span className="hint">{dateTime(c.createdAt)}</span><p>{c.body}</p></div>)}
      {!selected.comments?.length && <p className="hint">No replies yet.</p>}
      <form onSubmit={addComment}>
        <label>Write a reply</label><textarea value={comment} onChange={e => setComment(e.target.value)} required maxLength={2000} />
        <button disabled={busy}>Send reply</button>
      </form>
    </section>}

    <section className="panel">
      <h2>Record a complaint</h2>
      <form onSubmit={create}>
        <label>Subject</label><input value={form.title} onChange={e => setForm({ ...form, title: e.target.value })} required maxLength={180} placeholder="e.g. B wing lift not working" />
        <label>Details</label><textarea value={form.description} onChange={e => setForm({ ...form, description: e.target.value })} required maxLength={4000} />
        <div className="inline">
          <div style={{ flex: 1 }}><label>Category</label><select value={form.category} onChange={e => setForm({ ...form, category: e.target.value })}>
            {["Maintenance", "Plumbing", "Electrical", "Lift", "Security", "Cleaning", "Parking", "Other"].map(c => <option key={c}>{c}</option>)}</select></div>
          <div style={{ flex: 1 }}><label>Priority</label><select value={form.priority} onChange={e => setForm({ ...form, priority: e.target.value })}>
            {Object.entries(PRIORITY_LABELS).map(([k, v]) => <option key={k} value={k}>{v}</option>)}</select></div>
          <div style={{ flex: 1 }}><label>Flat</label><select value={form.unitId} onChange={e => setForm({ ...form, unitId: e.target.value })}>
            <option value="">Common area</option>{units.filter(u => u.status === "active").map(u => <option key={u.unitId} value={u.unitId}>{u.unitNumber}</option>)}</select></div>
        </div>
        <button disabled={busy}>Record complaint</button>
      </form>
    </section>
  </>;
}
