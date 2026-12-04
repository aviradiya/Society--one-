"use client";

import { FormEvent, useState } from "react";
import { PanelProps, dateTime } from "@/lib/shared";

type Notice = {
  noticeId: string; title: string; body: string; priority: string;
  publishedAt: string | null; expiresAt: string | null; createdByName: string | null; createdAt: string;
};

const PRIORITY: Record<string, string> = { normal: "સામાન્ય", important: "મહત્વની", emergency: "ઇમરજન્સી" };

function noticeState(n: Notice) {
  const now = Date.now();
  if (!n.publishedAt) return "draft";
  if (n.expiresAt && new Date(n.expiresAt).getTime() <= now) return "expired";
  return "live";
}

export default function NoticesPanel({ api, busy, run }: PanelProps) {
  const [items, setItems] = useState<Notice[]>([]);
  const [form, setForm] = useState({ title: "", body: "", priority: "normal", publish: true, expiresOn: "" });

  const reload = async () => setItems((await api("/society/notices?includeAll=true&pageSize=100")).items);
  const load = () => run(reload);

  const create = (e: FormEvent) => { e.preventDefault(); run(async () => {
    await api("/society/notices", { method: "POST", body: JSON.stringify({
      title: form.title, body: form.body, priority: form.priority, publish: form.publish,
      expiresAt: form.expiresOn ? new Date(`${form.expiresOn}T23:59:59`).toISOString() : null,
    }) });
    setForm({ title: "", body: "", priority: "normal", publish: true, expiresOn: "" });
    await reload();
  }, form.publish ? "નોટિસ પ્રકાશિત થઈ." : "નોટિસ ડ્રાફ્ટમાં સાચવી."); };

  const publish = (id: string) => run(async () => { await api(`/society/notices/${id}/publish`, { method: "PATCH" }); await reload(); }, "નોટિસ પ્રકાશિત થઈ.");
  const withdraw = (id: string) => { if (!window.confirm("આ નોટિસ પાછી ખેંચવી છે?")) return;
    run(async () => { await api(`/society/notices/${id}/withdraw`, { method: "PATCH" }); await reload(); }, "નોટિસ પાછી ખેંચી."); };

  return <>
    <section className="panel">
      <h2>નવી નોટિસ</h2>
      <form onSubmit={create}>
        <label>શીર્ષક</label><input value={form.title} onChange={e => setForm({ ...form, title: e.target.value })} required maxLength={180} placeholder="જેમ કે કાલે સવારે 10 થી 2 પાણી બંધ" />
        <label>વિગત</label><textarea value={form.body} onChange={e => setForm({ ...form, body: e.target.value })} required maxLength={8000} />
        <div className="inline">
          <div style={{ flex: 1 }}><label>પ્રકાર</label><select value={form.priority} onChange={e => setForm({ ...form, priority: e.target.value })}>
            {Object.entries(PRIORITY).map(([k, v]) => <option key={k} value={k}>{v}</option>)}</select></div>
          <div style={{ flex: 1 }}><label>છેલ્લી તારીખ (વૈકલ્પિક)</label><input type="date" value={form.expiresOn} onChange={e => setForm({ ...form, expiresOn: e.target.value })} /></div>
        </div>
        <label className="check"><input type="checkbox" checked={form.publish} onChange={e => setForm({ ...form, publish: e.target.checked })} /> હમણાં જ બધા સભ્યોને બતાવો</label>
        <button disabled={busy}>{form.publish ? "નોટિસ પ્રકાશિત કરો" : "ડ્રાફ્ટ સાચવો"}</button>
      </form>
    </section>
    <section className="panel">
      <div className="section-title"><h2>બધી નોટિસ</h2><button className="secondary" onClick={load} disabled={busy}>Load</button></div>
      {items.map(n => { const state = noticeState(n); return <div key={n.noticeId} className={`notice ${n.priority}`}>
        <div className="section-title"><strong>{n.title}</strong>
          <span className={state === "live" ? "active" : "status"}>{state === "live" ? "ચાલુ" : state === "draft" ? "ડ્રાફ્ટ" : "પૂરી થઈ"}</span></div>
        <p>{n.body}</p>
        <p className="hint">{PRIORITY[n.priority]} · {n.createdByName ?? "—"} · {dateTime(n.publishedAt ?? n.createdAt)}{n.expiresAt ? ` · છેલ્લી: ${dateTime(n.expiresAt)}` : ""}</p>
        <div className="actions">
          {state === "draft" && <button className="secondary" disabled={busy} onClick={() => publish(n.noticeId)}>પ્રકાશિત કરો</button>}
          {state !== "expired" && <button className="secondary" disabled={busy} onClick={() => withdraw(n.noticeId)}>પાછી ખેંચો</button>}
        </div>
      </div>; })}
      {!items.length && <p className="empty">નોટિસ જોવા Load દબાવો.</p>}
    </section>
  </>;
}
