// Rules By Ahsan (src/routes/_app/rules-by-ahsan.tsx): users & role assignments, roles & permission keys.
import 'package:flutter/material.dart';

import '../ui/lucide.dart';
import '../core/calc.dart';
import '../core/i18n.dart';
import '../core/rules.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/widgets.dart';
import 'rules_extra.dart';

const baseRoleName = 'Basic';

class RbaData {
  final List<Map<String, dynamic>> users, roles, assigns, perms, shops, cashiers;
  final Map<String, Set<String>> keysBy;
  final Set<String> admins;
  RbaData(this.users, this.roles, this.assigns, this.perms, this.shops, this.cashiers, this.keysBy, this.admins);
}

Future<RbaData> loadRba() async {
  final r = await Future.wait<dynamic>([
    db.from('profiles').select('id,full_name,username,email,mobile,is_disabled'),
    db.from('user_roles').select('user_id,role'),
    db.from('rba_roles').select('id,name,description,icon,status').order('name'),
    db.from('rba_role_permissions').select('role_id,permission_key'),
    db.from('rba_user_roles').select('id,user_id,role_id,status,all_shops,shop_scope'),
    db.from('rba_role_shop_scope').select('user_role_id,shop_id'),
    db.from('rba_role_cashier_scope').select('user_role_id,cashier_id'),
    db.from('shops').select('id,name').eq('is_deleted', false).neq('status', 'archived').order('name'),
    db.from('cashiers').select('id,name,shop_id').eq('is_deleted', false).order('name'),
    db.from('rba_permissions').select('permission_key,module,section,feature,action,description').order('permission_key'),
  ]);
  final admins = rows(r[1]).where((x) => x['role'] == 'admin' || x['role'] == 'super_admin').map((x) => '${x['user_id']}').toSet();
  final supers = rows(r[1]).where((x) => x['role'] == 'super_admin').map((x) => '${x['user_id']}').toSet();
  final keysBy = <String, Set<String>>{};
  for (final x in rows(r[3])) {
    keysBy.putIfAbsent('${x['role_id']}', () => {}).add('${x['permission_key']}');
  }
  final baseIds = rows(r[2]).where((x) => x['name'] == baseRoleName).map((x) => x['id']).toSet();
  final ss = rows(r[5]), cs = rows(r[6]);
  final assigns = [
    for (final a in rows(r[4]))
      if (!baseIds.contains(a['role_id']))
        {
          ...a,
          'scope': a['shop_scope'] ?? (a['all_shops'] == true ? 'all_view' : 'specific'),
          'shopIds': ss.where((x) => x['user_role_id'] == a['id']).map((x) => '${x['shop_id']}').toList(),
          'cashierIds': cs.where((x) => x['user_role_id'] == a['id']).map((x) => '${x['cashier_id']}').toList(),
        },
  ];
  final users = [
    for (final p in rows(r[0]))
      {
        ...p,
        'name': '${p['full_name'] ?? ''}'.isNotEmpty ? p['full_name'] : ('${p['username'] ?? ''}'.isNotEmpty ? p['username'] : '${p['email'] ?? 'User'}'.split('@').first),
        'isAdmin': admins.contains('${p['id']}'),
        'isSuper': supers.contains('${p['id']}'),
      },
  ]..sort((a, b) => '${a['name']}'.compareTo('${b['name']}'));
  return RbaData(users, rows(r[2]).where((x) => !baseIds.contains(x['id'])).toList(), assigns, rows(r[9]), rows(r[7]), rows(r[8]), keysBy, admins);
}

class RulesScreen extends StatefulWidget {
  const RulesScreen({super.key});
  @override
  State<RulesScreen> createState() => _RulesScreenState();
}

class _RulesScreenState extends State<RulesScreen> {
  final _k = GlobalKey<AsyncBodyState>();
  final _k2 = GlobalKey<AsyncBodyState>();
  final _k3 = GlobalKey<AsyncBodyState>();
  Future<RbaData> _load() => loadRba();
  String q = '';

