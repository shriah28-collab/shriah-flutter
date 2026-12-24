// Port of src/lib/employee-login.functions.ts (cloudflare-migration branch).
import type { Action, Ctx } from "./index.ts";

const USERNAME_RE = /^[a-z0-9._-]+$/;
function username(v: unknown): string {
  const s = String(v ?? "").trim().toLowerCase();
  if (s.length < 2 || s.length > 60 || !USERNAME_RE.test(s)) throw new Error("Use letters, numbers, dot, dash or underscore");
  return s;
}
function password(v: unknown): string {
  const s = String(v ?? "");
  if (s.length < 6) throw new Error("Password must be at least 6 characters");
  if (s.length > 128) throw new Error("Password is too long");
  return s;
}
function uuid(v: unknown): string {
  const s = String(v ?? "");
  if (!/^[0-9a-f-]{36}$/i.test(s)) throw new Error("Invalid id");
  return s;
}

export async function assertAdmin(ctx: Ctx) {
  const { data, error } = await ctx.supabase.from("user_roles").select("role").eq("user_id", ctx.userId);
  if (error) throw new Error(error.message);
  const roles = (data ?? []).map((r: any) => String(r.role));
  if (!roles.includes("admin") && !roles.includes("super_admin")) throw new Error("Admins only");
}

// A Manager (admin) or Super Admin account can be changed only by a Super Admin.
// Your own account is not checked here (own password is changed through changeMyPassword).
async function assertProtectedTarget(ctx: Ctx, userId: string) {
  if (userId === ctx.userId) return;
  const { data, error } = await ctx.admin.from("user_roles").select("role").eq("user_id", userId).in("role", ["admin", "super_admin"]);
  if (error) throw new Error("Could not check the account level. Try again."); // unknown is never a yes
  if (!data?.length) return;
  const { data: mine } = await ctx.supabase.from("user_roles").select("role").eq("user_id", ctx.userId).eq("role", "super_admin").maybeSingle();
  if (!mine) throw new Error("Only a Super Admin can modify a Manager or Super Admin account");
}

async function getEmployee(db: any, id: string) {
  const { data, error } = await db.from("employees").select("id,name,mobile,user_id").eq("id", id).maybeSingle();
  if (error) throw new Error(error.message);
  if (!data) throw new Error("Employee not found");
  return data as { id: string; name: string; mobile: string | null; user_id: string | null };
}

const LABELS: Record<string, string> = {
  login_created: "Login Account Created", login_username_changed: "Username Changed",
  login_password_reset: "Password Reset", login_enabled: "Login Enabled", login_disabled: "Login Disabled",
  login_linked: "Existing Login Linked", employee_activated: "Employee Activated", employee_inactivated: "Employee Inactivated", login_unlinked: "Login Unlinked",
};

async function log(db: any, actor: string, target: string | null, action: string, emp: { id: string; name: string }, extra: Record<string, unknown> = {}) {
  await db.from("rba_audit_logs").insert({ actor_user_id: actor, target_user_id: target, action_type: action, new_value: { employee_id: emp.id, employee_name: emp.name, ...extra } });
  await db.from("entity_history").insert({
    entity_type: "employee_login", entity_id: emp.id, action: "update", changed_by: actor,
    changes: { event: LABELS[action] ?? action, employee: emp.name, ...extra },
  });
}

async function usernameTaken(db: any, u: string, exceptUserId?: string | null) {
  const { data } = await db.from("profiles").select("id").ilike("username", u).limit(5);
  if ((data ?? []).some((r: any) => r.id !== exceptUserId)) return true;
  const { data: em } = await db.from("profiles").select("id").ilike("email", `${u}@users.local`).limit(5);
  return (em ?? []).some((r: any) => r.id !== exceptUserId);
}

