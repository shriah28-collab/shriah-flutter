// Port of src/lib/rba/rba.functions.ts (same checks, same writes).
import type { Action, Ctx } from "./index.ts";

const str = (v: unknown, max: number) => String(v ?? "").trim().slice(0, max);
function uuid(v: unknown): string {
  const s = String(v ?? "");
  if (!/^[0-9a-f-]{36}$/i.test(s)) throw new Error("Invalid id");
  return s;
}
function pw(v: unknown, optional = false): string {
  const s = String(v ?? "");
  if (optional && !s) return "";
  if (s.length < 6) throw new Error("Password must be at least 6 characters");
  if (s.length > 128) throw new Error("Password is too long");
  return s;
}

async function assertManager(ctx: Ctx) {
  const { data, error } = await ctx.supabase.rpc("rba_can_manage");
  if (error) throw new Error(error.message);
  if (!data) throw new Error("You don't have permission to perform this action.");
}

async function isSuper(ctx: Ctx, uid: string) {
  const { data, error } = await ctx.admin.from("user_roles").select("role").eq("user_id", uid).eq("role", "super_admin");
  if (error) throw new Error("Could not check the account level. Try again."); // unknown is never a yes
  return !!data?.length;
}

export const rbaActions: Record<string, Action> = {
  async createRbaUser(d, ctx) {
    await assertManager(ctx);
    const full_name = str(d.full_name, 120);
    if (!full_name) throw new Error("Full name is required");
    const mobile = str(d.mobile, 32) || null;
    const email = str(d.email, 255).toLowerCase() || null;
    if (email && !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) throw new Error("Invalid email");
    const username = str(d.username, 60) || null;
    if (username && (username.length < 2 || !/^[a-zA-Z0-9._-]+$/.test(username))) throw new Error("Use letters, numbers, dot, dash or underscore");
    const password = pw(d.password);
    const active = d.active !== false;
    const avatar_url = str(d.avatar_url, 1000) || null;
    const handle = (username || (mobile ? mobile.replace(/\D/g, "") : ""))?.toLowerCase();
    const authEmail = email || (handle ? `${handle}@users.local` : null);
    if (!authEmail) throw new Error("Enter a mobile number, email or username");

    const { data: created, error } = await ctx.admin.auth.admin.createUser({
      email: authEmail,
      password: `Erp-${crypto.randomUUID()}-Session!9`,
      email_confirm: true,
      user_metadata: { full_name, username, mobile },
    });
    if (error) throw new Error(error.message.includes("already") ? "A user with this email, mobile or username already exists" : error.message);
    const id = created.user!.id;
    const fail = async (msg: string) => {
      await ctx.admin.auth.admin.deleteUser(id);
      throw new Error(msg);
    };
    const { error: pErr } = await ctx.admin.from("profiles").upsert({ id, email: authEmail, full_name, username, mobile, avatar_url, is_disabled: !active });
    if (pErr) await fail(pErr.message);
    const { error: pwErr } = await ctx.admin.rpc("set_erp_user_password", { _user_id: id, _password: password });
    if (pwErr) await fail(pwErr.message);
    if (!active) await ctx.admin.auth.admin.updateUserById(id, { ban_duration: "876000h" });
    return { id };
  },

  async updateRbaUser(d, ctx) {
    await assertManager(ctx);
    const user_id = uuid(d.user_id);
    const full_name = str(d.full_name, 120);
    if (!full_name) throw new Error("Full name is required");
    const mobile = str(d.mobile, 32) || null;
    const active = d.active !== false;
    const new_password = pw(d.new_password, true);
    const { data: adm, error: admErr } = await ctx.admin.from("user_roles").select("role").eq("user_id", user_id).in("role", ["admin", "super_admin"]);
    if (admErr) throw new Error(admErr.message);
    if (adm?.length) throw new Error("Manager and Super Admin accounts are changed from the account level menu");
    const { error } = await ctx.admin.from("profiles").update({ full_name, mobile, is_disabled: !active }).eq("id", user_id);
    if (error) throw new Error(error.message);
    const { error: bErr } = await ctx.admin.auth.admin.updateUserById(user_id, { ban_duration: active ? "none" : "876000h" });
    if (bErr) throw new Error(bErr.message);
    if (new_password) {
      const { error: pErr } = await ctx.admin.rpc("set_erp_user_password", { _user_id: user_id, _password: new_password });
      if (pErr) throw new Error(pErr.message);
    }
    return { ok: true };
  },

  async setAccountLevel(d, ctx) {
    const user_id = uuid(d.user_id);
    const level = String(d.level);
    if (!["staff", "manager", "super_admin"].includes(level)) throw new Error("Invalid level");
    if (!(await isSuper(ctx, ctx.userId))) throw new Error("Only a Super Admin can change account levels");
    if (user_id === ctx.userId && level !== "super_admin") throw new Error("You cannot lower your own level");
    // One transaction: the old level goes and the new one comes together, or nothing changes.
    const { error } = await ctx.admin.rpc("set_account_level", { _user: user_id, _level: level });
    if (error) throw new Error(error.message);
    return { ok: true };
  },

  async deleteRbaUser(d, ctx) {
    await assertManager(ctx);
    const user_id = uuid(d.user_id);
    if (user_id === ctx.userId) throw new Error("You cannot delete your own account");
    const { data: target, error: tErr } = await ctx.admin.from("user_roles").select("role").eq("user_id", user_id).in("role", ["admin", "super_admin"]);
    if (tErr) throw new Error(tErr.message);
    if (target?.length && !(await isSuper(ctx, ctx.userId))) throw new Error("Only a Super Admin can delete a Manager or Super Admin");
    // The login is closed for good, but the account row stays, so everything this person entered
    // (prices, sales, expenses) keeps its owner and nothing is deleted with it.
    const { error: banErr } = await ctx.admin.auth.admin.updateUserById(user_id, { ban_duration: "876000h", password: `Gone-${crypto.randomUUID()}-Closed!9` });
    if (banErr) throw new Error(banErr.message);
    const { error } = await ctx.admin.rpc("retire_user", { _user: user_id, _by: ctx.userId });
    if (error) {
      await ctx.admin.auth.admin.updateUserById(user_id, { ban_duration: "none" });
      throw new Error(error.message);
    }
    // Frees the username, email or mobile for a new account.
    await ctx.admin.auth.admin.updateUserById(user_id, { email: `deleted-${user_id}@users.local`, email_confirm: true });
    return { ok: true };
  },
};