  @override
  Widget build(BuildContext context) {
    if (!AppSession.instance.access!.isAdmin) return EmptyState('Only admin can manage Rules & Permission.');
    return DefaultTabController(
      length: 7,
      child: Column(children: [
        const SizedBox(height: 8),
        TabBar(isScrollable: true, tabAlignment: TabAlignment.start, padding: const EdgeInsets.symmetric(horizontal: 10), tabs: [
          for (final t in ['Users', 'Roles', 'Overview', 'Tracking', 'Activity', 'Entry Rules', 'Login & Security']) Tab(text: tr(t)),
        ]),
        Expanded(
          child: TabBarView(children: [
            AsyncBody<RbaData>(key: _k, load: _load, builder: (context, d, reload) => _users(d, reload)),
            AsyncBody<RbaData>(key: _k2, load: _load, builder: (context, d, reload) => _roles(d, reload)),
            AsyncBody<RbaData>(key: _k3, load: _load, builder: (context, d, reload) => RbaOverviewTab(d: d)),
            const TrackingAccessTab(),
            const RbaAuditTab(),
            const EntryRulesTab(),
            const LoginSecurityTab(),
          ]),
        ),
      ]),
    );
  }

  String _roleName(RbaData d, dynamic id) => '${d.roles.where((r) => r['id'] == id).firstOrNull?['name'] ?? 'Role'}';