export const employeeActions: Record<string, Action> = {
  async checkLoginUsername(d, ctx) {
    await assertAdmin(ctx);
    return { available: !(await usernameTaken(ctx.admin, username(d.username), d.except_user_id ?? null)) };
  },

  async getEmployeeLogin(d, ctx) {
    await assertAdmin(ctx);
    const db = ctx.admin;
    const id = uuid(d.user_id);
    const { data: p } = await db.from("profiles").select("id,full_name,email,username,is_disabled").eq("id", id).maybeSingle();
    const { data: au } = await db.auth.admin.getUserById(id);
    const u = au?.user;
    if (!p && !u) return { exists: false };
    return {
      exists: true,
      username: p?.username ?? null,
      email: p?.email ?? u?.email ?? null,
      full_name: p?.full_name ?? null,
      disabled: !!p?.is_disabled || (!!(u as any)?.banned_until && new Date((u as any).banned_until) > new Date()),
      last_sign_in_at: u?.last_sign_in_at ?? null,
    };
  },

  async listUnlinkedLogins(_d, ctx) {
    await assertAdmin(ctx);
    const db = ctx.admin;
    const { data: profiles } = await db.from("profiles").select("id,full_name,email,username").order("full_name");
    const { data: emps } = await db.from("employees").select("user_id").not("user_id", "is", null);
    const linked = new Set((emps ?? []).map((e: any) => e.user_id));
    return { users: (profiles ?? []).filter((p: any) => !linked.has(p.id)) };
  },

  async createEmployeeLogin(d, ctx) {
    await assertAdmin(ctx);
    const db = ctx.admin;
    const emp = await getEmployee(db, uuid(d.employee_id));
    const uname = username(d.username);
    const pw = password(d.password);
    const roles: { role_id: string; scope: "specific" | "all_view" | "hide"; shop_ids: string[] }[] = (d.roles ?? []).slice(0, 30);
    if (emp.user_id) throw new Error("This employee already has a login account");
    if (await usernameTaken(db, uname)) throw new Error("This username is already taken");
    const email = `${uname}@users.local`;
    const { data: created, error } = await db.auth.admin.createUser({
      email, password: `Erp-${crypto.randomUUID()}-Session!9`, email_confirm: true, user_metadata: { full_name: emp.name, username: uname },
    });
    if (error) throw new Error(/registered|exists/i.test(error.message) ? "This username is already taken" : error.message);
    const uid = created.user!.id;
    try {
      const { error: pe } = await db.from("profiles").upsert({ id: uid, email, full_name: emp.name, username: uname, is_disabled: false });
      if (pe) throw new Error(pe.message);
      const { error: pwe } = await db.rpc("set_erp_user_password", { _user_id: uid, _password: pw });
      if (pwe) throw new Error(pwe.message);
      const { data: hasRole } = await db.from("user_roles").select("role").eq("user_id", uid).limit(1);
      if (!hasRole?.length) await db.from("user_roles").insert({ user_id: uid, role: "staff" });
      const { error: le } = await db.from("employees").update({ user_id: uid }).eq("id", emp.id);
      if (le) throw new Error(le.message);
      const merged = new Map<string, { role_id: string; scope: "specific" | "all_view" | "hide"; shop_ids: string[] }>();
      const rank = { hide: 0, specific: 1, all_view: 2 } as const;
      for (const r of roles) {
        const prev = merged.get(r.role_id);
        if (!prev) { merged.set(r.role_id, { ...r, shop_ids: [...(r.shop_ids ?? [])] }); continue; }
        if (rank[r.scope] > rank[prev.scope]) prev.scope = r.scope;
        prev.shop_ids = [...new Set([...prev.shop_ids, ...(r.shop_ids ?? [])])];
      }
      for (const r of merged.values()) {
        const { data: ur, error: re } = await db.from("rba_user_roles").upsert({
          user_id: uid, role_id: r.role_id, status: "active", all_shops: r.scope === "all_view", shop_scope: r.scope, assigned_by: ctx.userId,
        }, { onConflict: "user_id,role_id" }).select("id").single();
        if (re) throw new Error(`Role assignment failed: ${re.message}`);
        const ids = r.scope === "specific" ? [...new Set(r.shop_ids)] : [];
        await db.from("rba_role_shop_scope").delete().eq("user_role_id", ur.id);
        if (ids.length) {
          const { error: se } = await db.from("rba_role_shop_scope").insert(ids.map((shop_id) => ({ user_role_id: ur.id, shop_id })));
          if (se) throw new Error(`Shop scope failed: ${se.message}`);
        }
      }
    } catch (e) {
      await db.from("employees").update({ user_id: null }).eq("id", emp.id);
      await db.from("rba_user_roles").delete().eq("user_id", uid);
      await db.auth.admin.deleteUser(uid);
      throw e;
    }
    await log(db, ctx.userId, uid, "login_created", emp, { username: uname, roles: roles.length });
    return { user_id: uid };
  },

  async linkEmployeeLogin(d, ctx) {
    await assertAdmin(ctx);
    const db = ctx.admin;
    const emp = await getEmployee(db, uuid(d.employee_id));
    const userId = d.user_id ? uuid(d.user_id) : null;
    if (userId) await assertProtectedTarget(ctx, userId);
    if (emp.user_id && emp.user_id !== userId) await assertProtectedTarget(ctx, emp.user_id);
    if (userId) {
      const { data: other } = await db.from("employees").select("id").eq("user_id", userId).neq("id", emp.id).limit(1);
      if (other?.length) throw new Error("That login is already linked to another employee");
    }
    const { error } = await db.from("employees").update({ user_id: userId }).eq("id", emp.id);
    if (error) throw new Error(error.message);
    if (userId) await log(db, ctx.userId, userId, "login_linked", emp);
    else if (emp.user_id) await log(db, ctx.userId, emp.user_id, "login_unlinked", emp);
    return { ok: true };
  },

  async changeEmployeeUsername(d, ctx) {
    await assertAdmin(ctx);
    const db = ctx.admin;
    const emp = await getEmployee(db, uuid(d.employee_id));
    const uname = username(d.username);
    if (!emp.user_id) throw new Error("No login account");
    await assertProtectedTarget(ctx, emp.user_id);
    if (await usernameTaken(db, uname, emp.user_id)) throw new Error("This username is already taken");
    const { data: p } = await db.from("profiles").select("username,email").eq("id", emp.user_id).maybeSingle();
    const upd: any = { username: uname };
    if (!p?.email || /@users\.local$/i.test(p.email)) {
      const email = `${uname}@users.local`;
      const { error } = await db.auth.admin.updateUserById(emp.user_id, { email, email_confirm: true });
      if (error) throw new Error(error.message);
      upd.email = email;
    }
    const { error } = await db.from("profiles").update(upd).eq("id", emp.user_id);
    if (error) throw new Error(error.message);
    await log(db, ctx.userId, emp.user_id, "login_username_changed", emp, { from: p?.username ?? null, to: uname });
    return { ok: true };
  },

  async resetEmployeePassword(d, ctx) {
    await assertAdmin(ctx);
    const db = ctx.admin;
    const emp = await getEmployee(db, uuid(d.employee_id));
    const pw = password(d.password);
    if (!emp.user_id) throw new Error("No login account");
    await assertProtectedTarget(ctx, emp.user_id);
    const { error: ae } = await db.auth.admin.updateUserById(emp.user_id, { password: `Erp-${crypto.randomUUID()}-Session!9` });
    if (ae) throw new Error(ae.message);
    const { error } = await db.rpc("set_erp_user_password", { _user_id: emp.user_id, _password: pw });
    if (error) throw new Error(error.message);
    await log(db, ctx.userId, emp.user_id, "login_password_reset", emp);
    return { ok: true };
  },

  async setEmployeeLoginDisabled(d, ctx) {
    await assertAdmin(ctx);
    const db = ctx.admin;
    const emp = await getEmployee(db, uuid(d.employee_id));
    const disabled = !!d.disabled;
    if (!emp.user_id) throw new Error("No login account");
    if (emp.user_id === ctx.userId && disabled) throw new Error("You cannot disable your own login");
    await assertProtectedTarget(ctx, emp.user_id);
    const { data: st } = await db.from("employees").select("status").eq("id", emp.id).single();
    if (!disabled && st?.status === "inactive") throw new Error("Activate the employee first — inactive employees cannot log in");
    const { error } = await db.auth.admin.updateUserById(emp.user_id, { ban_duration: disabled ? "876000h" : "none" });
    if (error) throw new Error(error.message);
    await db.from("profiles").update({ is_disabled: disabled }).eq("id", emp.user_id);
    await log(db, ctx.userId, emp.user_id, disabled ? "login_disabled" : "login_enabled", emp);
    return { ok: true };
  },

  async setEmployeeStatus(d, ctx) {
    await assertAdmin(ctx);
    const db = ctx.admin;
    const emp = await getEmployee(db, uuid(d.employee_id));
    const active = !!d.active;
    if (emp.user_id) {
      if (emp.user_id === ctx.userId && !active) throw new Error("You cannot make yourself inactive");
      await assertProtectedTarget(ctx, emp.user_id);
    }
    const { data: prev } = await db.from("employees").select("status").eq("id", emp.id).single();
    const { error } = await db.from("employees").update({ status: active ? "active" : "inactive" }).eq("id", emp.id);
    if (error) throw new Error(error.message);
    if (emp.user_id) {
      const { data: p } = await db.from("profiles").select("is_disabled").eq("id", emp.user_id).maybeSingle();
      const ban = !active ? "876000h" : p?.is_disabled ? null : "none";
      if (ban) await db.auth.admin.updateUserById(emp.user_id, { ban_duration: ban });
    }
    await log(db, ctx.userId, emp.user_id, active ? "employee_activated" : "employee_inactivated", emp, { from: prev?.status ?? null, to: active ? "active" : "inactive" });
    return { ok: true };
  },
};
