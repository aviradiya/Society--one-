export type ApiFn = (path: string, init?: RequestInit) => Promise<any>;

export type Unit = {
  unitId: string; unitNumber: string; floorNumber: number | null; areaSqft: number | null;
  status: string; blockName: string | null; activeMembers: number;
};

export type PanelProps = {
  api: ApiFn;
  /** Loads a private file (e.g. a visitor photo) and returns a temporary object URL. */
  fetchObjectUrl: (path: string) => Promise<string>;
  busy: boolean;
  run: (work: () => Promise<void>, success?: string) => Promise<void>;
  units: Unit[];
};

/** Money is stored as integer paise; shown as Indian rupees. */
export function rupees(paise: number | string | null | undefined) {
  const value = Number(paise ?? 0) / 100;
  return `₹${value.toLocaleString("en-IN", { minimumFractionDigits: 0, maximumFractionDigits: 2 })}`;
}

export function toPaise(rupeeText: string) {
  const value = Number(rupeeText);
  if (!Number.isFinite(value) || value <= 0) throw new Error("રકમ સાચી લખો (0 થી વધુ)");
  return Math.round(value * 100);
}

export function dateTime(value: string | null | undefined) {
  return value ? new Date(value).toLocaleString("en-IN", { dateStyle: "medium", timeStyle: "short" }) : "—";
}

export function dateOnly(value: string | null | undefined) {
  return value ? new Date(value).toLocaleDateString("en-IN", { dateStyle: "medium" }) : "—";
}

export function todayIso() {
  const now = new Date();
  const local = new Date(now.getTime() - now.getTimezoneOffset() * 60000);
  return local.toISOString().slice(0, 10);
}

export function newKey() {
  return typeof crypto !== "undefined" && "randomUUID" in crypto ? crypto.randomUUID() : `${Date.now()}-${Math.random()}`;
}

export const STATUS_LABELS: Record<string, string> = {
  open: "ખુલ્લી", assigned: "સોંપાયેલ", in_progress: "કામ ચાલુ", resolved: "ઉકેલાઈ", closed: "બંધ", reopened: "ફરી ખોલી",
  pending: "રાહ જુએ છે", approved: "મંજૂર", rejected: "નામંજૂર", not_required: "જરૂર નથી",
  issued: "બાકી", part_paid: "થોડું ભરાયું", paid: "ભરાઈ ગયું", overdue: "મુદત વીતી", void: "રદ",
  claimed: "ચકાસણી બાકી", verified: "ચકાસાયેલ", failed: "નામંજૂર", refunded: "પરત",
};

export function StatusPill({ value }: { value: string }) {
  const good = ["resolved", "closed", "approved", "paid", "verified"].includes(value);
  const bad = ["rejected", "overdue", "failed", "void"].includes(value);
  return <span className={good ? "active" : bad ? "status bad" : "status"}>{STATUS_LABELS[value] ?? value}</span>;
}