  Widget _users(RbaData d, Future<void> Function() reload) {
    final t = q.toLowerCase();
    final list = d.users.where((u) => t.isEmpty || '${u['name']} ${u['username'] ?? ''} ${u['mobile'] ?? ''}'.toLowerCase().contains(t)).toList();
    return ListView(padding: const EdgeInsets.fromLTRB(14, 10, 14, 24), children: [
      Row(children: [
        Expanded(child: TextField(decoration: InputDecoration(prefixIcon: const Icon(Lucide.search, size: 19), hintText: tr('Search users')), onChanged: (v) => setState(() => q = v.trim()))),
        const SizedBox(width: 8),
        SizedBox(
          width: 132,
          child: GradientButton(tr('Create User'), key: const Key('rba-create-user'), icon: Lucide.plus, height: 46, onPressed: () async {
            final id = await _createUser();
            if (id == null) return;
            await reload();
            final nd = await loadRba();
            final u = nd.users.where((x) => '${x['id']}' == id).firstOrNull;
            if (u != null && mounted) {
              await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _UserAccess(user: u, initial: nd)));
              reload();
            }
          }),
        ),
      ]),
      const SizedBox(height: 6),
      for (final u in list)
        Builder(builder: (c) {
          final as = d.assigns.where((a) => a['user_id'] == u['id']).toList();
          final admin = u['isAdmin'] == true;
          Future<void> open() async {
            await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _UserAccess(user: u, initial: d)));
            reload();
          }

          return Panel(
            key: Key('user-${u['id']}'),
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${u['name']}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
                    if ('${u['username'] ?? ''}'.isNotEmpty) Text('${u['username']}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  ]),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(999), border: Border.all(color: AppColors.border)),
                  child: Text(tr(u['is_disabled'] == true ? 'Disabled' : 'Active'), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: u['is_disabled'] == true ? AppColors.danger : AppColors.foreground)),
                ),
                if (!admin || _meSuper) _userMenu(u, d, reload, open),
              ]),
              const SizedBox(height: 8),
              Wrap(spacing: 5, runSpacing: 5, children: [
                if (admin)
                  Pill(tr(u['isSuper'] == true ? 'Super Admin · everything' : 'Manager · everything except Super Admin'))
                else if (as.isEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(999), border: Border.all(color: AppColors.border)),
                    child: Text(tr('No role'), style: const TextStyle(fontSize: 11)),
                  )
                else
                  for (final x in as)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(color: x['status'] == 'active' ? AppColors.primary : AppColors.soft, borderRadius: BorderRadius.circular(999)),
                      child: Text(_roleName(d, x['role_id']), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: x['status'] == 'active' ? Colors.white : AppColors.muted)),
                    ),
              ]),
              if (!admin) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(onPressed: open, icon: const Icon(Lucide.shield, size: 15), label: Text(tr('Manage Access'))),
              ],
            ]),
          );
        }),
    ]);
  }

  bool get _meSuper => AppSession.instance.access!.isSuperAdmin;

  Widget _userMenu(Map<String, dynamic> u, RbaData d, Future<void> Function() reload, Future<void> Function() open) {
    final me = AppSession.instance.user?.id;
    final admin = u['isAdmin'] == true, sup = u['isSuper'] == true;
    final disabled = u['is_disabled'] == true;
    return PopupMenuButton<String>(
      key: Key('rba-user-menu-${u['id']}'),
      icon: Icon(Lucide.ellipsisVertical, size: 18, color: AppColors.muted),
      onSelected: (v) async {
        try {
          switch (v) {
            case 'edit':
              if (await _editUser(u)) await reload();
            case 'access':
              await open();
            case 'eff':
              _effective(u, d);
            case 'toggle':
              await callServer('flutter-rba', 'updateRbaUser', {'user_id': u['id'], 'full_name': u['name'], 'mobile': u['mobile'] ?? '', 'active': disabled, 'new_password': ''});
              toast(disabled ? 'User enabled' : 'User disabled');
              await reload();
            case 'manager' || 'staff' || 'super_admin':
              final label = v == 'super_admin' ? 'Super Admin' : v == 'manager' ? 'Manager' : 'Staff';
              final msg = v == 'staff'
                  ? 'They lose Manager/Super Admin power and keep only the roles you assign.'
                  : v == 'manager'
                      ? 'A Manager can do everything except change a Super Admin. Only a Super Admin can remove a Manager.'
                      : 'A Super Admin has full control, including over Managers.';
              if (!await confirm(context, '${tr('Make')} ${u['name']} ${tr(label)}?', message: tr(msg), ok: '${tr('Make')} ${tr(label)}', danger: v != 'staff')) return;
              await callServer('flutter-rba', 'setAccountLevel', {'user_id': u['id'], 'level': v});
              toast('${u['name']} ${tr('is now')} ${tr(label)}');
              await reload();
            case 'delete':
              if (!await confirm(context, '${tr('Delete')} ${u['name']}?',
                  message: tr('This permanently deletes the login account and its role assignments. Business records they created stay. This cannot be undone. To stop someone from logging in without deleting, use Disable User.'),
                  ok: 'Delete User',
                  danger: true)) return;
              await callServer('flutter-rba', 'deleteRbaUser', {'user_id': u['id']});
              toast('User deleted');
              await reload();
          }
        } catch (e) {
          showActionError(e);
        }
      },
      itemBuilder: (_) => [
        if (!admin) PopupMenuItem(value: 'edit', child: Text(tr('Edit User'))),
        if (!admin) PopupMenuItem(value: 'access', child: Text(tr('Manage Access'))),
        if (!admin) PopupMenuItem(value: 'eff', child: Text(tr('See what this user sees'))),
        if (!admin) PopupMenuItem(value: 'toggle', child: Text(tr(disabled ? 'Enable User' : 'Disable User'))),
        if (_meSuper && !sup && !admin) PopupMenuItem(value: 'manager', child: Text(tr('Make Manager'))),
        if (_meSuper && !sup && admin) PopupMenuItem(value: 'staff', child: Text(tr('Remove Manager'))),
        if (_meSuper && !sup) PopupMenuItem(value: 'super_admin', child: Text(tr('Make Super Admin'))),
        if (_meSuper && sup && u['id'] != me) PopupMenuItem(value: 'manager', child: Text(tr('Make Manager'))),
        if (u['id'] != me && (!admin || _meSuper)) PopupMenuItem(value: 'delete', child: Text(tr('Delete User'), style: const TextStyle(color: AppColors.danger))),
      ],
    );
  }

  Future<String?> _createUser() async {
    final c = {for (final k in ['name', 'mobile', 'email', 'username', 'password']) k: TextEditingController()};
    var active = true, busy = false;
    String? createdId;
    await showSheet(context, (ctx) => StatefulBuilder(builder: (ctx, set) {
          Widget f(String k, String hint, {TextInputType? kb, bool pw = false}) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: TextField(key: Key('cu-$k'), controller: c[k], keyboardType: kb, obscureText: pw, decoration: InputDecoration(hintText: tr(hint))),
              );
          return Padding(
            padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(tr('Create User'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              f('name', 'Full name *'),
              f('mobile', 'Phone number', kb: TextInputType.phone),
              f('email', 'Email (optional)', kb: TextInputType.emailAddress),
              f('username', 'Username (optional)'),
              f('password', 'Password / temporary password *', pw: true),
              SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr('Account active')), value: active, onChanged: (v) => set(() => active = v)),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: OutlinedButton(onPressed: busy ? null : () => Navigator.pop(ctx), child: Text(tr('Cancel')))),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    key: const Key('cu-save'),
                    onPressed: busy
                        ? null
                        : () async {
                            if (c['name']!.text.trim().isEmpty) return toast('Full name is required', error: true);
                            if (c['mobile']!.text.trim().isEmpty && c['email']!.text.trim().isEmpty && c['username']!.text.trim().isEmpty) {
                              return toast('Enter a mobile number, email or username', error: true);
                            }
                            if (c['password']!.text.length < 6) return toast('Password must be at least 6 characters', error: true);
                            set(() => busy = true);
                            try {
                              final r = await callServer('flutter-rba', 'createRbaUser', {
                                'full_name': c['name']!.text.trim(),
                                'mobile': c['mobile']!.text.trim(),
                                'email': c['email']!.text.trim(),
                                'username': c['username']!.text.trim(),
                                'password': c['password']!.text,
                                'active': active,
                              });
                              createdId = '${(r as Map)['id']}';
                              toast('User created — now assign roles');
                              if (ctx.mounted) Navigator.pop(ctx);
                            } catch (e) {
                              showActionError(e);
                              set(() => busy = false);
                            }
                          },
                    child: Text(tr(busy ? 'Creating…' : 'Create & assign roles')),
                  ),
                ),
              ]),
            ]),
          );
        }));
    return createdId;
  }

  Future<bool> _editUser(Map<String, dynamic> u) async {
    final name = TextEditingController(text: '${u['name'] ?? ''}');
    final mobile = TextEditingController(text: '${u['mobile'] ?? ''}');
    final pass = TextEditingController();
    var active = u['is_disabled'] != true, busy = false, saved = false;
    await showSheet(context, (ctx) => StatefulBuilder(builder: (ctx, set) => Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(tr('Edit User'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            TextField(controller: name, decoration: InputDecoration(hintText: tr('Full name'))),
            const SizedBox(height: 8),
            TextField(controller: mobile, keyboardType: TextInputType.phone, decoration: InputDecoration(hintText: tr('Phone number'))),
            const SizedBox(height: 8),
            TextField(controller: pass, obscureText: true, decoration: InputDecoration(hintText: tr('New password (leave empty to keep)'))),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr('Account active')), value: active, onChanged: (v) => set(() => active = v)),
            Row(children: [
              Expanded(child: OutlinedButton(onPressed: busy ? null : () => Navigator.pop(ctx), child: Text(tr('Cancel')))),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: busy
                      ? null
                      : () async {
                          if (name.text.trim().isEmpty) return toast('Full name is required', error: true);
                          if (pass.text.isNotEmpty && pass.text.length < 6) return toast('Password must be at least 6 characters', error: true);
                          set(() => busy = true);
                          try {
                            await callServer('flutter-rba', 'updateRbaUser', {'user_id': u['id'], 'full_name': name.text.trim(), 'mobile': mobile.text.trim(), 'active': active, 'new_password': pass.text});
                            toast('User saved');
                            saved = true;
                            if (ctx.mounted) Navigator.pop(ctx);
                          } catch (e) {
                            showActionError(e);
                            set(() => busy = false);
                          }
                        },
                  child: Text(tr(busy ? 'Saving…' : 'Save')),
                ),
              ),
            ]),
          ]),
        )));
    return saved;
  }

  void _effective(Map<String, dynamic> u, RbaData d) {
    final active = [
      for (final a in d.assigns.where((a) => a['user_id'] == u['id'] && a['status'] == 'active'))
        if (d.roles.where((r) => r['id'] == a['role_id'] && r['status'] == 'active').firstOrNull case final r?) (a: a, r: r),
    ];
    final keys = {for (final x in active) ...?d.keysBy['${x.r['id']}']};
    final byModule = <String, List<Map<String, dynamic>>>{};
    for (final p in d.perms) {
      byModule.putIfAbsent('${p['module']}', () => []).add(p);
    }
    String shopName(String id) => '${d.shops.where((s) => '${s['id']}' == id).firstOrNull?['name'] ?? 'Shop'}';
    String cashierName(String id) => '${d.cashiers.where((s) => '${s['id']}' == id).firstOrNull?['name'] ?? 'Cashier'}';
    Widget chip(String t, {bool solid = false}) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(color: solid ? AppColors.primary : AppColors.soft, borderRadius: BorderRadius.circular(999)),
          child: Text(t, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: solid ? Colors.white : AppColors.foreground)),
        );
    showSheet(context, (ctx) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: .85,
          builder: (ctx, sc) => ListView(controller: sc, padding: const EdgeInsets.all(16), children: [
            Text('${u['name']} · ${tr('Effective Access')}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            if (u['isAdmin'] == true)
              Text(tr('Admin — full access to everything.'))
            else if (!d.assigns.any((a) => a['user_id'] == u['id']))
              Text(tr('No extra role — only Price Compare and My Wallet.'), style: TextStyle(color: AppColors.muted))
            else ...[
              Text(tr('ROLES'), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.muted)),
              const SizedBox(height: 4),
              Wrap(spacing: 4, runSpacing: 4, children: active.isEmpty ? [chip(tr('No active role — no access'))] : [for (final x in active) chip('${x.r['name']}', solid: true)]),
              for (final x in active)
                Panel(
                  padding: const EdgeInsets.all(10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${x.r['name']} ${tr('works in')}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    Wrap(spacing: 4, runSpacing: 4, children: [
                      if (x.a['scope'] == 'all_view') chip('ALL SHOP VIEW') else if (x.a['scope'] == 'hide') chip('ALL SHOP HIDE') else for (final id in (x.a['shopIds'] as List)) chip(shopName('$id')),
                      if ((x.a['cashierIds'] as List).isEmpty) chip(tr('All cashiers')) else for (final id in (x.a['cashierIds'] as List)) chip(cashierName('$id')),
                    ]),
                  ]),
                ),
              for (final m in byModule.entries)
                if (m.value.any((p) => keys.contains(p['permission_key'])))
                  Panel(
                    padding: const EdgeInsets.all(10),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(tr(m.key), style: const TextStyle(fontWeight: FontWeight.w600)),
                      const SizedBox(height: 4),
                      for (final p in m.value)
                        Text('${keys.contains(p['permission_key']) ? '✅' : '❌'}  ${tr('${p['description'] ?? p['feature'] ?? p['permission_key']}')}', style: const TextStyle(fontSize: 12)),
                    ]),
                  ),
            ],
          ]),
        ));
  }

  Widget _roles(RbaData d, Future<void> Function() reload) {
    return Scaffold(
      floatingActionButton: FloatingActionButton(heroTag: null, 
        onPressed: () async {
          final n = await promptText(context, 'New role name');
          if (n == null || n.trim().isEmpty) return;
          try {
            await db.from('rba_roles').insert({'name': n.trim(), 'status': 'active', 'created_by': AppSession.instance.user!.id});
            reload();
          } catch (e) {
            showActionError(e);
          }
        },
        child: const Icon(Lucide.plus),
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 80), children: [
        for (final r in d.roles)
          Panel(
            padding: EdgeInsets.zero,
            margin: const EdgeInsets.symmetric(vertical: 4),
            child: ListTile(
              title: Text('${r['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text('${d.keysBy['${r['id']}']?.length ?? 0} ${tr('permissions')} · ${d.assigns.where((a) => a['role_id'] == r['id']).length} ${tr('users')}${r['description'] != null ? '\n${r['description']}' : ''}'),
              trailing: Switch(
                value: r['status'] == 'active',
                onChanged: (v) async {
                  try {
                    await db.from('rba_roles').update({'status': v ? 'active' : 'disabled', 'updated_at': DateTime.now().toUtc().toIso8601String()}).eq('id', r['id']);
                    reload();
                  } catch (e) {
                    showActionError(e);
                  }
                },
              ),
              onTap: () async {
                await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _RolePerms(role: r, data: d)));
                reload();
              },
            ),
          ),
      ]),
    );
  }
}

