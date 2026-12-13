// Login & Security actions: 1:1 ports of the web's password.functions.ts and settings-admin.functions.ts
// (getLoginSecurity, forceLogoutUser, changeMyPassword, adminSetPassword, revealUserPassword).
import type { Action } from "./index.ts";

const uuid = (v: unknown) => {
  const s = String(v ?? "");
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(s)) throw new Error("Invalid user");
  return s;
};
const newPassword = (v: unknown) => {
  const s = String(v ?? "");
  if (s.length < 6) throw new Error("Password must be at least 6 characters");
  if (s.length > 128) throw new Error("Password is too long");
  return s;
};

async function roles(admin: any, userId: string): Promise<string[]> {
  const { data } = await admin.from("user_roles").select("role").eq("user_id", userId);
  return (data ?? []).map((r: any) => r.role);
}
async function assertAdmin(admin: any, userId: string, superOnly = false) {
  const r = await roles(admin, userId);
  const ok = superOnly ? r.includes("super_admin") : r.includes("admin") || r.includes("super_admin");
  if (!ok) throw new Error(superOnly ? "Only a Super Admin can do this" : "Administrator access required");
}
async function setPassword(admin: any, userId: string, password: string, by?: string) {
  const { error } = await admin.rpc("set_erp_user_password", { _user_id: userId, _password: password });
  if (error) throw new Error("Could not save the new password");
  // Encrypted copy so a Super Admin can see the current password later (best effort).
  try { await admin.rpc("pwcopy_store", { _user: userId, _password: password, _by: by ?? userId }); } catch { /* ignore */ }
}

export const securityActions: Record<string, Action> = {
  getLoginSecurity: async (_d, { admin, userId }) => {
    await assertAdmin(admin, userId);
    const { data, error } = await admin.rpc("settings_security_users");
    if (error) throw new Error(error.message);
    return { me: userId, users: data ?? [] };
  },
  forceLogoutUser: async (d, { admin, userId }) => {
    const target = uuid(d.userId);
    await assertAdmin(admin, userId, true);
    const { data: n, error } = await admin.rpc("settings_force_logout", { _user: target });
    if (error) throw new Error(error.message);
    try {
      await admin.from("app_operation_audit").insert({ module: "login-security", action: "force_logout", status: "success", user_id: userId, details: { target, sessions: n } });
    } catch { /* audit is best effort */ }
    return { sessions: Number(n ?? 0) };
  },
  changeMyPassword: async (d, { admin, userId }) => {
    const current = String(d.current ?? "");
    if (!current || current.length > 128) throw new Error("Current password is wrong");
    const password = newPassword(d.password);
    const { data: prof } = await admin.from("profiles").select("email").eq("id", userId).maybeSingle();
    if (!prof?.email) throw new Error("Account not found");
    const { data: match } = await admin.rpc("verify_erp_login", { _identifier: prof.email, _password: current });
    if (!Array.isArray(match) || !match[0]?.email) throw new Error("Current password is wrong");
    await setPassword(admin, userId, password);
    return { ok: true };
  },
  adminSetPassword: async (d, { admin, userId }) => {
    const target = uuid(d.userId);
    const password = newPassword(d.password);
    if (!(await roles(admin, userId)).includes("super_admin")) throw new Error("Only a Super Admin can do this");
    await setPassword(admin, target, password, userId);
    return { ok: true };
  },
  revealUserPassword: async (d, { admin, userId }) => {
    const target = uuid(d.userId);
    if (!(await roles(admin, userId)).includes("super_admin")) throw new Error("Only a Super Admin can do this");
    const { data: pw, error } = await admin.rpc("pwcopy_reveal", { _user: target });
    if (error) throw new Error("Could not read the password");
    try {
      await admin.from("app_operation_audit").insert({ module: "login-security", action: "reveal_password", status: "success", user_id: userId, details: { target } });
    } catch { /* best effort */ }
    return { password: (pw as string | null) ?? null };
  },
};
