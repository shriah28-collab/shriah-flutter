// Rules By Ahsan (src/routes/_app/rules-by-ahsan.tsx): users & role assignments, roles & permission keys.
import 'package:flutter/material.dart';

import '../ui/lucide.dart';
import '../core/calc.dart';
import '../core/i18n.dart';
import '../core/log.dart';
import '../core/rba_registry.dart';
import '../core/rules.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/widgets.dart';
import 'rules_extra.dart';
import 'rules_roles.dart';

part 'rules_user_access.dart';

const baseRoleName = 'Basic';

class RbaData {
  /// [roles] leaves out the automatic Basic role, [allRoles] starts with it.
  final List<Map<String, dynamic>> users, roles, allRoles, assigns, shops, cashiers, employees;
  final Map<String, Set<String>> keysBy;
  RbaData(this.users, this.roles, this.allRoles, this.assigns, this.shops, this.cashiers, this.employees, this.keysBy);

  bool isBase(Map r) => r['name'] == baseRoleName;
  Set<String> keysOf(dynamic roleId) => keysBy['$roleId'] ?? {};
  int usersOf(dynamic roleId) => assigns.where((a) => a['role_id'] == roleId).length;
  int employeesOf(dynamic roleId) =>
      employees.where((e) => e['user_id'] != null && assigns.any((a) => a['role_id'] == roleId && a['user_id'] == e['user_id'])).length;

  /// Keys a user really has: active roles, plus the Basic role everyone gets when [base].
  Set<String> effective(dynamic userId, {bool base = false}) => {
        for (final a in assigns.where((a) => a['user_id'] == userId && a['status'] == 'active'))
          if (roles.any((r) => r['id'] == a['role_id'] && r['status'] == 'active'))
            ...keysOf(a['role_id']).where((k) => !(a['scope'] == 'hide' && k.startsWith('shop.'))),
        if (base)
          for (final r in allRoles.where((r) => isBase(r) && r['status'] == 'active')) ...keysOf(r['id']),
      };
}

