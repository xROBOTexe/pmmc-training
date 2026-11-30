// PMMC captain accounts: sign-up (pending until staff validates), login (3 tries -> 15 min lock), password change,
// staff reset / refuse / archive / restore.
// Deploy with:  npx supabase functions deploy captain-auth --no-verify-jwt
// Secrets:      CAPTAIN_PEPPER (required, 32+ random chars), CAPTAIN_EMAIL_DOMAIN (optional)
//
// Why a pepper: the password stored in Supabase Auth is HMAC(pepper, uid:password). Only this function knows
// the pepper, so nobody can bypass the lockout by calling Supabase Auth directly with a guessed password.
import { createClient, type SupabaseClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });

const URL_ = Deno.env.get("SUPABASE_URL") || "";
const ANON = Deno.env.get("SUPABASE_ANON_KEY") || "";
const SERVICE = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
const PEPPER = Deno.env.get("CAPTAIN_PEPPER") || "";
const DOMAIN = Deno.env.get("CAPTAIN_EMAIL_DOMAIN") || "captains.pmmc.invalid";

const UID_RE = /^[0-9]{5,12}$/;
const emailFor = (uid: string) => `uid${uid}@${DOMAIN}`;
// Archived / refused accounts move to a parked login email, so the in-game ID can sign up again.
const parkedEmail = (userId: string) => `archived-${userId}@${DOMAIN}`;
const park = (admin: SupabaseClient, userId: string) =>
  admin.auth.admin.updateUserById(userId, { email: parkedEmail(userId), email_confirm: true, ban_duration: "876000h" });

async function derive(uid: string, password: string): Promise<string> {
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(PEPPER), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const sig = await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(`${uid}:${password}`));
  return Array.from(new Uint8Array(sig)).map((b) => b.toString(16).padStart(2, "0")).join("");
}

function tempPassword(): string {
  const chars = "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789";
  const buf = new Uint8Array(10);
  crypto.getRandomValues(buf);
  return Array.from(buf, (b) => chars[b % chars.length]).join("");
}

const goodPassword = (p: unknown, uid: string) =>
  typeof p === "string" && p.length >= 8 && p.length <= 72 && p !== uid && !/^(.)\1+$/.test(p);

function clientIp(req: Request): string {
  return (req.headers.get("x-forwarded-for") || "").split(",")[0].trim() || req.headers.get("cf-connecting-ip") || "?";
}

async function signIn(uid: string, password: string) {
  const anon = createClient(URL_, ANON, { auth: { persistSession: false } });
  return anon.auth.signInWithPassword({ email: emailFor(uid), password: await derive(uid, password) });
}

const sessionOut = (s: { access_token: string; refresh_token: string; expires_at?: number } | null) =>
  s ? { access_token: s.access_token, refresh_token: s.refresh_token, expires_at: s.expires_at } : null;

