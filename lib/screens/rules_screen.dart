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
              if (!await confirm(context, '${tr('Make')} ${u['name']} ${tr(label)}?', message: tr(msg), ok: '${tr('Make')} ${tr(label)}', danger: v != 'staff'))
                return;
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

class _UserAccess extends StatefulWidget {
  final Map<String, dynamic> user;
  final RbaData initial;
  final void Function(Map<String, dynamic>, RbaData) onEffective;
  const _UserAccess({required this.user, required this.initial, required this.onEffective});
  @override
  State<_UserAccess> createState() => _UserAccessState();
}

class _UserAccessState extends State<_UserAccess> {
  late RbaData d = widget.initial;

  Future<void> _refresh() async {
    final n = await loadRba();
    if (mounted) setState(() => d = n);
  }

  Future<void> _edit([Map<String, dynamic>? a]) async {
    if (await _assignForm(context, d, widget.user, assign: a)) await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.user;
    final as = d.assigns.where((a) => a['user_id'] == u['id']).toList();
    final emp = d.employees.where((e) => e['user_id'] != null && e['user_id'] == u['id']).firstOrNull;
    final contact = [u['mobile'], u['username']].where((x) => '${x ?? ''}'.isNotEmpty).firstOrNull;
    return Scaffold(
      appBar: SheetBar(title: Text('${u['name']}')),
      bottomNavigationBar: FooterBar([
        OutlinedButton.icon(
          onPressed: () {
            Navigator.pop(context);
            widget.onEffective(u, d);
          },
          icon: const Icon(Lucide.eye, size: 16),
          label: FitText(tr('Preview access')),
        ),
        FilledButton.icon(
            key: const Key('rba-add-role'), onPressed: d.roles.isEmpty ? null : _edit, icon: const Icon(Lucide.plus, size: 16), label: FitText(tr('Add role'))),
      ]),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), children: [
        Text('${contact ?? tr('Access & roles')}', style: TextStyle(fontSize: 13, color: AppColors.muted)),
        const SizedBox(height: 8),
        Wrap(spacing: 5, runSpacing: 5, children: [
          if (emp != null)
            TonePill(
                tr(emp['status'] == 'inactive' ? 'Inactive employee' : 'Active employee'), emp['status'] == 'inactive' ? AppColors.muted : AppColors.primary),
          TonePill('${as.length} ${tr(as.length == 1 ? 'role' : 'roles')}', AppColors.muted, icon: Lucide.shieldCheck),
          TonePill(tr('+ Price Compare & My Wallet'), AppColors.muted),
        ]),
        const SizedBox(height: 12),
        if (emp?['status'] == 'inactive')
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(12)),
            child: Text(tr('Login blocked while Employee is inactive.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
          ),
        if (as.isEmpty)
          DottedBox(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Column(children: [
                Icon(Lucide.users, size: 24, color: AppColors.muted),
                const SizedBox(height: 8),
                Text(tr('No role yet'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                const SizedBox(height: 2),
                Text(tr('This user only has Price Compare and My Wallet. Tap “Add role” to give more.'),
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ]),
            ),
          ),
        for (final a in as) _role(a),
      ]),
    );
  }

