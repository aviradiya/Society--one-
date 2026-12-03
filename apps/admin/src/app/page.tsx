"use client";

import { FormEvent, useEffect, useState } from "react";
import { ConfirmationResult, RecaptchaVerifier, signInWithPhoneNumber, signOut } from "firebase/auth";
import { getFirebaseAuth } from "@/lib/firebase";

type Member = {
  membershipId: string; userId: string; name: string | null; phone: string;
  role: string; unit: string | null; status: string; joinedAt: string | null;
};
type Directory = { items: Member[]; page: number; pageSize: number };
type Invitation = { invitationId: string; phone: string; role: string; unit: string | null; status: string; expiresAt: string; createdAt: string };
type InvitationList = { items: Invitation[]; page: number; pageSize: number };
type Unit = { unitId: string; unitNumber: string; floorNumber: number | null; areaSqft: number | null; status: string; blockName: string | null; activeMembers: number };

export default function HomePage() {
  const [phone, setPhone] = useState("+91");
  const [otp, setOtp] = useState("");
  const [confirmation, setConfirmation] = useState<ConfirmationResult | null>(null);
  const [societyId, setSocietyId] = useState("");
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
      setToken(idToken); setMessage("Login successful. Enter your Society ID to load members.");
    } catch { setMessage("OTP is incorrect or expired. Please try again."); }
    finally { setBusy(false); }
  }

  async function api(path: string, init: RequestInit = {}) {
    const response = await fetch(`${process.env.NEXT_PUBLIC_API_BASE_URL}${path}`, {
      ...init, headers: {
        "Content-Type": "application/json", Authorization: `Bearer ${token}`,
        "X-Society-Id": societyId, ...(init.headers || {}),
      },
    });
    const data = await response.json().catch(() => ({}));
    if (!response.ok) throw new Error(data.message || "Request failed");
    return data;
  }

  async function loadMembers(nextPage = page) {
    setBusy(true); setMessage("");
    try {
      const data = await api(`/society/invitations/members?page=${nextPage}&pageSize=25&search=${encodeURIComponent(search)}`) as Directory;
      setMembers(data.items); setPage(data.page); await loadUnits(); await loadInvitations(); await loadUnits(); await loadInvitations();
    } catch (error) { setMessage(error instanceof Error ? error.message : "Members could not be loaded"); }
    finally { setBusy(false); }
  }

  async function loadUnits() {
    try {
      const data = await api("/society/units?page=1&pageSize=100") as { items: Unit[] };
      setUnits(data.items);
    } catch (error) { setMessage(error instanceof Error ? error.message : "Flats could not be loaded"); }
  }

  async function createUnit(event: FormEvent) {
    event.preventDefault(); setBusy(true); setMessage("");
    try {
      await api("/society/units", { method: "POST", body: JSON.stringify({
        unitNumber: newUnitNumber.trim(),
        floorNumber: newFloor.trim() === "" ? null : Number(newFloor),
        areaSqft: newArea.trim() === "" ? null : Number(newArea),
      }) });
      setNewUnitNumber(""); setNewFloor(""); setNewArea("");
      await loadUnits(); setMessage("ફ્લેટ સફળતાપૂર્વક ઉમેરાયો.");
    } catch (error) { setMessage(error instanceof Error ? error.message : "Flat could not be created"); }
    finally { setBusy(false); }
  }

  async function assignFlat(membershipId: string, unitId: string) {
    setBusy(true); setMessage("");
    try {
      await api(`/society/units/members/${membershipId}/flat`, {
        method: "PATCH", body: JSON.stringify({ unitId: unitId || null }),
      });
      await loadMembers(page); setMessage("સભ્યનો ફ્લેટ અપડેટ થયો.");
    } catch (error) { setMessage(error instanceof Error ? error.message : "Flat assignment failed"); }
    finally { setBusy(false); }
  }

  async function loadUnits() {
    try {
      const data = await api("/society/units?page=1&pageSize=100") as { items: Unit[] };
      setUnits(data.items);
    } catch (error) { setMessage(error instanceof Error ? error.message : "Flats could not be loaded"); }
  }

  async function createUnit(event: FormEvent) {
    event.preventDefault(); setBusy(true); setMessage("");
    try {
      await api("/society/units", { method: "POST", body: JSON.stringify({
        unitNumber: newUnitNumber.trim(),
        floorNumber: newFloor.trim() === "" ? null : Number(newFloor),
        areaSqft: newArea.trim() === "" ? null : Number(newArea),
      }) });
      setNewUnitNumber(""); setNewFloor(""); setNewArea("");
      await loadUnits(); setMessage("ફ્લેટ સફળતાપૂર્વક ઉમેરાયો.");
    } catch (error) { setMessage(error instanceof Error ? error.message : "Flat could not be created"); }
    finally { setBusy(false); }
  }

  async function assignFlat(membershipId: string, unitId: string) {
    setBusy(true); setMessage("");
    try {
      await api(`/society/units/members/${membershipId}/flat`, { method: "PATCH", body: JSON.stringify({ unitId: unitId || null }) });
      await loadMembers(page); setMessage("સભ્યનો ફ્લેટ અપડેટ થયો.");
    } catch (error) { setMessage(error instanceof Error ? error.message : "Flat assignment failed"); }
    finally { setBusy(false); }
  }

  async function loadInvitations() {
    setBusy(true); setMessage("");
    try {
      const data = await api("/society/invitations?page=1&pageSize=50") as InvitationList;
      setInvitations(data.items);
    } catch (error) { setMessage(error instanceof Error ? error.message : "Invitations could not be loaded"); }
    finally { setBusy(false); }
  }

  async function revokeInvitation(invitationId: string) {
    if (!window.confirm("આ આમંત્રણ રદ કરવું છે?")) return;
    setBusy(true); setMessage("");
    try {
      await api(`/society/invitations/${invitationId}`, { method: "DELETE" });
      setMessage("Invitation revoked.");
      await loadInvitations();
    } catch (error) { setMessage(error instanceof Error ? error.message : "Invitation could not be revoked"); }
    finally { setBusy(false); }
  }

  async function createInvite(event: FormEvent) {
    event.preventDefault(); setBusy(true); setMessage(""); setInviteSecret("");
    try {
      const result = await api("/society/invitations", {
        method: "POST",
        body: JSON.stringify({ phoneE164: invitePhone.trim(), roleCode: inviteRole, unitId: inviteUnit.trim() || null }),
      }) as { secret: string; expiresAt: string };
      setInviteSecret(result.secret);
      await loadInvitations();
      setMessage(`Invitation created. Expires: ${new Date(result.expiresAt).toLocaleString()}`);
    } catch (error) { setMessage(error instanceof Error ? error.message : "Invitation could not be created"); }
    finally { setBusy(false); }
  }

  async function logout() {
    await signOut(getFirebaseAuth()); setToken(""); setConfirmation(null); setMembers([]); setMessage("You have been logged out.");
  }

  return <main className="shell">
    <header><div><p className="eyebrow">SOCIETY ONE</p><h1>Society Admin Panel</h1><p className="sub">સભ્યો અને આમંત્રણ વ્યવસ્થા</p></div>{token && <button className="secondary" onClick={logout}>Logout</button>}</header>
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
        <div className="inline"><input value={societyId} onChange={e=>setSocietyId(e.target.value)} placeholder="Society UUID" /><button disabled={!societyId || busy} onClick={()=>loadMembers(1)}>Load Members</button></div>
        <p className="hint">આ ID તમારા Society Admin account માટે backend માં નોંધાયેલ Society નું હોવું જોઈએ.</p>
      </section>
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
          {!members.length && <tr><td colSpan={5} className="empty">સભ્યોની યાદી લોડ કરો.</td></tr>}</tbody></table></div>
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
      </section>
    </>}
    {message && <p className="message" role="status">{message}</p>}
    <footer>Society One · Demo / Pilot administration</footer>
  </main>;
}
