"use client";

import { FormEvent, useState } from "react";
import { PanelProps, StatusPill, STATUS_LABELS, dateTime } from "@/lib/shared";

type Complaint = {
  complaintId: string; title: string; description: string; category: string; status: string; priority: string;
  unitNumber: string | null; createdByName: string | null; createdAt: string; commentCount?: number;
  comments?: { commentId: string; body: string; authorName: string | null; createdAt: string }[];
};

const NEXT_STATUSES = ["assigned", "in_progress", "resolved", "closed", "reopened"];
const PRIORITY_LABELS: Record<string, string> = { low: "ઓછી", normal: "સામાન્ય", high: "વધુ", urgent: "તાત્કાલિક" };

export default function ComplaintsPanel({ api, busy, run, units }: PanelProps) {
  const [items, setItems] = useState<Complaint[]>([]);
  const [filter, setFilter] = useState("");
  const [selected, setSelected] = useState<Complaint | null>(null);
  const [comment, setComment] = useState("");
  const [form, setForm] = useState({ title: "", description: "", category: "Maintenance", priority: "normal", unitId: "" });

  const load = () => run(async () => {
    const data = await api(`/society/complaints?pageSize=100${filter ? `&status=${filter}` : ""}`);
    setItems(data.items);
  });

  const open = (id: string) => run(async () => setSelected(await api(`/society/complaints/${id}`)));

  const create = (e: FormEvent) => { e.preventDefault(); run(async () => {
    await api("/society/complaints", { method: "POST", body: JSON.stringify({ ...form, unitId: form.unitId || null }) });
    setForm({ ...form, title: "", description: "" });
    const data = await api("/society/complaints?pageSize=100"); setItems(data.items);
  }, "ફરિયાદ નોંધાઈ."); };

  const addComment = (e: FormEvent) => { e.preventDefault(); if (!selected) return; run(async () => {
    await api(`/society/complaints/${selected.complaintId}/comments`, { method: "POST", body: JSON.stringify({ body: comment }) });
    setComment(""); setSelected(await api(`/society/complaints/${selected.complaintId}`));
  }, "જવાબ ઉમેરાયો."); };

  const changeStatus = (status: string) => { if (!selected || !status) return; run(async () => {
    await api(`/society/complaints/${selected.complaintId}/status`, { method: "PATCH", body: JSON.stringify({ status }) });
    setSelected(await api(`/society/complaints/${selected.complaintId}`));
    const data = await api(`/society/complaints?pageSize=100${filter ? `&status=${filter}` : ""}`); setItems(data.items);
  }, "સ્ટેટસ બદલાયું."); };

  return <>
    <section className="panel">
      <div className="section-title"><h2>ફરિયાદો</h2><span>{items.length} shown</span></div>
      <div className="inline">
        <select value={filter} onChange={e => setFilter(e.target.value)} aria-label="Status filter">
          <option value="">બધી ફરિયાદો</option>
          {Object.keys(STATUS_LABELS).slice(0, 6).map(s => <option key={s} value={s}>{STATUS_LABELS[s]}</option>)}
        </select>
        <button className="secondary" onClick={load} disabled={busy}>Load</button>
      </div>
      <div className="table-wrap"><table><thead><tr><th>વિષય</th><th>ફ્લેટ</th><th>પ્રાથમિકતા</th><th>Status</th><th>તારીખ</th></tr></thead>
        <tbody>{items.map(c => <tr key={c.complaintId} className="clickable" onClick={() => open(c.complaintId)}>
          <td>{c.title}<div className="hint">{c.category} · {c.commentCount ?? 0} જવાબ</div></td><td>{c.unitNumber ?? "સામાન્ય વિસ્તાર"}</td>
          <td>{PRIORITY_LABELS[c.priority] ?? c.priority}</td><td><StatusPill value={c.status} /></td><td>{dateTime(c.createdAt)}</td></tr>)}
        {!items.length && <tr><td colSpan={5} className="empty">ફરિયાદો જોવા Load દબાવો.</td></tr>}</tbody></table></div>
    </section>

    {selected && <section className="panel">
      <div className="section-title"><h2>{selected.title}</h2><button className="secondary" onClick={() => setSelected(null)}>બંધ કરો</button></div>
      <p>{selected.description}</p>
      <p className="hint">{selected.unitNumber ?? "સામાન્ય વિસ્તાર"} · {selected.createdByName ?? "—"} · {dateTime(selected.createdAt)} · <StatusPill value={selected.status} /></p>
      <label>સ્ટેટસ બદલો</label>
      <select value="" onChange={e => changeStatus(e.target.value)} disabled={busy}>
        <option value="">પસંદ કરો…</option>
        {NEXT_STATUSES.filter(s => s !== selected.status).map(s => <option key={s} value={s}>{STATUS_LABELS[s]}</option>)}
      </select>
      <h3>જવાબો</h3>
      {(selected.comments ?? []).map(c => <div key={c.commentId} className="comment"><strong>{c.authorName ?? "—"}</strong> <span className="hint">{dateTime(c.createdAt)}</span><p>{c.body}</p></div>)}
      {!selected.comments?.length && <p className="hint">હજુ કોઈ જવાબ નથી.</p>}
      <form onSubmit={addComment}>
        <label>જવાબ લખો</label><textarea value={comment} onChange={e => setComment(e.target.value)} required maxLength={2000} />
        <button disabled={busy}>જવાબ મોકલો</button>
      </form>
    </section>}

    <section className="panel">
      <h2>નવી ફરિયાદ નોંધો</h2>
      <form onSubmit={create}>
        <label>વિષય</label><input value={form.title} onChange={e => setForm({ ...form, title: e.target.value })} required maxLength={180} placeholder="જેમ કે B વિંગની લિફ્ટ બંધ છે" />
        <label>વિગત</label><textarea value={form.description} onChange={e => setForm({ ...form, description: e.target.value })} required maxLength={4000} />
        <div className="inline">
          <div style={{ flex: 1 }}><label>પ્રકાર</label><select value={form.category} onChange={e => setForm({ ...form, category: e.target.value })}>
            {["Maintenance", "Plumbing", "Electrical", "Lift", "Security", "Cleaning", "Parking", "Other"].map(c => <option key={c}>{c}</option>)}</select></div>
          <div style={{ flex: 1 }}><label>પ્રાથમિકતા</label><select value={form.priority} onChange={e => setForm({ ...form, priority: e.target.value })}>
            {Object.entries(PRIORITY_LABELS).map(([k, v]) => <option key={k} value={k}>{v}</option>)}</select></div>
          <div style={{ flex: 1 }}><label>ફ્લેટ</label><select value={form.unitId} onChange={e => setForm({ ...form, unitId: e.target.value })}>
            <option value="">સામાન્ય વિસ્તાર</option>{units.filter(u => u.status === "active").map(u => <option key={u.unitId} value={u.unitId}>{u.unitNumber}</option>)}</select></div>
        </div>
        <button disabled={busy}>ફરિયાદ નોંધો</button>
      </form>
    </section>
  </>;
}
