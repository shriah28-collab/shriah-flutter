// Rules By Ahsan (src/routes/_app/rules-by-ahsan.tsx): users & role assignments, roles & permission keys.
import 'package:flutter/material.dart';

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
      TextField(decoration: InputDecoration(prefixIcon: const Icon(Icons.search, size: 19), hintText: tr('Search users')), onChanged: (v) => setState(() => q = v.trim())),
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
              ]),
              const SizedBox(height: 8),
              Wrap(spacing: 5, runSpacing: 5, children: [
                if (admin)
                  Pill(tr('Admin — full access'))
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
                OutlinedButton.icon(onPressed: open, icon: const Icon(Icons.shield_outlined, size: 15), label: Text(tr('Manage Access'))),
              ],
            ]),
          );
        }),
    ]);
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
        child: const Icon(Icons.add),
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
      appBar: AppBar(title: Text('${widget.user['name']}')),
      floatingActionButton: FloatingActionButton.extended(heroTag: null, 
        onPressed: () async {
          if (await _assignForm(context, d, widget.user)) await _refresh();
        },
        icon: const Icon(Icons.add),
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
  final r = await Navigator.of(context).push<bool>(MaterialPageRoute(
    builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
      final cashierOpts = scope == 'hide' ? <Map<String, dynamic>>[] : d.cashiers.where((c) => scope == 'all_view' || shopIds.contains('${c['shop_id']}')).toList();
      return Scaffold(
        appBar: AppBar(title: Text(tr(assign == null ? 'Add role' : 'Edit scope'))),
        body: ListView(padding: const EdgeInsets.all(12), children: [
          DropdownButtonFormField<String>(isExpanded: true, 
            initialValue: roleId,
            decoration: InputDecoration(labelText: tr('Role')),
            items: [for (final r in d.roles.where((r) => r['status'] == 'active' || r['id'] == roleId)) DropdownMenuItem(value: '${r['id']}', child: Text('${r['name']}'))],
            onChanged: assign != null ? null : (v) => set(() => roleId = v),
          ),
          const SizedBox(height: 8),
          FieldLabel('Shops'),
          Wrap(spacing: 6, children: [
            for (final s in const [['specific', 'Specific shops'], ['all_view', 'All shops'], ['hide', 'No shops']]) ChoiceChip(label: Text(tr(s[1])), selected: scope == s[0], onSelected: (_) => set(() => scope = s[0])),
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
    }),
  ));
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
      appBar: AppBar(title: Text('${widget.role['name']}'), actions: [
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
