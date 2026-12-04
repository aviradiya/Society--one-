"use client";

import { FormEvent, useState } from "react";
import { PanelProps, StatusPill, dateOnly, dateTime, newKey, rupees, toPaise } from "@/lib/shared";

type ChargeHead = { chargeHeadId: string; name: string; calculationMethod: string; defaultAmountPaise: number; isActive: boolean };
type Invoice = {
  invoiceId: string; invoiceNumber: string; billingPeriod: string; dueDate: string; unitNumber: string;
  totalPaise: number; paidPaise: number; balancePaise: number; status: string;
};
type Payment = {
  paymentId: string; amountPaise: number; method: string; status: string; utrReference: string | null;
  createdAt: string; invoiceNumber: string; unitNumber: string;
};
type GenerateResult = { created: number; alreadyBilled: number; skippedMissingArea: string[]; skippedZero: string[]; totalPaise: number };

const METHODS: Record<string, string> = { cash: "રોકડ", upi: "UPI", bank_transfer: "બેંક ટ્રાન્સફર", cheque: "ચેક", other: "અન્ય" };

function thisMonth() {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}`;
}

export default function BillingPanel({ api, busy, run }: PanelProps) {
  const [heads, setHeads] = useState<ChargeHead[]>([]);
  const [invoices, setInvoices] = useState<Invoice[]>([]);
  const [payments, setPayments] = useState<Payment[]>([]);
  const [period, setPeriod] = useState(thisMonth());
  const [dueDate, setDueDate] = useState(`${thisMonth()}-10`);
  const [generated, setGenerated] = useState<GenerateResult | null>(null);
  const [head, setHead] = useState({ name: "Maintenance", calculationMethod: "fixed", amount: "" });
  const [cash, setCash] = useState<{ invoice: Invoice | null; amount: string; method: string; utr: string }>({ invoice: null, amount: "", method: "cash", utr: "" });

  const loadHeads = async () => setHeads((await api("/society/billing/charge-heads")).items);
  const loadInvoices = async () => setInvoices((await api(`/society/billing/invoices?period=${period}&pageSize=100`)).items);
  const loadPayments = async () => setPayments((await api("/society/billing/payments?status=claimed&pageSize=100")).items);
  const loadAll = () => run(async () => { await loadHeads(); await loadInvoices(); await loadPayments(); });

  const addHead = (e: FormEvent) => { e.preventDefault(); run(async () => {
    const amountPaise = head.calculationMethod === "per_sqft" ? Math.round(Number(head.amount) * 100) : toPaise(head.amount);
    if (!Number.isFinite(amountPaise) || amountPaise <= 0) throw new Error("રકમ સાચી લખો");
    await api("/society/billing/charge-heads", { method: "POST", body: JSON.stringify({ name: head.name, calculationMethod: head.calculationMethod, defaultAmountPaise: amountPaise }) });
    setHead({ name: "", calculationMethod: "fixed", amount: "" }); await loadHeads();
  }, "ચાર્જ ઉમેરાયો."); };

  const toggleHead = (h: ChargeHead) => run(async () => {
    await api(`/society/billing/charge-heads/${h.chargeHeadId}`, { method: "PATCH", body: JSON.stringify({ isActive: !h.isActive }) });
    await loadHeads();
  });

  const generate = (e: FormEvent) => { e.preventDefault();
    if (!window.confirm(`${period} મહિનાના બધા ફ્લેટના બિલ બનાવવા છે?`)) return;
    run(async () => {
      const result = await api("/society/billing/invoices/generate", { method: "POST", body: JSON.stringify({ billingPeriod: period, dueDate }) }) as GenerateResult;
      setGenerated(result); await loadInvoices();
    }, "બિલ બની ગયા.");
  };

  const verify = (p: Payment) => { if (!window.confirm(`${p.unitNumber} ના ${rupees(p.amountPaise)} ખાતામાં આવી ગયા છે તે ચકાસ્યું?`)) return;
    run(async () => { await api(`/society/billing/payments/${p.paymentId}/verify`, { method: "PATCH" }); await loadPayments(); await loadInvoices(); }, "પેમેન્ટ ચકાસાયું."); };

  const reject = (p: Payment) => { const reason = window.prompt("નામંજૂર કરવાનું કારણ લખો"); if (!reason) return;
    run(async () => { await api(`/society/billing/payments/${p.paymentId}/reject`, { method: "PATCH", body: JSON.stringify({ reason }) }); await loadPayments(); }, "પેમેન્ટ નામંજૂર કર્યું."); };

  const cancelInvoice = (inv: Invoice) => { const reason = window.prompt(`${inv.unitNumber} નું બિલ રદ કરવાનું કારણ લખો`); if (!reason) return;
    run(async () => { await api(`/society/billing/invoices/${inv.invoiceId}/void`, { method: "PATCH", body: JSON.stringify({ reason }) }); await loadInvoices(); }, "બિલ રદ થયું."); };

  const recordCash = (e: FormEvent) => { e.preventDefault(); const inv = cash.invoice; if (!inv) return;
    run(async () => {
      await api("/society/billing/payments", { method: "POST", body: JSON.stringify({
        invoiceId: inv.invoiceId, amountPaise: toPaise(cash.amount), method: cash.method,
        utrReference: cash.utr || null, idempotencyKey: newKey(), verifyNow: true,
      }) });
      setCash({ invoice: null, amount: "", method: "cash", utr: "" }); await loadInvoices();
    }, "પેમેન્ટ નોંધાયું અને બિલ અપડેટ થયું.");
  };

  return <>
    <section className="panel">
      <div className="section-title"><h2>ચાર્જ (દર મહિને લાગતા)</h2><button className="secondary" onClick={loadAll} disabled={busy}>Load</button></div>
      <div className="table-wrap"><table><thead><tr><th>નામ</th><th>રીત</th><th>રકમ</th><th>Status</th><th></th></tr></thead>
        <tbody>{heads.map(h => <tr key={h.chargeHeadId}><td>{h.name}</td><td>{h.calculationMethod === "per_sqft" ? "પ્રતિ sq.ft." : "ફિક્સ"}</td>
          <td>{rupees(h.defaultAmountPaise)}{h.calculationMethod === "per_sqft" ? " / sq.ft." : ""}</td>
          <td><span className={h.isActive ? "active" : "status"}>{h.isActive ? "ચાલુ" : "બંધ"}</span></td>
          <td><button className="secondary" disabled={busy} onClick={() => toggleHead(h)}>{h.isActive ? "બંધ કરો" : "ચાલુ કરો"}</button></td></tr>)}
        {!heads.length && <tr><td colSpan={5} className="empty">હજુ કોઈ ચાર્જ નથી. પહેલાં Maintenance ઉમેરો.</td></tr>}</tbody></table></div>
      <form onSubmit={addHead}>
        <div className="inline">
          <div style={{ flex: 2 }}><label>ચાર્જનું નામ</label><input value={head.name} onChange={e => setHead({ ...head, name: e.target.value })} required maxLength={120} /></div>
          <div style={{ flex: 1 }}><label>રીત</label><select value={head.calculationMethod} onChange={e => setHead({ ...head, calculationMethod: e.target.value })}>
            <option value="fixed">દરેક ફ્લેટ માટે ફિક્સ</option><option value="per_sqft">પ્રતિ sq.ft.</option></select></div>
          <div style={{ flex: 1 }}><label>રકમ (₹)</label><input type="number" min="0.01" step="0.01" value={head.amount} onChange={e => setHead({ ...head, amount: e.target.value })} required /></div>
        </div>
        <button disabled={busy}>ચાર્જ ઉમેરો</button>
      </form>
    </section>

    <section className="panel">
      <h2>મહિનાના બિલ બનાવો</h2>
      <form onSubmit={generate}>
        <div className="inline">
          <div style={{ flex: 1 }}><label>મહિનો</label><input type="month" value={period} onChange={e => setPeriod(e.target.value)} required /></div>
          <div style={{ flex: 1 }}><label>છેલ્લી તારીખ</label><input type="date" value={dueDate} onChange={e => setDueDate(e.target.value)} required /></div>
        </div>
        <button disabled={busy}>બધા ફ્લેટના બિલ બનાવો</button>
        <p className="hint">ફરી દબાવશો તો પણ એક જ ફ્લેટનું એક મહિનાનું બિલ બે વાર નહીં બને.</p>
      </form>
      {generated && <div className="secret">
        <strong>{generated.created} નવા બિલ · કુલ {rupees(generated.totalPaise)}</strong>
        {generated.alreadyBilled > 0 && <span>{generated.alreadyBilled} ફ્લેટના બિલ પહેલેથી બનેલા હતા.</span>}
        {generated.skippedMissingArea.length > 0 && <span>વિસ્તાર (sq.ft.) ન હોવાથી બાકી: {generated.skippedMissingArea.join(", ")}</span>}
      </div>}
    </section>

    <section className="panel">
      <div className="section-title"><h2>ચકાસણી બાકી પેમેન્ટ</h2><span>{payments.length}</span></div>
      <div className="table-wrap"><table><thead><tr><th>ફ્લેટ</th><th>બિલ</th><th>રકમ</th><th>રીત / UTR</th><th>તારીખ</th><th></th></tr></thead>
        <tbody>{payments.map(p => <tr key={p.paymentId}><td>{p.unitNumber}</td><td>{p.invoiceNumber}</td><td>{rupees(p.amountPaise)}</td>
          <td>{METHODS[p.method] ?? p.method}{p.utrReference ? ` · ${p.utrReference}` : ""}</td><td>{dateTime(p.createdAt)}</td>
          <td className="actions"><button disabled={busy} onClick={() => verify(p)}>ચકાસ્યું</button><button className="secondary" disabled={busy} onClick={() => reject(p)}>નામંજૂર</button></td></tr>)}
        {!payments.length && <tr><td colSpan={6} className="empty">કોઈ પેમેન્ટ ચકાસણી માટે બાકી નથી.</td></tr>}</tbody></table></div>
    </section>

    <section className="panel">
      <div className="section-title"><h2>બિલ – {period}</h2><button className="secondary" onClick={() => run(loadInvoices)} disabled={busy}>Load</button></div>
      <div className="table-wrap"><table><thead><tr><th>ફ્લેટ</th><th>રકમ</th><th>ભરાયા</th><th>બાકી</th><th>છેલ્લી તારીખ</th><th>Status</th><th></th></tr></thead>
        <tbody>{invoices.map(inv => <tr key={inv.invoiceId}><td>{inv.unitNumber}<div className="hint">{inv.invoiceNumber}</div></td>
          <td>{rupees(inv.totalPaise)}</td><td>{rupees(inv.paidPaise)}</td><td>{rupees(inv.balancePaise)}</td><td>{dateOnly(inv.dueDate)}</td>
          <td><StatusPill value={inv.status} /></td>
          <td className="actions">{inv.balancePaise > 0 && inv.status !== "void" && <>
            <button className="secondary" disabled={busy} onClick={() => setCash({ invoice: inv, amount: String(inv.balancePaise / 100), method: "cash", utr: "" })}>પેમેન્ટ નોંધો</button>
            {inv.paidPaise === 0 && <button className="secondary" disabled={busy} onClick={() => cancelInvoice(inv)}>રદ કરો</button>}</>}</td></tr>)}
        {!invoices.length && <tr><td colSpan={7} className="empty">આ મહિનાના બિલ જોવા Load દબાવો.</td></tr>}</tbody></table></div>
      {cash.invoice && <form onSubmit={recordCash} className="secret">
        <strong>{cash.invoice.unitNumber} – મળેલું પેમેન્ટ નોંધો</strong>
        <div className="inline">
          <div style={{ flex: 1 }}><label>રકમ (₹)</label><input type="number" min="0.01" step="0.01" value={cash.amount} onChange={e => setCash({ ...cash, amount: e.target.value })} required /></div>
          <div style={{ flex: 1 }}><label>રીત</label><select value={cash.method} onChange={e => setCash({ ...cash, method: e.target.value })}>
            {Object.entries(METHODS).map(([k, v]) => <option key={k} value={k}>{v}</option>)}</select></div>
          <div style={{ flex: 1 }}><label>UTR / ચેક નંબર</label><input value={cash.utr} onChange={e => setCash({ ...cash, utr: e.target.value })} required={cash.method === "upi" || cash.method === "bank_transfer"} /></div>
        </div>
        <div className="actions"><button disabled={busy}>નોંધો</button><button type="button" className="secondary" onClick={() => setCash({ invoice: null, amount: "", method: "cash", utr: "" })}>રહેવા દો</button></div>
      </form>}
    </section>
  </>;
}