class _UserAccess extends StatefulWidget {
  final Map<String, dynamic> user;
  final RbaData initial;
  const _UserAccess({required this.user, required this.initial});
  @override
  State<_UserAccess> createState() => _UserAccessState();
}

class _UserAccessState extends State<_UserAccess> {
  late RbaData d = widget.initial;

  Future<void> _refresh() async {
    final n = await loadRba();
    if (mounted) setState(() => d = n);
  }

  @override
  Widget build(BuildContext context) {
    final as = d.assigns.where((a) => a['user_id'] == widget.user['id']).toList();
    String shop(String id) => '${d.shops.where((s) => s['id'] == id).firstOrNull?['name'] ?? 'Shop'}';
    String cashier(String id) => '${d.cashiers.where((s) => s['id'] == id).firstOrNull?['name'] ?? 'Cashier'}';
    return Scaffold(
      appBar: SheetBar(title: Text('${widget.user['name']}')),
      floatingActionButton: FloatingActionButton.extended(heroTag: null, 
        onPressed: () async {
          if (await _assignForm(context, d, widget.user)) await _refresh();
        },
        icon: const Icon(Lucide.plus),
        label: Text(tr('Add role')),
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 90), children: [
        if (as.isEmpty) EmptyState('No role assigned.'),
        for (final a in as)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text('${d.roles.where((r) => r['id'] == a['role_id']).firstOrNull?['name'] ?? 'Role'}', style: const TextStyle(fontWeight: FontWeight.w700))),
                  Switch(
                    value: a['status'] == 'active',
                    onChanged: (v) async {
                      try {
                        await db.from('rba_user_roles').update({'status': v ? 'active' : 'disabled'}).eq('id', a['id']);
                        await _refresh();
                      } catch (e) {
                        showActionError(e);
                      }
                    },
                  ),
                ]),
                Wrap(spacing: 4, runSpacing: 4, children: [
                  if (a['scope'] == 'all_view') Pill(tr('All shops')) else if (a['scope'] == 'hide') Pill(tr('No shops'), color: AppColors.muted) else for (final s in (a['shopIds'] as List)) Pill(shop('$s')),
                  for (final c in (a['cashierIds'] as List)) Pill(cashier('$c'), color: AppColors.muted),
                ]),
                Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  TextButton(
                    onPressed: () async {
                      if (await _assignForm(context, d, widget.user, assign: a)) await _refresh();
                    },
                    child: Text(tr('Edit scope')),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                    onPressed: () async {
                      if (!await confirm(context, 'Remove this role?', danger: true)) return;
                      try {
                        await db.from('rba_user_roles').delete().eq('id', a['id']);
                        toast('Role removed');
                        await _refresh();
                      } catch (e) {
                        showActionError(e);
                      }
                    },
                    child: Text(tr('Remove')),
                  ),
                ]),
              ]),
            ),
          ),
      ]),
    );
  }
}