async function login(admin: SupabaseClient, uid: string, password: string) {
  const { data: lockedUntil } = await admin.rpc("svc_login_locked", { p_uid: uid });
  if (lockedUntil) return json({ error: "LOCKED", locked_until: lockedUntil }, 423);
  const { data, error } = await signIn(uid, password);
  if (error || !data.session) {
    const { data: until } = await admin.rpc("svc_login_record", { p_uid: uid, p_ok: false });
    return json({ error: until ? "LOCKED" : "BAD_LOGIN", locked_until: until || null }, until ? 423 : 401);
  }
  await admin.rpc("svc_login_record", { p_uid: uid, p_ok: true });
  // Correct password, but the account must be validated by staff before any session is handed out
  const { data: status } = await admin.rpc("svc_captain_status", { p_uid: uid });
  if (status !== "active") {
    try { await admin.auth.admin.signOut(data.session.access_token); } catch { /* session is never returned anyway */ }
    return json({ error: status === "pending" ? "PENDING" : "BAD_LOGIN" }, status === "pending" ? 403 : 401);
  }
  return json({ session: sessionOut(data.session) });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ error: "METHOD" }, 405);
  if (!URL_ || !ANON || !SERVICE) return json({ error: "SERVER_CONFIG" }, 500);
  if (PEPPER.length < 32) return json({ error: "MISSING_PEPPER" }, 500);

  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return json({ error: "BAD_JSON" }, 400); }
  const action = String(body.action || "");
  const admin = createClient(URL_, SERVICE, { auth: { persistSession: false } });

  // ---------------- public actions
  if (action === "signup") {
    const uid = String(body.uid || "").trim();
    const ign = String(body.ign || "").trim();
    const discord = String(body.discord || "").trim();
    const password = body.password;
    if (!UID_RE.test(uid)) return json({ error: "BAD_UID" }, 400);
    if (ign.length < 2 || ign.length > 20) return json({ error: "BAD_IGN" }, 400);
    if (discord.length < 2 || discord.length > 40) return json({ error: "BAD_DISCORD" }, 400);
    if (!goodPassword(password, uid)) return json({ error: "WEAK_PASSWORD" }, 400);
    if (body.accept !== true) return json({ error: "NOT_ACCEPTED" }, 400);

    const { data: allowed } = await admin.rpc("svc_signup_allowed", { p_ip: clientIp(req) });
    if (!allowed) return json({ error: "TOO_MANY_SIGNUPS" }, 429);
    const { data: taken } = await admin.rpc("svc_uid_taken", { p_uid: uid });
    if (taken) return json({ error: "UID_TAKEN" }, 409);

    const { data: created, error: cErr } = await admin.auth.admin.createUser({
      email: emailFor(uid), password: await derive(uid, password as string), email_confirm: true,
      app_metadata: { pmmc_role: "captain" },
    });
    if (cErr || !created.user) return json({ error: "SIGNUP_FAILED", detail: cErr?.message || "" }, 400);
    const { error: pErr } = await admin.rpc("svc_captain_create", { p_user: created.user.id, p_uid: uid, p_ign: ign, p_discord: discord });
    if (pErr) {
      await admin.auth.admin.deleteUser(created.user.id);
      return json({ error: pErr.message.includes("duplicate") ? "UID_TAKEN" : "SIGNUP_FAILED" }, 409);
    }
    // No session: the account waits for staff validation
    return json({ pending: true }, 201);
  }

  if (action === "login") {
    const uid = String(body.uid || "").trim();
    const password = String(body.password || "");
    if (!UID_RE.test(uid) || !password) return json({ error: "BAD_LOGIN" }, 401);
    return await login(admin, uid, password);
  }

  // ---------------- actions that need a logged-in user
  const authHeader = req.headers.get("Authorization") || "";
  if (!authHeader.startsWith("Bearer ")) return json({ error: "UNAUTHORIZED" }, 401);
  const asUser = createClient(URL_, ANON, { global: { headers: { Authorization: authHeader } }, auth: { persistSession: false } });
  const { data: who, error: whoErr } = await asUser.auth.getUser(authHeader.slice(7));
  if (whoErr || !who.user) return json({ error: "UNAUTHORIZED" }, 401);

  if (action === "change_password") {
    const { data: dash, error: dErr } = await asUser.rpc("captain_dashboard");
    if (dErr || !dash) return json({ error: "NOT_CAPTAIN" }, 403);
    const uid = String(dash.captain.game_uid);
    const next = body.next_password;
    if (!goodPassword(next, uid)) return json({ error: "WEAK_PASSWORD" }, 400);
    // verify the current password through the same lockout as login
    const { data: lockedUntil } = await admin.rpc("svc_login_locked", { p_uid: uid });
    if (lockedUntil) return json({ error: "LOCKED", locked_until: lockedUntil }, 423);
    const { error: vErr } = await signIn(uid, String(body.current_password || ""));
    if (vErr) {
      const { data: until } = await admin.rpc("svc_login_record", { p_uid: uid, p_ok: false });
      return json({ error: until ? "LOCKED" : "BAD_LOGIN", locked_until: until || null }, until ? 423 : 401);
    }
    const { error: uErr } = await admin.auth.admin.updateUserById(who.user.id, { password: await derive(uid, next as string) });
    if (uErr) return json({ error: "UPDATE_FAILED" }, 500);
    await asUser.rpc("captain_password_changed");
    await admin.rpc("svc_login_record", { p_uid: uid, p_ok: true });
    const { data } = await signIn(uid, next as string);
    return json({ session: sessionOut(data?.session ?? null) });
  }

  // staff actions: role checked with the caller's own token
  const { data: role } = await asUser.rpc("staff_whoami");
  if (!role) return json({ error: "FORBIDDEN" }, 403);

  if (action === "staff_reset") {
    const userId = String(body.user_id || "");
    const uid = String(body.game_uid || "");
    const { data: owner } = await admin.rpc("svc_captain_user", { p_uid: uid });
    if (!owner || owner !== userId) return json({ error: "NO_SUCH_CAPTAIN" }, 404);
    const temp = tempPassword();
    const { error: uErr } = await admin.auth.admin.updateUserById(userId, { password: await derive(uid, temp) });
    if (uErr) return json({ error: "UPDATE_FAILED" }, 500);
    await admin.rpc("svc_set_must_change", { p_user: userId, p_flag: true });
    await admin.rpc("svc_audit", { p_actor: who.user.id, p_action: "captain.reset_password", p_target: userId, p_detail: { game_uid: uid } });
    return json({ temp_password: temp });
  }

  // Refuse a pending sign-up = archive with reason 'refused' (kept, never deleted). Any staff.
  if (action === "staff_refuse_captain") {
    const userId = String(body.user_id || "");
    const { data: uid, error: fErr } = await admin.rpc("svc_captain_refuse", { p_user: userId, p_actor: who.user.id });
    if (fErr || !uid) return json({ error: "NOT_PENDING" }, 409);
    await park(admin, userId);
    await admin.rpc("svc_audit", { p_actor: who.user.id, p_action: "captain.refuse", p_target: userId, p_detail: { game_uid: uid } });
    return json({ ok: true });
  }

  // Archive (never delete): block login, keep all data. Admin only.
  if (action === "staff_archive_captain") {
    if (role !== "admin") return json({ error: "NOT_ADMIN" }, 403);
    const userId = String(body.user_id || "");
    const { data: uid, error: aErr } = await admin.rpc("svc_captain_archive", { p_user: userId, p_actor: who.user.id });
    if (aErr || !uid) return json({ error: "NO_SUCH_CAPTAIN" }, 404);
    await park(admin, userId);
    await admin.rpc("svc_audit", { p_actor: who.user.id, p_action: "captain.archive", p_target: userId, p_detail: { game_uid: uid } });
    return json({ ok: true });
  }

  if (action === "staff_restore_captain") {
    if (role !== "admin") return json({ error: "NOT_ADMIN" }, 403);
    const userId = String(body.user_id || "");
    const { data: uidOf } = await admin.rpc("svc_captain_uid_of", { p_user: userId });
    if (!uidOf) return json({ error: "NO_SUCH_CAPTAIN" }, 404);
    const { data: takenNow } = await admin.rpc("svc_uid_taken", { p_uid: uidOf });
    if (takenNow) return json({ error: "UID_TAKEN" }, 409);
    // give the login email back first (fails if someone else holds it), then restore the row
    const { error: eErr } = await admin.auth.admin.updateUserById(userId, { email: emailFor(String(uidOf)), email_confirm: true, ban_duration: "none" });
    if (eErr) return json({ error: "UID_TAKEN" }, 409);
    const { data: uid, error: rErr } = await admin.rpc("svc_captain_restore", { p_user: userId });
    if (rErr || !uid) {
      await park(admin, userId);
      return json({ error: rErr && rErr.message.includes("UID_TAKEN") ? "UID_TAKEN" : "NO_SUCH_CAPTAIN" }, 409);
    }
    await admin.rpc("svc_audit", { p_actor: who.user.id, p_action: "captain.restore", p_target: userId, p_detail: { game_uid: uid } });
    return json({ ok: true });
  }

  return json({ error: "UNKNOWN_ACTION" }, 400);
});
