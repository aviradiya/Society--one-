"use client";

import { FormEvent, useEffect, useState } from "react";
import { ConfirmationResult, RecaptchaVerifier, signInWithPhoneNumber, signOut } from "firebase/auth";
import { getFirebaseAuth } from "@/lib/firebase";
import { Unit } from "@/lib/shared";
import ComplaintsPanel from "@/components/ComplaintsPanel";
import NoticesPanel from "@/components/NoticesPanel";
import VisitorsPanel from "@/components/VisitorsPanel";
import BillingPanel from "@/components/BillingPanel";
import AccountsPanel from "@/components/AccountsPanel";

type Member = {
  membershipId: string; userId: string; name: string | null; phone: string;
  role: string; unit: string | null; status: string; joinedAt: string | null;
};
type Directory = { items: Member[]; page: number; pageSize: number };
type Invitation = { invitationId: string; phone: string; role: string; unit: string | null; status: string; expiresAt: string; createdAt: string };
type InvitationList = { items: Invitation[]; page: number; pageSize: number };

const TABS = [
  { id: "members", label: "સભ્યો અને ફ્લેટ" },
  { id: "billing", label: "બિલ અને પેમેન્ટ" },
  { id: "accounts", label: "ખર્ચ અને હિસાબ" },
  { id: "visitors", label: "વિઝિટર / ગેટ" },
  { id: "complaints", label: "ફરિયાદો" },
  { id: "notices", label: "નોટિસ" },
] as const;
type TabId = typeof TABS[number]["id"];