  Widget _role(Map<String, dynamic> a) {
    final r = d.roles.where((r) => r['id'] == a['role_id']).firstOrNull;
    final on = a['status'] == 'active', scope = '${a['scope']}';
    final keys = d.keysOf(a['role_id']);
    final shopRole = keys.any((k) => isShopKey(k) || isPaperKey(k)), cashierRole = keys.any(isShopKey);
    String shop(String id) => '${d.shops.where((s) => '${s['id']}' == id).firstOrNull?['name'] ?? 'Shop'}';
    String cashier(String id) => '${d.cashiers.where((s) => '${s['id']}' == id).firstOrNull?['name'] ?? 'Cashier'}';
    final small = TextButton.styleFrom(minimumSize: const Size(40, 34), padding: const EdgeInsets.symmetric(horizontal: 10));
    return Opacity(
      opacity: on ? 1 : .75,
      child: Panel(
        padding: const EdgeInsets.fromLTRB(12, 12, 8, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            IconTile(Lucide.shieldCheck, size: 36, bg: AppColors.accent, color: AppColors.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${r?['name'] ?? 'Role'}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                if (r?['status'] == 'disabled') Text(tr('Role disabled'), style: const TextStyle(fontSize: 12, color: AppColors.danger)),
                if ('${r?['description'] ?? ''}'.isNotEmpty)
                  Text('${r!['description']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ]),
            ),
            Switch(
              value: on,
              onChanged: (v) async {
                try {
                  await mustChange(db.from('rba_user_roles').update({'status': v ? 'active' : 'disabled'}).eq('id', a['id']));
                  await _refresh();
                } catch (e) {
                  showActionError(e);
                }
              },
            ),
          ]),
          if (shopRole)
            Container(
              margin: const EdgeInsets.only(top: 10, right: 4),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: AppColors.soft.withValues(alpha: .5), borderRadius: BorderRadius.circular(12)),
              child: Wrap(spacing: 5, runSpacing: 5, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Icon(Lucide.store, size: 14, color: AppColors.muted),
                if (scope == 'all_view')
                  TonePill(tr('All shops'), AppColors.primary)
                else if (scope == 'hide')
                  TonePill(tr('No shops'), AppColors.muted)
                else if ((a['shopIds'] as List).isEmpty)
                  Text(tr('No shop chosen yet — tap “Edit shops”'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.warning))
                else
                  for (final s in (a['shopIds'] as List)) TonePill(shop('$s'), AppColors.primary),
                if (cashierRole && scope != 'hide')
                  if ((a['cashierIds'] as List).isEmpty)
                    TonePill(tr('All cashiers'), AppColors.muted)
                  else
                    for (final c in (a['cashierIds'] as List)) TonePill(cashier('$c'), AppColors.muted),
              ]),
            ),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            if (shopRole) TextButton.icon(style: small, onPressed: () => _edit(a), icon: const Icon(Lucide.pencil, size: 14), label: Text(tr('Edit shops'))),
            TextButton.icon(
              style: small.copyWith(foregroundColor: const WidgetStatePropertyAll(AppColors.danger)),
              onPressed: () async {
                if (!await confirm(context, '${tr('Remove')} ${r?['name'] ?? tr('role')}?',
                    message: "${widget.user['name']} ${tr("will lose this role's permissions.")}", ok: 'Remove')) return;
                try {
                  await mustChange(db.from('rba_user_roles').delete().eq('id', a['id']));
                  toast('Role removed');
                  await _refresh();
                } catch (e) {
                  showActionError(e);
                }
              },
              icon: const Icon(Lucide.trash2, size: 14),
              label: Text(tr('Remove')),
            ),
          ]),
        ]),
      ),
    );
  }
}

