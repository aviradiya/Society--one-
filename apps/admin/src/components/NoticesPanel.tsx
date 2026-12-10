"use client";

import { FormEvent, useState } from "react";
import { PanelProps, dateTime } from "@/lib/shared";

type Notice = {
  noticeId: string; title: string; body: string; priority: string;
  publishedAt: string | null; expiresAt: string | null; createdByName: string | null; createdAt: string;
};

const PRIORITY: Record<string, string> = { normal: "Normal", important: "Important", emergency: "Emergency" };

function noticeState(n: Notice) {
  if (!n.publishedAt) return "draft";
  if (n.expiresAt && new Date(n.expiresAt).getTime() <= Date.now()) return "expired";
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
  }, form.publish ? "Notice published." : "Notice saved as draft."); };

  const publish = (id: string) => run(async () => { await api(`/society/notices/${id}/publish`, { method: "PATCH" }); await reload(); }, "Notice published.");
  const withdraw = (id: string) => { if (!window.confirm("Withdraw this notice?")) return;
    run(async () => { await api(`/society/notices/${id}/withdraw`, { method: "PATCH" }); await reload(); }, "Notice withdrawn."); };

  return <>
    <section className="panel">
      <h2>Post a notice</h2>
      <form onSubmit={create}>
        <label>Title</label><input value={form.title} onChange={e => setForm({ ...form, title: e.target.value })} required maxLength={180} placeholder="e.g. Water supply off tomorrow 10 am – 2 pm" />
        <label>Message</label><textarea value={form.body} onChange={e => setForm({ ...form, body: e.target.value })} required maxLength={8000} />
        <div className="inline">
          <div style={{ flex: 1 }}><label>Type</label><select value={form.priority} onChange={e => setForm({ ...form, priority: e.target.value })}>
            {Object.entries(PRIORITY).map(([k, v]) => <option key={k} value={k}>{v}</option>)}</select></div>
          <div style={{ flex: 1 }}><label>Show until (optional)</label><input type="date" value={form.expiresOn} onChange={e => setForm({ ...form, expiresOn: e.target.value })} /></div>
        </div>
        <label className="check"><input type="checkbox" checked={form.publish} onChange={e => setForm({ ...form, publish: e.target.checked })} /> Show to all members now</label>
        <button disabled={busy}>{form.publish ? "Publish notice" : "Save draft"}</button>
      </form>
    </section>
    <section className="panel">
      <div className="section-title"><h2>All notices</h2><button className="secondary" onClick={load} disabled={busy}>Load</button></div>
      {items.map(n => { const state = noticeState(n); return <div key={n.noticeId} className={`notice ${n.priority}`}>
        <div className="section-title"><strong>{n.title}</strong>
          <span className={state === "live" ? "active" : "status"}>{state === "live" ? "Live" : state === "draft" ? "Draft" : "Expired"}</span></div>
        <p>{n.body}</p>
        <p className="hint">{PRIORITY[n.priority]} · {n.createdByName ?? "—"} · {dateTime(n.publishedAt ?? n.createdAt)}{n.expiresAt ? ` · until ${dateTime(n.expiresAt)}` : ""}</p>
        <div className="actions">
          {state === "draft" && <button className="secondary" disabled={busy} onClick={() => publish(n.noticeId)}>Publish</button>}
          {state !== "expired" && <button className="secondary" disabled={busy} onClick={() => withdraw(n.noticeId)}>Withdraw</button>}
        </div>
      </div>; })}
      {!items.length && <p className="empty">Press Load to see notices.</p>}
    </section>
  </>;
}