Future<bool> _assignForm(BuildContext context, RbaData d, Map user, {Map<String, dynamic>? assign}) async {
  String? roleId = assign?['role_id']?.toString();
  var scope = '${assign?['scope'] ?? 'specific'}';
  final shopIds = <String>{...((assign?['shopIds'] as List?) ?? []).map((e) => '$e')};
  final cashierIds = <String>{...((assign?['cashierIds'] as List?) ?? []).map((e) => '$e')};
  final r = await pushSheet<bool>(context, (ctx) => StatefulBuilder(builder: (ctx, set) {
      final cashierOpts = scope == 'hide' ? <Map<String, dynamic>>[] : d.cashiers.where((c) => scope == 'all_view' || shopIds.contains('${c['shop_id']}')).toList();
      return Scaffold(
        appBar: SheetBar(title: Text(tr(assign == null ? 'Add role' : 'Edit scope'))),
        body: ListView(padding: const EdgeInsets.all(12), children: [
          Labeled(tr('Role'), child: DropdownButtonFormField<String>(icon: const Icon(Lucide.chevronDown, size: 16), isExpanded: true, 
            initialValue: roleId,
            decoration: InputDecoration(),
            items: [for (final r in d.roles.where((r) => r['status'] == 'active' || r['id'] == roleId)) DropdownMenuItem(value: '${r['id']}', child: Text('${r['name']}'))],
            onChanged: assign != null ? null : (v) => set(() => roleId = v),
          )),
          const SizedBox(height: 8),
          FieldLabel('Shops'),
          Wrap(spacing: 6, children: [
            for (final s in const [['specific', 'Specific shops'], ['all_view', 'All shops'], ['hide', 'No shops']]) ChoicePill(label: Text(tr(s[1])), selected: scope == s[0], onSelected: (_) => set(() => scope = s[0])),
          ]),
          if (scope == 'specific')
            for (final s in d.shops) CheckboxListTile(dense: true, value: shopIds.contains('${s['id']}'), title: Text('${s['name']}'), onChanged: (v) => set(() => v == true ? shopIds.add('${s['id']}') : shopIds.remove('${s['id']}'))),
          if (cashierOpts.isNotEmpty) ...[
            FieldLabel('Cashiers (none selected = all)'),
            for (final c in cashierOpts) CheckboxListTile(dense: true, value: cashierIds.contains('${c['id']}'), title: Text('${c['name']}'), onChanged: (v) => set(() => v == true ? cashierIds.add('${c['id']}') : cashierIds.remove('${c['id']}'))),
          ],
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () async {
              if (roleId == null) return toast('Choose a role', error: true);
              try {
                var id = assign?['id']?.toString();
                final all = scope == 'all_view';
                if (id != null) {
                  await db.from('rba_user_roles').update({'all_shops': all, 'shop_scope': scope}).eq('id', id);
                } else {
                  id = '${(await db.from('rba_user_roles').insert({'user_id': user['id'], 'role_id': roleId, 'status': 'active', 'all_shops': all, 'shop_scope': scope, 'assigned_by': AppSession.instance.user!.id}).select('id').single())['id']}';
                }
                await db.from('rba_role_shop_scope').delete().eq('user_role_id', id);
                await db.from('rba_role_cashier_scope').delete().eq('user_role_id', id);
                final s = scope == 'specific' ? shopIds.toList() : <String>[];
                final c = scope != 'hide' ? cashierIds.where((x) => cashierOpts.any((o) => '${o['id']}' == x)).toList() : <String>[];
                if (s.isNotEmpty) await db.from('rba_role_shop_scope').insert([for (final x in s) {'user_role_id': id, 'shop_id': x}]);
                if (c.isNotEmpty) await db.from('rba_role_cashier_scope').insert([for (final x in c) {'user_role_id': id, 'cashier_id': x}]);
                toast('Assignment saved');
                if (ctx.mounted) Navigator.pop(ctx, true);
              } catch (e) {
                showActionError(e);
              }
            },
            child: Text(tr('Save')),
          ),
        ]),
      );
    }));
  return r == true;
}

