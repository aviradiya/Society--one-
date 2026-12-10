"use client";

import { FormEvent, useState } from "react";
import { PanelProps, dateOnly, rupees, toPaise, todayIso } from "@/lib/shared";

type Expense = { expenseId: string; category: string; description: string; amountPaise: number; expenseDate: string; vendorName: string | null };
type Summary = {
  from: string; to: string; billedPaise: number; invoiceCount: number; collectedPaise: number; pendingVerificationPaise: number;
  pendingVerificationCount: number; expensePaise: number; netPaise: number; outstandingPaise: number; unitsWithDues: number;
  expenseByCategory: { category: string; totalPaise: number }[];
};

const CATEGORIES = ["Electricity", "Water", "Security", "Housekeeping", "Lift maintenance", "Repairs", "Garden", "Office", "Other"];

function financialYear() {
  const d = new Date();
  const y = d.getMonth() >= 3 ? d.getFullYear() : d.getFullYear() - 1;
  return { from: `${y}-04-01`, to: `${y + 1}-03-31` };
}

export default function AccountsPanel({ api, busy, run }: PanelProps) {
  const [range, setRange] = useState(financialYear());
  const [summary, setSummary] = useState<Summary | null>(null);
  const [expenses, setExpenses] = useState<Expense[]>([]);
  const [form, setForm] = useState({ category: "Electricity", description: "", amount: "", expenseDate: todayIso(), vendorName: "" });

  const reload = async () => {
    setSummary(await api(`/society/reports/summary?from=${range.from}&to=${range.to}`));
    setExpenses((await api(`/society/expenses?from=${range.from}&to=${range.to}&pageSize=100`)).items);
  };

  const add = (e: FormEvent) => { e.preventDefault(); run(async () => {
    await api("/society/expenses", { method: "POST", body: JSON.stringify({
      category: form.category, description: form.description, amountPaise: toPaise(form.amount),
      expenseDate: form.expenseDate, vendorName: form.vendorName || null,
    }) });
    setForm({ ...form, description: "", amount: "", vendorName: "" });
    await reload();
  }, "Expense recorded."); };

  return <>
    <section className="panel">
      <div className="section-title"><h2>Accounts summary</h2></div>
      <div className="inline">
        <input type="date" value={range.from} onChange={e => setRange({ ...range, from: e.target.value })} aria-label="From" />
        <input type="date" value={range.to} onChange={e => setRange({ ...range, to: e.target.value })} aria-label="To" />
        <button className="secondary" onClick={() => run(reload)} disabled={busy}>Load</button>
      </div>
      {summary && <>
        <div className="stats">
          <div><span>Billed</span><strong>{rupees(summary.billedPaise)}</strong><small>{summary.invoiceCount} bills</small></div>
          <div><span>Collected (verified)</span><strong>{rupees(summary.collectedPaise)}</strong></div>
          <div><span>Expenses</span><strong>{rupees(summary.expensePaise)}</strong></div>
          <div><span>Surplus</span><strong className={summary.netPaise < 0 ? "negative" : ""}>{rupees(summary.netPaise)}</strong></div>
          <div><span>Total dues outstanding</span><strong>{rupees(summary.outstandingPaise)}</strong><small>{summary.unitsWithDues} flats</small></div>
          <div><span>Waiting for verification</span><strong>{rupees(summary.pendingVerificationPaise)}</strong><small>{summary.pendingVerificationCount} payments</small></div>
        </div>
        {summary.expenseByCategory.length > 0 && <div className="table-wrap"><table><thead><tr><th>Expense category</th><th>Amount</th></tr></thead>
          <tbody>{summary.expenseByCategory.map(c => <tr key={c.category}><td>{c.category}</td><td>{rupees(c.totalPaise)}</td></tr>)}</tbody></table></div>}
      </>}
    </section>

    <section className="panel">
      <h2>Record an expense</h2>
      <form onSubmit={add}>
        <div className="inline">
          <div style={{ flex: 1 }}><label>Category</label><select value={form.category} onChange={e => setForm({ ...form, category: e.target.value })}>
            {CATEGORIES.map(c => <option key={c}>{c}</option>)}</select></div>
          <div style={{ flex: 1 }}><label>Amount (₹)</label><input type="number" min="0.01" step="0.01" value={form.amount} onChange={e => setForm({ ...form, amount: e.target.value })} required /></div>
          <div style={{ flex: 1 }}><label>Date</label><input type="date" value={form.expenseDate} max={todayIso()} onChange={e => setForm({ ...form, expenseDate: e.target.value })} required /></div>
        </div>
        <label>Description</label><input value={form.description} onChange={e => setForm({ ...form, description: e.target.value })} required maxLength={1000} placeholder="e.g. November common area electricity bill" />
        <label>Paid to (optional)</label><input value={form.vendorName} onChange={e => setForm({ ...form, vendorName: e.target.value })} maxLength={160} />
        <button disabled={busy}>Add expense</button>
      </form>
    </section>

    <section className="panel">
      <div className="section-title"><h2>Expenses</h2><span>{expenses.length} shown</span></div>
      <div className="table-wrap"><table><thead><tr><th>Date</th><th>Category</th><th>Description</th><th>Paid to</th><th>Amount</th></tr></thead>
        <tbody>{expenses.map(x => <tr key={x.expenseId}><td>{dateOnly(x.expenseDate)}</td><td>{x.category}</td><td>{x.description}</td><td>{x.vendorName ?? "—"}</td><td>{rupees(x.amountPaise)}</td></tr>)}
        {!expenses.length && <tr><td colSpan={5} className="empty">Press Load above to see expenses.</td></tr>}</tbody></table></div>
    </section>
  </>;
}