export default function HomePage() {
  const [phone, setPhone] = useState("+91");
  const [otp, setOtp] = useState("");
  const [confirmation, setConfirmation] = useState<ConfirmationResult | null>(null);
  const [societyId, setSocietyId] = useState("");
  const [societyLoaded, setSocietyLoaded] = useState(false);
  const [tab, setTab] = useState<TabId>("members");
  const [token, setToken] = useState("");
  const [members, setMembers] = useState<Member[]>([]);
  const [invitations, setInvitations] = useState<Invitation[]>([]);
  const [units, setUnits] = useState<Unit[]>([]);
  const [newUnitNumber, setNewUnitNumber] = useState("");
  const [newFloor, setNewFloor] = useState("");
  const [newArea, setNewArea] = useState("");
  const [search, setSearch] = useState("");
  const [page, setPage] = useState(1);
  const [invitePhone, setInvitePhone] = useState("+91");
  const [inviteRole, setInviteRole] = useState("resident");
  const [inviteUnit, setInviteUnit] = useState("");
  const [inviteSecret, setInviteSecret] = useState("");
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState("");
  const [recaptcha, setRecaptcha] = useState<RecaptchaVerifier | null>(null);

  useEffect(() => {
    try {
      const auth = getFirebaseAuth();
      const verifier = new RecaptchaVerifier(auth, "recaptcha-container", { size: "invisible" });
      setRecaptcha(verifier);
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "Firebase setup failed");
    }
  }, []);

  /** Runs one action with a busy flag and a single success / error message. */
  async function run(work: () => Promise<void>, success?: string) {
    setBusy(true); setMessage("");
    try {
      await work();
      if (success) setMessage(success);
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "કંઈક ખોટું થયું. ફરી પ્રયત્ન કરો.");
    } finally { setBusy(false); }
  }

  async function requestOtp(event: FormEvent) {
    event.preventDefault(); setBusy(true); setMessage("");
    try {
      if (!recaptcha) throw new Error("Security verification is loading. Please try again.");
      const result = await signInWithPhoneNumber(getFirebaseAuth(), phone.trim(), recaptcha);
      setConfirmation(result); setMessage("OTP sent. Enter the code received on your phone.");
    } catch (error) {
      recaptcha?.clear(); setRecaptcha(new RecaptchaVerifier(getFirebaseAuth(), "recaptcha-container", { size: "invisible" }));
      setMessage(error instanceof Error ? error.message : "OTP could not be sent");
    } finally { setBusy(false); }
  }

  async function verifyOtp(event: FormEvent) {
    event.preventDefault(); setBusy(true); setMessage("");
    try {
      const result = await confirmation!.confirm(otp.trim());
      const idToken = await result.user.getIdToken();
      setToken(idToken); setMessage("Login successful. Enter your Society ID.");
    } catch { setMessage("OTP is incorrect or expired. Please try again."); }
    finally { setBusy(false); }
  }

  async function api(path: string, init: RequestInit = {}) {
    // Firebase ID tokens expire after an hour; ask the SDK for a fresh one when needed.
    const current = getFirebaseAuth().currentUser;
    const bearer = current ? await current.getIdToken() : token;
    const response = await fetch(`${process.env.NEXT_PUBLIC_API_BASE_URL}${path}`, {
      ...init, headers: {
        "Content-Type": "application/json", Authorization: `Bearer ${bearer}`,
        "X-Society-Id": societyId, ...(init.headers || {}),
      },
    });
    const data = await response.json().catch(() => ({}));
    if (!response.ok) throw new Error(Array.isArray(data.message) ? data.message.join(", ") : data.message || "Request failed");
    return data;
  }

  async function fetchObjectUrl(path: string) {
    const current = getFirebaseAuth().currentUser;
    const bearer = current ? await current.getIdToken() : token;
    const response = await fetch(`${process.env.NEXT_PUBLIC_API_BASE_URL}${path}`, {
      headers: { Authorization: `Bearer ${bearer}`, "X-Society-Id": societyId },
    });
    if (!response.ok) throw new Error("ફોટો મળ્યો નહીં");
    return URL.createObjectURL(await response.blob());
  }

  async function fetchUnits() {
    const data = await api("/society/units?page=1&pageSize=100") as { items: Unit[] };
    setUnits(data.items);
  }

  async function fetchMembers(nextPage: number) {
    const data = await api(`/society/invitations/members?page=${nextPage}&pageSize=25&search=${encodeURIComponent(search)}`) as Directory;
    setMembers(data.items); setPage(data.page);
  }

  async function fetchInvitations() {
    const data = await api("/society/invitations?page=1&pageSize=50") as InvitationList;
    setInvitations(data.items);
  }

  const openSociety = () => run(async () => {
    await fetchMembers(1); await fetchUnits(); await fetchInvitations();
    setSocietyLoaded(true);
  }, "Society લોડ થઈ.");

  const loadMembers = (nextPage = page) => run(async () => { await fetchMembers(nextPage); });

  const createUnit = (event: FormEvent) => { event.preventDefault(); run(async () => {
    await api("/society/units", { method: "POST", body: JSON.stringify({
      unitNumber: newUnitNumber.trim(),
      floorNumber: newFloor.trim() === "" ? null : Number(newFloor),
      areaSqft: newArea.trim() === "" ? null : Number(newArea),
    }) });
    setNewUnitNumber(""); setNewFloor(""); setNewArea("");
    await fetchUnits();
  }, "ફ્લેટ સફળતાપૂર્વક ઉમેરાયો."); };

  const assignFlat = (membershipId: string, unitId: string) => run(async () => {
    await api(`/society/units/members/${membershipId}/flat`, { method: "PATCH", body: JSON.stringify({ unitId: unitId || null }) });
    await fetchMembers(page); await fetchUnits();
  }, "સભ્યનો ફ્લેટ અપડેટ થયો.");

  const revokeInvitation = (invitationId: string) => {
    if (!window.confirm("આ આમંત્રણ રદ કરવું છે?")) return;
    run(async () => { await api(`/society/invitations/${invitationId}`, { method: "DELETE" }); await fetchInvitations(); }, "Invitation revoked.");
  };

  const createInvite = (event: FormEvent) => { event.preventDefault(); setInviteSecret(""); run(async () => {
    const result = await api("/society/invitations", {
      method: "POST",
      body: JSON.stringify({ phoneE164: invitePhone.trim(), roleCode: inviteRole, unitId: inviteUnit.trim() || null }),
    }) as { secret: string; expiresAt: string };
    setInviteSecret(result.secret);
    await fetchInvitations();
  }, "Invitation created."); };

  async function logout() {
    await signOut(getFirebaseAuth());
    setToken(""); setConfirmation(null); setMembers([]); setUnits([]); setInvitations([]); setSocietyLoaded(false);
    setMessage("You have been logged out.");
  }

  const panelProps = { api, fetchObjectUrl, busy, run, units };

  return <main className="shell">
    <header><div><p className="eyebrow">SOCIETY ONE</p><h1>Society Admin Panel</h1><p className="sub">સોસાયટીનું સંપૂર્ણ સંચાલન</p></div>{token && <button className="secondary" onClick={logout}>Logout</button>}</header>
    <div id="recaptcha-container" />
    {!token ? <section className="panel">
      <h2>Admin Login</h2>
      {!confirmation ? <form onSubmit={requestOtp}>
        <label>મોબાઇલ નંબર (Country code સાથે)</label><input value={phone} onChange={e=>setPhone(e.target.value)} placeholder="+919876543210" required />
        <button disabled={busy || !recaptcha}>{busy ? "Please wait..." : "Send OTP"}</button>
      </form> : <form onSubmit={verifyOtp}>
        <label>SMS દ્વારા મળેલ OTP</label><input value={otp} onChange={e=>setOtp(e.target.value)} inputMode="numeric" maxLength={6} required />
        <button disabled={busy || otp.length < 6}>{busy ? "Verifying..." : "Verify OTP"}</button>
      </form>}
    </section> : <>
      <section className="panel">
        <h2>Society પસંદ કરો</h2><label>Society ID</label>
        <div className="inline"><input value={societyId} onChange={e=>{ setSocietyId(e.target.value); setSocietyLoaded(false); }} placeholder="Society UUID" /><button disabled={!societyId || busy} onClick={openSociety}>Open</button></div>
        <p className="hint">આ ID તમારા Society Admin account માટે backend માં નોંધાયેલ Society નું હોવું જોઈએ.</p>
      </section>

      {societyLoaded && <nav className="tabs" aria-label="Sections">
        {TABS.map(t => <button key={t.id} className={tab === t.id ? "tab current" : "tab"} onClick={() => { setTab(t.id); setMessage(""); }}>{t.label}</button>)}
      </nav>}

      {societyLoaded && tab === "members" && <>
        <section className="panel">
          <h2>ફ્લેટ / યુનિટ વ્યવસ્થા</h2>
          <form onSubmit={createUnit}>
            <label>ફ્લેટ નંબર</label><input value={newUnitNumber} onChange={e=>setNewUnitNumber(e.target.value)} placeholder="જેમ કે A-101" required />
            <div className="inline">
              <div style={{flex:1}}><label>માળ (વૈકલ્પિક)</label><input type="number" value={newFloor} onChange={e=>setNewFloor(e.target.value)} placeholder="1" /></div>
              <div style={{flex:1}}><label>વિસ્તાર sq.ft. (વૈકલ્પિક)</label><input type="number" min="1" value={newArea} onChange={e=>setNewArea(e.target.value)} placeholder="850" /></div>
            </div>
            <button disabled={busy}>{busy ? "Please wait..." : "ફ્લેટ ઉમેરો"}</button>
          </form>
          <div className="table-wrap"><table><thead><tr><th>ફ્લેટ</th><th>માળ</th><th>વિસ્તાર</th><th>સભ્યો</th><th>Status</th></tr></thead>
            <tbody>{units.map(u=><tr key={u.unitId}><td>{u.unitNumber}</td><td>{u.floorNumber ?? "—"}</td><td>{u.areaSqft ?? "—"}</td><td>{u.activeMembers}</td><td>{u.status}</td></tr>)}{!units.length && <tr><td colSpan={5} className="empty">હજુ ફ્લેટ ઉમેર્યા નથી.</td></tr>}</tbody></table></div>
        </section>
        <section className="panel">
          <div className="section-title"><h2>સભ્યોની યાદી</h2><span>{members.length} shown</span></div>
          <div className="inline"><input value={search} onChange={e=>setSearch(e.target.value)} placeholder="નામ / ફોન / ફ્લેટ / Role શોધો" onKeyDown={e=>e.key==="Enter" && loadMembers(1)} /><button className="secondary" onClick={()=>loadMembers(1)} disabled={busy}>Search</button></div>
          <div className="table-wrap"><table><thead><tr><th>નામ</th><th>ફોન</th><th>ફ્લેટ</th><th>Role</th><th>Status</th></tr></thead>
            <tbody>{members.map(m=><tr key={m.membershipId}><td>{m.name || "—"}</td><td>{m.phone}</td><td><select aria-label="સભ્યનો ફ્લેટ" value={units.find(u=>u.unitNumber===m.unit)?.unitId || ""} onChange={e=>assignFlat(m.membershipId,e.target.value)} disabled={busy}><option value="">ફ્લેટ પસંદ કરો</option>{units.filter(u=>u.status==="active").map(u=><option key={u.unitId} value={u.unitId}>{u.unitNumber}</option>)}</select></td><td>{m.role}</td><td><span className={m.status==="active"?"active":"status"}>{m.status}</span></td></tr>)}
            {!members.length && <tr><td colSpan={5} className="empty">કોઈ સભ્ય મળ્યા નથી.</td></tr>}</tbody></table></div>
          <div className="pager"><button className="secondary" disabled={busy || page<=1} onClick={()=>loadMembers(page-1)}>Previous</button><span>Page {page}</span><button className="secondary" disabled={busy || members.length<25} onClick={()=>loadMembers(page+1)}>Next</button></div>
        </section>
        <section className="panel">
          <h2>નવા સભ્યને આમંત્રણ આપો</h2>
          <form onSubmit={createInvite}>
            <label>સભ્યનો મોબાઇલ નંબર</label><input value={invitePhone} onChange={e=>setInvitePhone(e.target.value)} placeholder="+919876543210" required />
            <label>Role</label><select value={inviteRole} onChange={e=>setInviteRole(e.target.value)}><option value="resident">Resident</option><option value="committee_member">Committee Member</option><option value="guard">Guard</option></select>
            <label>ફ્લેટ (વૈકલ્પિક)</label><select value={inviteUnit} onChange={e=>setInviteUnit(e.target.value)}><option value="">ફ્લેટ પસંદ કરો</option>{units.filter(u=>u.status==="active").map(u=><option key={u.unitId} value={u.unitId}>{u.unitNumber}</option>)}</select>
            <button disabled={busy}>{busy ? "Please wait..." : "Create Invitation"}</button>
          </form>
          {inviteSecret && <div className="secret"><strong>Invitation Secret (ફક્ત એક વખત દેખાશે)</strong><code>{inviteSecret}</code><button className="secondary" onClick={()=>navigator.clipboard.writeText(inviteSecret)}>Copy Secret</button></div>}
          <div className="table-wrap"><table><thead><tr><th>ફોન</th><th>Role</th><th>ફ્લેટ</th><th>Status</th><th>Expiry</th><th></th></tr></thead>
            <tbody>{invitations.map(i=><tr key={i.invitationId}><td>{i.phone}</td><td>{i.role}</td><td>{i.unit ?? "—"}</td><td>{i.status}</td><td>{new Date(i.expiresAt).toLocaleString()}</td>
              <td>{i.status === "pending" && <button className="secondary" disabled={busy} onClick={()=>revokeInvitation(i.invitationId)}>Revoke</button>}</td></tr>)}
            {!invitations.length && <tr><td colSpan={6} className="empty">કોઈ આમંત્રણ નથી.</td></tr>}</tbody></table></div>
        </section>
      </>}
      {societyLoaded && tab === "billing" && <BillingPanel {...panelProps} />}
      {societyLoaded && tab === "accounts" && <AccountsPanel {...panelProps} />}
      {societyLoaded && tab === "visitors" && <VisitorsPanel {...panelProps} />}
      {societyLoaded && tab === "complaints" && <ComplaintsPanel {...panelProps} />}
      {societyLoaded && tab === "notices" && <NoticesPanel {...panelProps} />}
    </>}
    {message && <p className="message" role="status">{message}</p>}
    <footer>Society One · Demo / Pilot administration</footer>
  </main>;
}
