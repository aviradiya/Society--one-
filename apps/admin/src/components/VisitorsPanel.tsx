"use client";

import { FormEvent, useState } from "react";
import { PanelProps, StatusPill, dateTime, todayIso } from "@/lib/shared";

type Visitor = {
  visitorId: string; visitorName: string; phone: string | null; visitorType: string; purpose: string | null;
  unitNumber: string | null; approvalStatus: string; entryAt: string; exitAt: string | null; enteredByName: string | null; hasPhoto?: boolean;
};

const TYPES: Record<string, string> = { guest: "Guest", delivery: "Delivery", cab: "Cab", service: "Service / worker", other: "Other" };

export default function VisitorsPanel({ api, fetchObjectUrl, busy, run, units }: PanelProps) {
  const [items, setItems] = useState<Visitor[]>([]);
  const [date, setDate] = useState(todayIso());
  const [insideOnly, setInsideOnly] = useState(false);
  const [form, setForm] = useState({ visitorName: "", phone: "+91", visitorType: "guest", purpose: "", unitId: "" });
  const [pass, setPass] = useState({ code: "", visitorName: "" });
  const [photoUrl, setPhotoUrl] = useState<string | null>(null);

  const showPhoto = (id: string) => run(async () => {
    if (photoUrl) URL.revokeObjectURL(photoUrl);
    setPhotoUrl(await fetchObjectUrl(`/society/visitors/${id}/photo`));
  });

  const reload = async () => {
    const q = insideOnly ? "inside=true" : `date=${date}`;
    setItems((await api(`/society/visitors?${q}&pageSize=100`)).items);
  };
  const load = () => run(reload);

  const record = (e: FormEvent) => { e.preventDefault(); run(async () => {
    await api("/society/visitors", { method: "POST", body: JSON.stringify({ ...form, phone: form.phone.replace(/\s+/g, "") }) });
    setForm({ visitorName: "", phone: "+91", visitorType: "guest", purpose: "", unitId: form.unitId });
    await reload();
  }, "Visitor recorded. Waiting for the flat's approval."); };

  const redeem = (e: FormEvent) => { e.preventDefault(); run(async () => {
    await api("/society/visitors/passes/redeem", { method: "POST", body: JSON.stringify(pass) });
    setPass({ code: "", visitorName: "" });
    await reload();
  }, "Pass is valid. Let the guest in."); };

  const decide = (id: string, decision: "approved" | "rejected") =>
    run(async () => { await api(`/society/visitors/${id}/decision`, { method: "PATCH", body: JSON.stringify({ decision }) }); await reload(); },
      decision === "approved" ? "Approved." : "Denied.");

  const exit = (id: string) => run(async () => { await api(`/society/visitors/${id}/exit`, { method: "PATCH" }); await reload(); }, "Exit recorded.");

  return <>
    <section className="panel">
      <h2>New visitor at the gate</h2>
      <form onSubmit={record}>
        <div className="inline">
          <div style={{ flex: 2 }}><label>Name</label><input value={form.visitorName} onChange={e => setForm({ ...form, visitorName: e.target.value })} required maxLength={160} /></div>
          <div style={{ flex: 2 }}><label>Mobile</label><input value={form.phone} onChange={e => setForm({ ...form, phone: e.target.value })} placeholder="+919876543210" required pattern="\+[1-9][0-9 ]{9,16}" /></div>
        </div>
        <div className="inline">
          <div style={{ flex: 1 }}><label>Type</label><select value={form.visitorType} onChange={e => setForm({ ...form, visitorType: e.target.value })}>
            {Object.entries(TYPES).map(([k, v]) => <option key={k} value={k}>{v}</option>)}</select></div>
          <div style={{ flex: 1 }}><label>Flat / house</label><select value={form.unitId} onChange={e => setForm({ ...form, unitId: e.target.value })} required>
            <option value="">Choose flat</option>{units.filter(u => u.status === "active").map(u => <option key={u.unitId} value={u.unitId}>{u.unitNumber}</option>)}</select></div>
        </div>
        <label>Purpose</label><input value={form.purpose} onChange={e => setForm({ ...form, purpose: e.target.value })} maxLength={240} required placeholder="e.g. Plumber, Amazon parcel, meeting family" />
        <button disabled={busy}>Record and ask the flat</button>
      </form>
    </section>

    <section className="panel">
      <h2>Check a guest pass</h2>
      <form onSubmit={redeem}>
        <div className="inline">
          <div style={{ flex: 1 }}><label>6-digit code</label><input value={pass.code} onChange={e => setPass({ ...pass, code: e.target.value.replace(/\D/g, "").slice(0, 6) })} inputMode="numeric" required /></div>
          <div style={{ flex: 2 }}><label>Guest name</label><input value={pass.visitorName} onChange={e => setPass({ ...pass, visitorName: e.target.value })} required maxLength={160} /></div>
        </div>
        <button disabled={busy || pass.code.length !== 6}>Check code</button>
      </form>
    </section>

    <section className="panel">
      <div className="section-title"><h2>Visitor register</h2><span>{items.length} shown</span></div>
      <div className="inline">
        <input type="date" value={date} onChange={e => setDate(e.target.value)} disabled={insideOnly} />
        <label className="check"><input type="checkbox" checked={insideOnly} onChange={e => setInsideOnly(e.target.checked)} /> Inside now only</label>
        <button className="secondary" onClick={load} disabled={busy}>Load</button>
      </div>
      <div className="table-wrap"><table><thead><tr><th>Name</th><th>Flat</th><th>Type</th><th>Status</th><th>In</th><th>Out</th><th></th></tr></thead>
        <tbody>{items.map(v => <tr key={v.visitorId}>
          <td>{v.visitorName}<div className="hint">{v.phone ?? ""}{v.purpose ? ` · ${v.purpose}` : ""}</div></td>
          <td>{v.unitNumber ?? "—"}</td><td>{TYPES[v.visitorType] ?? v.visitorType}</td><td><StatusPill value={v.approvalStatus} /></td>
          <td>{dateTime(v.entryAt)}</td><td>{dateTime(v.exitAt)}</td>
          <td className="actions">
            {v.approvalStatus === "pending" && <><button className="secondary" disabled={busy} onClick={() => decide(v.visitorId, "approved")}>Approve</button>
              <button className="secondary" disabled={busy} onClick={() => decide(v.visitorId, "rejected")}>Deny</button></>}
            {v.hasPhoto && <button className="secondary" disabled={busy} onClick={() => showPhoto(v.visitorId)}>Photo</button>}
            {!v.exitAt && <button className="secondary" disabled={busy} onClick={() => exit(v.visitorId)}>Mark exit</button>}
          </td></tr>)}
        {!items.length && <tr><td colSpan={7} className="empty">Press Load to see visitors.</td></tr>}</tbody></table></div>
      {photoUrl && <div className="secret"><img src={photoUrl} alt="Visitor photo" style={{ maxWidth: "100%", maxHeight: 360, borderRadius: 10 }} />
        <button className="secondary" onClick={() => { URL.revokeObjectURL(photoUrl); setPhotoUrl(null); }}>Close</button></div>}
    </section>
  </>;
}
