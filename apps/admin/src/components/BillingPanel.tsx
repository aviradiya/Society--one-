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

const METHODS: Record<string, string> = { upi: "UPI", cash: "Cash", bank_transfer: "Bank transfer", cheque: "Cheque", other: "Other" };

function thisMonth() {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}`;
}

export default function BillingPanel({ api, busy, run }: PanelProps) {
  const [upi, setUpi] = useState({ upiId: "", payeeName: "" });
  const [heads, setHeads] = useState<ChargeHead[]>([]);
  const [invoices, setInvoices] = useState<Invoice[]>([]);
  const [payments, setPayments] = useState<Payment[]>([]);
  const [period, setPeriod] = useState(thisMonth());
  const [dueDate, setDueDate] = useState(`${thisMonth()}-10`);
  const [generated, setGenerated] = useState<GenerateResult | null>(null);
  const [head, setHead] = useState({ name: "Maintenance", calculationMethod: "fixed", amount: "" });
  const [offline, setOffline] = useState<{ invoice: Invoice | null; amount: string; method: string; utr: string }>({ invoice: null, amount: "", method: "cash", utr: "" });

  const loadUpi = async () => { const s = await api("/society/billing/upi-settings"); setUpi({ upiId: s.upiId ?? "", payeeName: s.payeeName ?? "" }); };
  const loadHeads = async () => setHeads((await api("/society/billing/charge-heads")).items);
  const loadInvoices = async () => setInvoices((await api(`/society/billing/invoices?period=${period}&pageSize=100`)).items);
  const loadPayments = async () => setPayments((await api("/society/billing/payments?status=claimed&pageSize=100")).items);
  const loadAll = () => run(async () => { await loadUpi(); await loadHeads(); await loadInvoices(); await loadPayments(); });

  const saveUpi = (e: FormEvent) => { e.preventDefault(); run(async () => {
    await api("/society/billing/upi-settings", { method: "PATCH", body: JSON.stringify({ upiId: upi.upiId.trim(), payeeName: upi.payeeName.trim() }) });
  }, "UPI ID saved. Residents can now pay by UPI."); };

  const addHead = (e: FormEvent) => { e.preventDefault(); run(async () => {
    const amountPaise = head.calculationMethod === "per_sqft" ? Math.round(Number(head.amount) * 100) : toPaise(head.amount);
    if (!Number.isFinite(amountPaise) || amountPaise <= 0) throw new Error("Enter a valid amount");
    await api("/society/billing/charge-heads", { method: "POST", body: JSON.stringify({ name: head.name, calculationMethod: head.calculationMethod, defaultAmountPaise: amountPaise }) });
    setHead({ name: "", calculationMethod: "fixed", amount: "" }); await loadHeads();
  }, "Charge added."); };

  const toggleHead = (h: ChargeHead) => run(async () => {
    await api(`/society/billing/charge-heads/${h.chargeHeadId}`, { method: "PATCH", body: JSON.stringify({ isActive: !h.isActive }) });
    await loadHeads();
  });

  const generate = (e: FormEvent) => { e.preventDefault();
    if (!window.confirm(`Create bills for all flats for ${period}?`)) return;
    run(async () => {
      const result = await api("/society/billing/invoices/generate", { method: "POST", body: JSON.stringify({ billingPeriod: period, dueDate }) }) as GenerateResult;
      setGenerated(result); await loadInvoices();
    }, "Bills created.");
  };

  const verify = (p: Payment) => { if (!window.confirm(`Have you checked that ${rupees(p.amountPaise)} from ${p.unitNumber} (UTR ${p.utrReference ?? "—"}) is in the society bank account?`)) return;
    run(async () => { await api(`/society/billing/payments/${p.paymentId}/verify`, { method: "PATCH" }); await loadPayments(); await loadInvoices(); }, "Payment verified."); };

  const reject = (p: Payment) => { const reason = window.prompt("Reason for rejecting this payment"); if (!reason) return;
    run(async () => { await api(`/society/billing/payments/${p.paymentId}/reject`, { method: "PATCH", body: JSON.stringify({ reason }) }); await loadPayments(); }, "Payment rejected."); };

  const cancelInvoice = (inv: Invoice) => { const reason = window.prompt(`Reason for cancelling the bill of ${inv.unitNumber}`); if (!reason) return;
    run(async () => { await api(`/society/billing/invoices/${inv.invoiceId}/void`, { method: "PATCH", body: JSON.stringify({ reason }) }); await loadInvoices(); }, "Bill cancelled."); };

  const recordOffline = (e: FormEvent) => { e.preventDefault(); const inv = offline.invoice; if (!inv) return;
    run(async () => {
      await api("/society/billing/payments", { method: "POST", body: JSON.stringify({
        invoiceId: inv.invoiceId, amountPaise: toPaise(offline.amount), method: offline.method,
        utrReference: offline.utr || null, idempotencyKey: newKey(), verifyNow: true,
      }) });
      setOffline({ invoice: null, amount: "", method: "cash", utr: "" }); await loadInvoices();
    }, "Payment recorded and bill updated.");
  };

  return <>
    <section className="panel">
      <div className="section-title"><h2>Society UPI ID</h2><button className="secondary" onClick={loadAll} disabled={busy}>Load</button></div>
      <p className="hint">Residents pay maintenance straight to this UPI ID from GPay, PhonePe, Paytm or BHIM. No gateway fees. You then verify each payment against the bank statement.</p>
      <form onSubmit={saveUpi}>
        <div className="inline">
          <div style={{ flex: 1 }}><label>UPI ID</label><input value={upi.upiId} onChange={e => setUpi({ ...upi, upiId: e.target.value })} placeholder="greenpark@sbi" required /></div>
          <div style={{ flex: 1 }}><label>Account holder name</label><input value={upi.payeeName} onChange={e => setUpi({ ...upi, payeeName: e.target.value })} placeholder="Green Park Co-op Housing Society" required maxLength={100} /></div>
        </div>
        <button disabled={busy}>Save UPI ID</button>
      </form>
    </section>

    <section className="panel">
      <div className="section-title"><h2>Payments to verify</h2><span>{payments.length}</span></div>
      <div className="table-wrap"><table><thead><tr><th>Flat</th><th>Bill</th><th>Amount</th><th>Method / UTR</th><th>Submitted</th><th></th></tr></thead>
        <tbody>{payments.map(p => <tr key={p.paymentId}><td>{p.unitNumber}</td><td>{p.invoiceNumber}</td><td>{rupees(p.amountPaise)}</td>
          <td>{METHODS[p.method] ?? p.method}{p.utrReference ? ` · ${p.utrReference}` : ""}</td><td>{dateTime(p.createdAt)}</td>
          <td className="actions"><button disabled={busy} onClick={() => verify(p)}>Verified</button><button className="secondary" disabled={busy} onClick={() => reject(p)}>Reject</button></td></tr>)}
        {!payments.length && <tr><td colSpan={6} className="empty">No payments waiting for verification.</td></tr>}</tbody></table></div>
    </section>

    <section className="panel">
      <h2>Monthly charges</h2>
      <div className="table-wrap"><table><thead><tr><th>Name</th><th>Method</th><th>Amount</th><th>Status</th><th></th></tr></thead>
        <tbody>{heads.map(h => <tr key={h.chargeHeadId}><td>{h.name}</td><td>{h.calculationMethod === "per_sqft" ? "Per sq.ft." : "Fixed"}</td>
          <td>{rupees(h.defaultAmountPaise)}{h.calculationMethod === "per_sqft" ? " / sq.ft." : ""}</td>
          <td><span className={h.isActive ? "active" : "status"}>{h.isActive ? "Active" : "Off"}</span></td>
          <td><button className="secondary" disabled={busy} onClick={() => toggleHead(h)}>{h.isActive ? "Turn off" : "Turn on"}</button></td></tr>)}
        {!heads.length && <tr><td colSpan={5} className="empty">No charges yet. Add Maintenance first.</td></tr>}</tbody></table></div>
      <form onSubmit={addHead}>
        <div className="inline">
          <div style={{ flex: 2 }}><label>Charge name</label><input value={head.name} onChange={e => setHead({ ...head, name: e.target.value })} required maxLength={120} /></div>
          <div style={{ flex: 1 }}><label>Method</label><select value={head.calculationMethod} onChange={e => setHead({ ...head, calculationMethod: e.target.value })}>
            <option value="fixed">Fixed per flat</option><option value="per_sqft">Per sq.ft.</option></select></div>
          <div style={{ flex: 1 }}><label>Amount (₹)</label><input type="number" min="0.01" step="0.01" value={head.amount} onChange={e => setHead({ ...head, amount: e.target.value })} required /></div>
        </div>
        <button disabled={busy}>Add charge</button>
      </form>
    </section>

    <section className="panel">
      <h2>Create monthly bills</h2>
      <form onSubmit={generate}>
        <div className="inline">
          <div style={{ flex: 1 }}><label>Month</label><input type="month" value={period} onChange={e => setPeriod(e.target.value)} required /></div>
          <div style={{ flex: 1 }}><label>Due date</label><input type="date" value={dueDate} onChange={e => setDueDate(e.target.value)} required /></div>
        </div>
        <button disabled={busy}>Create bills for all flats</button>
        <p className="hint">Safe to press again: a flat is never billed twice for the same month.</p>
      </form>
      {generated && <div className="secret">
        <strong>{generated.created} new bills · total {rupees(generated.totalPaise)}</strong>
        {generated.alreadyBilled > 0 && <span>{generated.alreadyBilled} flats were already billed.</span>}
        {generated.skippedMissingArea.length > 0 && <span>Skipped (no sq.ft. area): {generated.skippedMissingArea.join(", ")}</span>}
      </div>}
    </section>

    <section className="panel">
      <div className="section-title"><h2>Bills · {period}</h2><button className="secondary" onClick={() => run(loadInvoices)} disabled={busy}>Load</button></div>
      <div className="table-wrap"><table><thead><tr><th>Flat</th><th>Amount</th><th>Paid</th><th>Due</th><th>Due date</th><th>Status</th><th></th></tr></thead>
        <tbody>{invoices.map(inv => <tr key={inv.invoiceId}><td>{inv.unitNumber}<div className="hint">{inv.invoiceNumber}</div></td>
          <td>{rupees(inv.totalPaise)}</td><td>{rupees(inv.paidPaise)}</td><td>{rupees(inv.balancePaise)}</td><td>{dateOnly(inv.dueDate)}</td>
          <td><StatusPill value={inv.status} /></td>
          <td className="actions">{inv.balancePaise > 0 && inv.status !== "void" && <>
            <button className="secondary" disabled={busy} onClick={() => setOffline({ invoice: inv, amount: String(inv.balancePaise / 100), method: "cash", utr: "" })}>Record payment</button>
            {inv.paidPaise === 0 && <button className="secondary" disabled={busy} onClick={() => cancelInvoice(inv)}>Cancel</button>}</>}</td></tr>)}
        {!invoices.length && <tr><td colSpan={7} className="empty">Press Load to see this month's bills.</td></tr>}</tbody></table></div>
      {offline.invoice && <form onSubmit={recordOffline} className="secret">
        <strong>{offline.invoice.unitNumber}: record a payment received</strong>
        <div className="inline">
          <div style={{ flex: 1 }}><label>Amount (₹)</label><input type="number" min="0.01" step="0.01" value={offline.amount} onChange={e => setOffline({ ...offline, amount: e.target.value })} required /></div>
          <div style={{ flex: 1 }}><label>Method</label><select value={offline.method} onChange={e => setOffline({ ...offline, method: e.target.value })}>
            {Object.entries(METHODS).map(([k, v]) => <option key={k} value={k}>{v}</option>)}</select></div>
          <div style={{ flex: 1 }}><label>UTR / cheque no.</label><input value={offline.utr} onChange={e => setOffline({ ...offline, utr: e.target.value })} required={offline.method === "upi" || offline.method === "bank_transfer"} /></div>
        </div>
        <div className="actions"><button disabled={busy}>Save</button><button type="button" className="secondary" onClick={() => setOffline({ invoice: null, amount: "", method: "cash", utr: "" })}>Cancel</button></div>
      </form>}
    </section>
  </>;
}