class _RolePerms extends StatefulWidget {
  final Map<String, dynamic> role;
  final RbaData data;
  const _RolePerms({required this.role, required this.data});
  @override
  State<_RolePerms> createState() => _RolePermsState();
}

class _RolePermsState extends State<_RolePerms> {
  late Set<String> keys = {...?widget.data.keysBy['${widget.role['id']}']};
  late final Set<String> orig = {...keys};
  bool busy = false;

  Future<void> _save() async {
    setState(() => busy = true);
    try {
      final add = keys.difference(orig).toList(), del = orig.difference(keys).toList();
      if (del.isNotEmpty) await db.from('rba_role_permissions').delete().eq('role_id', widget.role['id']).inFilter('permission_key', del);
      if (add.isNotEmpty) await db.from('rba_role_permissions').insert([for (final k in add) {'role_id': widget.role['id'], 'permission_key': k}]);
      toast('Role saved');
      if (mounted) Navigator.pop(context);
    } catch (e) {
      showActionError(e);
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final byModule = <String, List<Map<String, dynamic>>>{};
    for (final p in widget.data.perms) {
      byModule.putIfAbsent('${p['module']}', () => []).add(p);
    }
    return Scaffold(
      appBar: SheetBar(title: Text('${widget.role['name']}'), actions: [
        TextButton(onPressed: busy ? null : _save, child: Text(tr('Save'))),
        PopupMenuButton<String>(
          onSelected: (_) async {
            if (!await confirm(context, 'Delete this role?', danger: true)) return;
            try {
              await db.from('rba_roles').delete().eq('id', widget.role['id']);
              toast('Role deleted');
              if (context.mounted) Navigator.pop(context);
            } catch (e) {
              showActionError(e);
            }
          },
          itemBuilder: (_) => [PopupMenuItem(value: 'del', child: Text(tr('Delete role'), style: const TextStyle(color: AppColors.danger)))],
        ),
      ]),
      body: ListView(children: [
        for (final m in byModule.entries)
          ExpansionTile(
            title: Text(m.key.replaceAll('_', ' ').toUpperCase(), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
            subtitle: Text('${m.value.where((p) => keys.contains(p['permission_key'])).length}/${m.value.length}'),
            children: [
              for (final p in m.value)
                CheckboxListTile(
                  dense: true,
                  value: keys.contains(p['permission_key']),
                  title: Text('${p['description'] ?? p['permission_key']}', style: const TextStyle(fontSize: 13)),
                  onChanged: (v) => setState(() => v == true ? keys.add('${p['permission_key']}') : keys.remove('${p['permission_key']}')),
                ),
            ],
          ),
      ]),
    );
  }
}