Future<bool> _assignForm(BuildContext context, RbaData d, Map user, {Map<String, dynamic>? assign}) async {
  String? roleId = assign?['role_id']?.toString();
  var scope = '${assign?['scope'] ?? 'specific'}';
  final shopIds = <String>{...((assign?['shopIds'] as List?) ?? []).map((e) => '$e')};
  final cashierIds = <String>{...((assign?['cashierIds'] as List?) ?? []).map((e) => '$e')};
  final taken = {for (final a in d.assigns.where((a) => a['user_id'] == user['id'])) '${a['role_id']}'};
  var shopQ = '', cashQ = '', busy = false;
  final r = await pushSheet<bool>(
      context,
      (ctx) => StatefulBuilder(builder: (ctx, set) {
            final cashierRole = roleId != null && d.keysOf(roleId).any(isShopKey);
            final cashierOpts = scope == 'hide' || !cashierRole
                ? <Map<String, dynamic>>[]
                : d.cashiers.where((c) => scope == 'all_view' || shopIds.contains('${c['shop_id']}')).toList();
            Widget row(bool on, VoidCallback? tap, Widget child) => Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: tap,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                          color: on ? AppColors.primary.withValues(alpha: .05) : null,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: on ? AppColors.primary : AppColors.border)),
                      child: child,
                    ),
                  ),
                );
            Widget tick(String text, bool on, ValueChanged<bool> f, {String? sub}) => Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
                  child: CheckLine(text, on, f, sub: sub),
                );
            return Scaffold(
              appBar: SheetBar(title: Text(tr(assign == null ? 'Assign role' : 'Edit assignment'))),
              bottomNavigationBar: FormFooter(SaveButton(
                key: const Key('rba-assign-save'),
                onPressed: busy || roleId == null
                    ? null
                    : () async {
                        set(() => busy = true);
                        try {
                          var id = assign?['id']?.toString();
                          final all = scope == 'all_view';
                          if (id != null) {
                            await mustChange(db.from('rba_user_roles').update({'all_shops': all, 'shop_scope': scope}).eq('id', id));
                          } else {
                            id = '${(await db.from('rba_user_roles').insert({
                                      'user_id': user['id'],
                                      'role_id': roleId,
                                      'status': 'active',
                                      'all_shops': all,
                                      'shop_scope': scope,
                                      'assigned_by': AppSession.instance.user!.id
                                    }).select('id').single())['id']}';
                          }
                          final s = scope == 'specific' ? shopIds.toList() : <String>[];
                          final c = scope != 'hide' ? cashierIds.where((x) => cashierOpts.any((o) => '${o['id']}' == x)).toList() : <String>[];
                          await db.rpc('set_role_scope', params: {'_user_role': id, '_shops': s, '_cashiers': c});
                          toast('Assignment saved');
                          if (ctx.mounted) Navigator.pop(ctx, true);
                        } catch (e) {
                          showActionError(e);
                          set(() => busy = false);
                        }
                      },
                child: Text(tr(busy
                    ? 'Saving…'
                    : assign == null
                        ? 'Save Assignment'
                        : 'Save Scope')),
              )),
              body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 20), children: [
                SmallCaps('1 · Choose role'),
                const SizedBox(height: 6),
                for (final r in d.roles.where((r) => '${r['id']}' == roleId || !taken.contains('${r['id']}')))
                  row(
                    roleId == '${r['id']}',
                    assign != null ? null : () => set(() => roleId = '${r['id']}'),
                    Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${r['name']}${r['status'] == 'disabled' ? ' (${tr('disabled')})' : ''}',
                              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                          if ('${r['description'] ?? ''}'.isNotEmpty)
                            Text('${r['description']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                        ]),
                      ),
                      if (roleId == '${r['id']}') Icon(Lucide.check, size: 16, color: AppColors.primary),
                    ]),
                  ),
                const SizedBox(height: 12),
                SmallCaps('2 · Which shops?'),
                const SizedBox(height: 4),
                Text(tr('This user can use the role only in the shops you choose.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                const SizedBox(height: 6),
                for (final s in const [('specific', 'Selected shops'), ('all_view', 'All shops'), ('hide', 'No shops')])
                  row(
                    scope == s.$1,
                    () => set(() => scope = s.$1),
                    Row(children: [
                      Container(
                          width: 15,
                          height: 15,
                          decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(color: scope == s.$1 ? AppColors.primary : AppColors.muted, width: scope == s.$1 ? 5 : 1))),
                      const SizedBox(width: 10),
                      Text(tr(s.$2), style: const TextStyle(fontSize: 14)),
                    ]),
                  ),
                if (scope == 'specific') ...[
                  TextField(
                      decoration: InputDecoration(isDense: true, hintText: tr('Search Shops...')), onChanged: (v) => set(() => shopQ = v.trim().toLowerCase())),
                  const SizedBox(height: 6),
                  for (final s in d.shops.where((s) => '${s['name']}'.toLowerCase().contains(shopQ)))
                    tick('${s['name']}', shopIds.contains('${s['id']}'), (v) => set(() => v ? shopIds.add('${s['id']}') : shopIds.remove('${s['id']}'))),
                ],
                if (scope != 'hide' && cashierRole) ...[
                  const SizedBox(height: 12),
                  SmallCaps('Allowed cashiers'),
                  const SizedBox(height: 4),
                  Text(tr('None ticked = any cashier of the chosen shops.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  const SizedBox(height: 6),
                  if (cashierOpts.isEmpty)
                    Text(tr('Choose a shop to see its cashiers.'), style: TextStyle(fontSize: 12, color: AppColors.muted))
                  else ...[
                    TextField(
                        decoration: InputDecoration(isDense: true, hintText: tr('Search Cashiers...')),
                        onChanged: (v) => set(() => cashQ = v.trim().toLowerCase())),
                    const SizedBox(height: 6),
                    for (final c in cashierOpts.where((c) => '${c['name']}'.toLowerCase().contains(cashQ)))
                      tick('${c['name']}', cashierIds.contains('${c['id']}'),
                          (v) => set(() => v ? cashierIds.add('${c['id']}') : cashierIds.remove('${c['id']}')),
                          sub: '${d.shops.where((s) => s['id'] == c['shop_id']).firstOrNull?['name'] ?? ''}'),
                  ],
                ],
              ]),
            );
          }));
  return r == true;
}