Future<RbaData> loadRba() async {
  final r = await Future.wait<dynamic>([
    db.from('profiles').select('id,full_name,username,email,mobile,is_disabled').isFilter('deleted_at', null),
    db.from('user_roles').select('user_id,role'),
    db.from('rba_roles').select('id,name,description,icon,status').order('name'),
    db.from('rba_role_permissions').select('role_id,permission_key'),
    db.from('rba_user_roles').select('id,user_id,role_id,status,all_shops,shop_scope'),
    db.from('rba_role_shop_scope').select('user_role_id,shop_id'),
    db.from('rba_role_cashier_scope').select('user_role_id,cashier_id'),
    db.from('shops').select('id,name').eq('is_deleted', false).neq('status', 'archived').order('name'),
    db.from('cashiers').select('id,name,shop_id').eq('is_deleted', false).order('name'),
    db.from('employees').select('id,name,user_id,shop_name,status').eq('is_deleted', false).order('name'),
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
        'name': '${p['full_name'] ?? ''}'.isNotEmpty
            ? p['full_name']
            : ('${p['username'] ?? ''}'.isNotEmpty ? p['username'] : '${p['email'] ?? 'User'}'.split('@').first),
        'isAdmin': admins.contains('${p['id']}'),
        'isSuper': supers.contains('${p['id']}'),
      },
  ]..sort((a, b) => '${a['name']}'.compareTo('${b['name']}'));
  final all = rows(r[2])..sort((a, b) => (baseIds.contains(a['id']) ? 0 : 1).compareTo(baseIds.contains(b['id']) ? 0 : 1));
  return RbaData(users, all.where((x) => !baseIds.contains(x['id'])).toList(), all, assigns, rows(r[7]), rows(r[8]), rows(r[9]), keysBy);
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
  void initState() {
    super.initState();
    // Any permission this app knows and the database does not is added, as the web does.
    if (AppSession.instance.access!.isAdmin) {
      db
          .from('rba_permissions')
          .upsert(registryRows(), onConflict: 'permission_key', ignoreDuplicates: true)
          .then((_) {}, onError: (Object e, StackTrace st) => logError('rules:registry', e, st));
    }
  }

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
            AsyncBody<RbaData>(key: _k2, load: _load, builder: (context, d, reload) => RolesTab(d, reload)),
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
        Expanded(
            child: TextField(
                decoration: InputDecoration(prefixIcon: const Icon(Lucide.search, size: 19), hintText: tr('Search users')),
                onChanged: (v) => setState(() => q = v.trim()))),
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
              await pushSheet<void>(context, (_) => _UserAccess(user: u, initial: nd, onEffective: _effective));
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
            await pushSheet<void>(context, (_) => _UserAccess(user: u, initial: d, onEffective: _effective));
            reload();
          }

          return Panel(
            key: Key('user-${u['id']}'),
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${u['name']}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                    if ('${u['username'] ?? ''}'.isNotEmpty) Text('${u['username']}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  ]),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), border: Border.all(color: AppColors.border)),
                  child: Text(tr(u['is_disabled'] == true ? 'Disabled' : 'Active'),
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: u['is_disabled'] == true ? AppColors.danger : AppColors.foreground)),
                ),
                if (!admin || _meSuper) _userMenu(u, d, reload, open),
              ]),
              const SizedBox(height: 8),
              Wrap(spacing: 5, runSpacing: 5, children: [
                if (admin)
                  Pill(tr(u['isSuper'] == true ? 'Super Admin · everything' : 'Manager · everything except Super Admin'))
                else ...[
                  if (as.isEmpty) TonePill(tr('Basic only'), AppColors.muted),
                  for (final x in as.take(3))
                    TonePill(_roleName(d, x['role_id']), x['status'] == 'active' ? AppColors.primary : AppColors.muted, filled: x['status'] == 'active'),
                  if (as.length > 3) TonePill('+${as.length - 3} ${tr('more')}', AppColors.muted),
                  if (as.any((x) => x['scope'] == 'all_view'))
                    TonePill(tr('ALL SHOP VIEW'), AppColors.primary)
                  else if (as.isNotEmpty && as.every((x) => x['scope'] == 'hide'))
                    TonePill(tr('ALL SHOP HIDE'), AppColors.muted)
                  else
                    for (final id in {for (final x in as) ...(x['shopIds'] as List)})
                      TonePill('${d.shops.where((s) => '${s['id']}' == '$id').firstOrNull?['name'] ?? 'Shop'}', AppColors.primary),
                ],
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
              await callServer('flutter-rba', 'updateRbaUser',
                  {'user_id': u['id'], 'full_name': u['name'], 'mobile': u['mobile'] ?? '', 'active': disabled, 'new_password': ''});
              toast(disabled ? 'User enabled' : 'User disabled');
              await reload();
            case 'manager' || 'staff' || 'super_admin':
              final label = v == 'super_admin'
                  ? 'Super Admin'
                  : v == 'manager'
                      ? 'Manager'
                      : 'Staff';
              final msg = v == 'staff'
                  ? 'They lose Manager/Super Admin power and keep only the roles you assign.'
                  : v == 'manager'
                      ? 'A Manager can do everything except change a Super Admin. Only a Super Admin can remove a Manager.'
                      : 'A Super Admin has full control, including over Managers.';
              if (!await confirm(context, '${tr('Make')} ${u['name']} ${tr(label)}?',
                  message: tr(msg), ok: '${tr('Make')} ${tr(label)}', danger: v != 'staff')) {
                return;
              }
              await callServer('flutter-rba', 'setAccountLevel', {'user_id': u['id'], 'level': v});
              toast('${u['name']} ${tr('is now')} ${tr(label)}');
              await reload();
            case 'delete':
              if (!await confirm(context, '${tr('Delete')} ${u['name']}?',
                  message: tr(
                      'The login account and its roles are removed and they can never log in again. Everything they entered stays, with their name. To stop a login for a while, use Disable User.'),
                  ok: 'Delete User',
                  danger: true)) {
                return;
              }
              await callServer('flutter-rba', 'deleteRbaUser', {'user_id': u['id']});
              toast('User deleted');
              await reload();
          }
        } catch (e) {
          showActionError(e);
        }
      },
      itemBuilder: (_) => [
        if (!admin) menuItem('edit', Lucide.pencil, 'Edit User'),
        if (!admin) menuItem('access', Lucide.shieldCheck, 'Manage Access'),
        if (!admin) menuItem('eff', Lucide.eye, 'See what this user sees'),
        if (!admin) menuItem('toggle', Lucide.lock, disabled ? 'Enable User' : 'Disable User'),
        if (_meSuper && !sup && !admin) menuItem('manager', Lucide.user, 'Make Manager'),
        if (_meSuper && !sup && admin) menuItem('staff', Lucide.user, 'Remove Manager'),
        if (_meSuper && !sup) menuItem('super_admin', Lucide.shieldCheck, 'Make Super Admin'),
        if (_meSuper && sup && u['id'] != me) menuItem('manager', Lucide.user, 'Make Manager'),
        if (u['id'] != me && (!admin || _meSuper)) menuItem('delete', Lucide.trash2, 'Delete User', danger: true),
      ],
    );
  }

  Future<String?> _createUser() async {
    final c = {
      for (final k in ['name', 'mobile', 'email', 'username', 'password']) k: TextEditingController()
    };
    var active = true, busy = false;
    String? createdId;
    await showSheet(
        context,
        (ctx) => StatefulBuilder(builder: (ctx, set) {
              Widget f(String k, String hint, {TextInputType? kb, bool pw = false}) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Labeled(tr(hint), child: TextField(key: Key('cu-$k'), controller: c[k], keyboardType: kb, obscureText: pw)),
                  );
              return SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.of(ctx).viewInsets.bottom + 16),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  SheetTitle(tr('Create User')),
                  const SizedBox(height: 12),
                  f('name', 'Full name *'),
                  f('mobile', 'Phone number', kb: TextInputType.phone),
                  f('email', 'Email (optional)', kb: TextInputType.emailAddress),
                  f('username', 'Username (optional)'),
                  f('password', 'Password / temporary password *', pw: true),
                  SwitchRow(title: Text(tr('Account active')), value: active, onChanged: (v) => set(() => active = v)),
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
    await showSheet(
        context,
        (ctx) => StatefulBuilder(
            builder: (ctx, set) => SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.of(ctx).viewInsets.bottom + 16),
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    SheetTitle(tr('Edit User')),
                    const SizedBox(height: 12),
                    Labeled(tr('Full name'), child: TextField(controller: name)),
                    const SizedBox(height: 8),
                    Labeled(tr('Phone number'), child: TextField(controller: mobile, keyboardType: TextInputType.phone)),
                    const SizedBox(height: 8),
                    Labeled(tr('New password (leave empty to keep)'), child: TextField(controller: pass, obscureText: true)),
                    SwitchRow(title: Text(tr('Account active')), value: active, onChanged: (v) => set(() => active = v)),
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
                                    await callServer('flutter-rba', 'updateRbaUser', {
                                      'user_id': u['id'],
                                      'full_name': name.text.trim(),
                                      'mobile': mobile.text.trim(),
                                      'active': active,
                                      'new_password': pass.text
                                    });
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

  void _effective(Map<String, dynamic> u, RbaData d) => showEffective(context, u, d);
}

/// What one user can really open and do.
void showEffective(BuildContext context, Map<String, dynamic> u, RbaData d) {
  final active = [
    for (final a in d.assigns.where((a) => a['user_id'] == u['id'] && a['status'] == 'active'))
      if (d.roles.where((r) => r['id'] == a['role_id'] && r['status'] == 'active').firstOrNull case final r?) (a: a, r: r),
  ];
  final keys = {for (final x in active) ...d.keysOf(x.r['id'])};
  String shopName(String id) => '${d.shops.where((s) => '${s['id']}' == id).firstOrNull?['name'] ?? 'Shop'}';
  String cashierName(String id) => '${d.cashiers.where((s) => '${s['id']}' == id).firstOrNull?['name'] ?? 'Cashier'}';
  Widget box(List<Widget> c) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: c),
      );
  pushSheet<void>(
    context,
    (_) => Scaffold(
      appBar: SheetBar(title: Text('${u['name']} · ${tr('Effective Access')}')),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 20), children: [
        if (u['isAdmin'] == true)
          Text(tr('Admin — full access to everything.'))
        else if (!d.assigns.any((a) => a['user_id'] == u['id']))
          Text(tr('No extra role — only Price Compare and My Wallet.'), style: TextStyle(color: AppColors.muted))
        else ...[
          SmallCaps('Roles'),
          const SizedBox(height: 6),
          Wrap(
              spacing: 5,
              runSpacing: 5,
              children: active.isEmpty
                  ? [TonePill(tr('No active role — no access'), AppColors.muted)]
                  : [for (final x in active) TonePill('${x.r['name']}', AppColors.primary, filled: true)]),
          const SizedBox(height: 12),
          for (final x in active.where((x) => d.keysOf(x.r['id']).any(isShopKey)))
            box([
              Text('${x.r['name']} ${tr('works in')}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
              const SizedBox(height: 6),
              Wrap(spacing: 5, runSpacing: 5, children: [
                if (x.a['scope'] == 'all_view')
                  TonePill(tr('ALL SHOP VIEW'), AppColors.primary)
                else if (x.a['scope'] == 'hide')
                  TonePill(tr('ALL SHOP HIDE'), AppColors.muted)
                else
                  for (final id in (x.a['shopIds'] as List)) TonePill(shopName('$id'), AppColors.primary),
                if ((x.a['cashierIds'] as List).isEmpty)
                  TonePill(tr('All cashiers'), AppColors.muted)
                else
                  for (final id in (x.a['cashierIds'] as List)) TonePill(cashierName('$id'), AppColors.muted),
              ]),
            ]),
          for (final p in rbaPages)
            () {
              final any = pageKeys(p).any(keys.contains), view = keys.contains(pageViewKey(p));
              return box([
                Row(children: [
                  Expanded(child: Text(tr(p.label), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
                  TonePill(
                      tr(view
                          ? 'Page ✅'
                          : any
                              ? 'Page ❌'
                              : 'No Access'),
                      view ? AppColors.success : AppColors.muted),
                ]),
                if (any)
                  for (final f in p.features) ...[
                    const SizedBox(height: 6),
                    Text(tr(f.label), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                    Text(
                        !featureKeys(p, f).any(keys.contains)
                            ? tr('No Access')
                            : f.actions.map((a) => '${tr(actionLabel[a] ?? a)} ${keys.contains(featureKey(p, f, a)) ? '✅' : '❌'}').join(' · '),
                        style: const TextStyle(fontSize: 12)),
                  ],
              ]);
            }(),
        ],
      ]),
    ),
  );
}
