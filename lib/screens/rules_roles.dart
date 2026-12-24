// Roles tab of Rules & Permission (src/components/rba/role-levels.tsx): one level per page, assigned employees, standard roles.
import 'package:flutter/material.dart';

import '../core/i18n.dart';
import '../core/rba_registry.dart';
import '../core/rules.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/lucide.dart';
import '../ui/widgets.dart';
import 'rules_screen.dart';
import '../core/calc.dart';

Future<String> _newRole(String name, String? description, Iterable<String> keys, {String status = 'active'}) async {
  final id = '${(await db.from('rba_roles').insert({
            'name': name,
            'description': description,
            'status': status,
            'created_by': AppSession.instance.user!.id
          }).select('id').single())['id']}';
  if (keys.isNotEmpty) {
    await db.from('rba_role_permissions').insert([
      for (final k in keys) {'role_id': id, 'permission_key': k}
    ]);
  }
  return id;
}

class RolesTab extends StatefulWidget {
  final RbaData d;
  final Future<void> Function() reload;
  const RolesTab(this.d, this.reload, {super.key});
  @override
  State<RolesTab> createState() => _RolesTabState();
}

class _RolesTabState extends State<RolesTab> {
  bool busy = false;

  Future<void> _run(Future<void> Function() job) async {
    try {
      await job();
      await widget.reload();
    } catch (e) {
      showActionError(e);
    }
  }

  Future<void> _edit(Map<String, dynamic>? r) async {
    final saved = await pushSheet<bool>(context, (_) => _RoleEditor(role: r, d: widget.d));
    if (saved == true) await widget.reload();
  }

  Future<void> _people(Map<String, dynamic> r) async {
    await pushSheet<void>(context, (_) => _RoleEmployees(role: r, d: widget.d));
    await widget.reload();
  }

  Future<void> _menu(String v, Map<String, dynamic> r) async {
    final d = widget.d;
    switch (v) {
      case 'edit':
        await _edit(r);
      case 'people':
        await _people(r);
      case 'copy':
        var name = '${r['name']} (copy)', n = 2;
        while (d.allRoles.any((x) => x['name'] == name)) {
          name = '${r['name']} (copy ${n++})';
        }
        await _run(() async {
          await _newRole(name, r['description']?.toString(), d.keysOf(r['id']).where(allKeys.contains));
          toast('Role duplicated');
        });
      case 'toggle':
        await _run(() => mustChange(db
            .from('rba_roles')
            .update({'status': r['status'] == 'active' ? 'disabled' : 'active', 'updated_at': DateTime.now().toUtc().toIso8601String()}).eq('id', r['id'])));
      case 'delete':
        final n = d.usersOf(r['id']);
        if (!await confirm(context, '${tr('Delete role')} "${r['name']}"?',
            message: '$n ${tr(n == 1 ? 'assigned user' : 'assigned users')} ${tr('will lose this role. Users and business data are not deleted.')}',
            ok: 'Delete Role',
            danger: true)) {
          return;
        }
        await _run(() async {
          await mustChange(db.from('rba_roles').delete().eq('id', r['id']));
          toast('Role deleted');
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    final missing = [
      for (final t in roleTemplates)
        if (!d.allRoles.any((r) => '${r['name']}'.toLowerCase() == t.name.toLowerCase())) t
    ];
    return ListView(padding: const EdgeInsets.fromLTRB(14, 10, 14, 24), children: [
      if (missing.isNotEmpty)
        Panel(
          color: AppColors.primary.withValues(alpha: .05),
          borderColor: AppColors.primary.withValues(alpha: .3),
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(Lucide.sparkles, size: 16, color: AppColors.primary),
              const SizedBox(width: 6),
              Text(tr('Standard roles'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))
            ]),
            const SizedBox(height: 4),
            Text('${missing.map((t) => t.name).join(', ')} — ${tr('ready-made, you can edit them afterwards.')}',
                style: TextStyle(fontSize: 12, color: AppColors.muted)),
            const SizedBox(height: 10),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      setState(() => busy = true);
                      await _run(() async {
                        for (final t in missing) {
                          await _newRole(t.name, t.description, t.keys);
                        }
                        toast('${missing.length} ${tr('standard roles created')}');
                      });
                      if (mounted) setState(() => busy = false);
                    },
              child: Text(busy ? tr('Creating…') : '${tr('Create')} ${missing.length} ${tr(missing.length == 1 ? 'standard role' : 'standard roles')}'),
            ),
          ]),
        ),
      OutlinedButton.icon(
          key: const Key('role-new'), onPressed: () => _edit(null), icon: const Icon(Lucide.plus, size: 16), label: Text(tr('Create custom role'))),
      const SizedBox(height: 10),
      for (final r in d.allRoles) _card(d, r),
    ]);
  }

  Widget _card(RbaData d, Map<String, dynamic> r) {
    final base = d.isBase(r), on = r['status'] == 'active', users = d.usersOf(r['id']);
    return Panel(
      padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Lucide.shieldCheck, size: 20, color: AppColors.primary),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${r['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            if ('${r['description'] ?? ''}'.isNotEmpty)
              Text('${r['description']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
            const SizedBox(height: 4),
            if (base)
              Text(tr('Given to every user automatically'), style: TextStyle(fontSize: 12, color: AppColors.muted))
            else
              Row(children: [
                Text('$users ${tr(users == 1 ? 'user' : 'users')} · ', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                InkWell(
                    onTap: () => _people(r),
                    child: Text('${d.employeesOf(r['id'])} ${tr('employees')}',
                        style: TextStyle(fontSize: 12, color: AppColors.primary, fontWeight: FontWeight.w500))),
              ]),
          ]),
        ),
        const SizedBox(width: 6),
        TonePill(
            tr(base
                ? 'Automatic'
                : on
                    ? 'Active'
                    : 'Disabled'),
            base
                ? AppColors.primary
                : on
                    ? AppColors.success
                    : AppColors.muted),
        PopupMenuButton<String>(
          key: Key('role-menu-${r['id']}'),
          padding: EdgeInsets.zero,
          icon: Icon(Lucide.ellipsisVertical, size: 18, color: AppColors.muted),
          onSelected: (v) => _menu(v, r),
          itemBuilder: (_) => [
            menuItem('edit', Lucide.pencil, 'Edit'),
            if (!base) menuItem('people', Lucide.users, 'Assigned Employees'),
            if (!base) menuItem('copy', Lucide.copy, 'Duplicate'),
            if (!base) menuItem('toggle', Lucide.power, on ? 'Disable' : 'Enable'),
            if (!base) menuItem('delete', Lucide.trash2, 'Delete', danger: true),
          ],
        ),
      ]),
    );
  }
}

// ---------------- Role editor ----------------
class _RoleEditor extends StatefulWidget {
  final Map<String, dynamic>? role;
  final RbaData d;
  const _RoleEditor({required this.role, required this.d});
  @override
  State<_RoleEditor> createState() => _RoleEditorState();
}

class _RoleEditorState extends State<_RoleEditor> {
  late final r = widget.role;
  late final name = TextEditingController(text: '${r?['name'] ?? ''}'), desc = TextEditingController(text: '${r?['description'] ?? ''}');
  late bool active = (r?['status'] ?? 'active') == 'active';
  late final Set<String> had = r == null ? {} : widget.d.keysOf(r!['id']);
  late Set<String> keys = {...had.where(allKeys.contains)};
  String q = '', open = '', adv = '';
  bool busy = false;

  Future<void> _save() async {
    final nm = name.text.trim();
    if (nm.isEmpty) return toast('Role name is required', error: true);
    if (widget.d.allRoles.any((x) => x['id'] != r?['id'] && '${x['name']}'.toLowerCase() == nm.toLowerCase())) {
      return toast('A role with this name already exists', error: true);
    }
    setState(() => busy = true);
    try {
      final d = desc.text.trim();
      if (r == null) {
        await _newRole(nm, d.isEmpty ? null : d, keys, status: active ? 'active' : 'disabled');
      } else {
        final id = r!['id'];
        await mustChange(db.from('rba_roles').update({
          'name': nm,
          'description': d.isEmpty ? null : d,
          'status': active ? 'active' : 'disabled',
          'updated_at': DateTime.now().toUtc().toIso8601String()
        }).eq('id', id));
        await db.rpc('set_role_permissions', params: {
          '_role': id,
          '_keys': [...keys, ...had.where((k) => !allKeys.contains(k))]
        });
      }
      toast('Role saved');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      showActionError(e);
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _level(String value, ValueChanged<String> on, {bool simple = false, Key? key}) {
    final opts = simple ? const [('none', 'No access'), ('full', 'Allowed')] : levels;
    final color = value == 'none'
        ? AppColors.muted
        : value == 'full'
            ? AppColors.success
            : AppColors.foreground;
    return PopupMenuButton<String>(
      key: key,
      initialValue: value,
      onSelected: on,
      itemBuilder: (_) => [for (final o in opts) menuItem(o.$1, o.$1 == value ? Lucide.check : Lucide.circle, o.$2, primary: o.$1 == value)],
      child: Container(
        width: 126,
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
        child: Row(children: [
          Expanded(
              child: Text(tr(value == 'custom' ? 'Custom' : opts.firstWhere((o) => o.$1 == value, orElse: () => opts.last).$2),
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: color))),
          Icon(Lucide.chevronDown, size: 14, color: AppColors.muted),
        ]),
      ),
    );
  }

  Widget _page(RbaPage p) {
    final detail = p.features.isNotEmpty, isOpen = open == p.key, showAdv = adv == p.key;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: InkWell(
              onTap: detail ? () => setState(() => open = isOpen ? '' : p.key) : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(children: [
                  SizedBox(width: 20, child: detail ? Icon(isOpen ? Lucide.chevronDown : Lucide.chevronRight, size: 16, color: AppColors.muted) : null),
                  Expanded(
                      child:
                          Text(tr(p.label), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
                ]),
              ),
            ),
          ),
          const SizedBox(width: 6),
          _level(pageLevel(p, keys), (l) => setState(() => keys = setPageLevel(p, keys, l)), simple: !detail, key: Key('role-level-${p.key}')),
        ]),
        if (isOpen && detail)
          Container(
            margin: const EdgeInsets.only(top: 6, left: 4),
            padding: const EdgeInsets.only(left: 10),
            decoration: BoxDecoration(border: Border(left: BorderSide(color: AppColors.primary.withValues(alpha: .2), width: 2))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final f in p.features) ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(children: [
                    Expanded(child: Text(tr(f.label), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))),
                    const SizedBox(width: 6),
                    _level(featureLevel(p, f, keys), (l) => setState(() => keys = setFeatureLevel(p, f, keys, l))),
                  ]),
                ),
                if (showAdv)
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: AppColors.soft.withValues(alpha: .5), borderRadius: BorderRadius.circular(12)),
                    child: Column(children: [
                      for (final a in f.actions)
                        CheckLine(tr(actionLabel[a] ?? a), keys.contains(featureKey(p, f, a)),
                            (v) => setState(() => v ? keys.addAll([featureKey(p, f, a), pageViewKey(p)]) : keys.remove(featureKey(p, f, a)))),
                    ]),
                  ),
              ],
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: InkWell(
                  onTap: () => setState(() => adv = showAdv ? '' : p.key),
                  child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text(tr(showAdv ? 'Hide advanced options' : 'Advanced: individual permissions'),
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.primary))),
                ),
              ),
            ]),
          ),
      ]),
    );
  }

  @override
  void dispose() {
    for (final c in [name, desc]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = r != null && widget.d.isBase(r!);
    final pages = rbaPages.where((p) => tr(p.label).toLowerCase().contains(q) || p.label.toLowerCase().contains(q)).toList();
    final others = widget.d.allRoles.where((x) => x['id'] != r?['id']).toList();
    return Scaffold(
      appBar: SheetBar(title: Text(r == null ? tr('Create role') : '${tr('Edit role')} · ${r!['name']}')),
      bottomNavigationBar:
          FormFooter(FilledButton(key: const Key('role-save'), onPressed: busy ? null : _save, child: Text(tr(busy ? 'Saving…' : 'Save role')))),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), children: [
        Labeled('Role name *', child: TextField(key: const Key('role-name'), controller: name, enabled: !base)),
        Labeled('What can this role do? (shown to you when assigning)', child: TextField(controller: desc, maxLines: 2)),
        if (!base) SwitchRow(title: Text(tr('Role active')), value: active, onChanged: (v) => setState(() => active = v)),
        const SizedBox(height: 8),
        TextField(
            decoration: InputDecoration(isDense: true, prefixIcon: const Icon(Lucide.search, size: 18), hintText: tr('Search pages')),
            onChanged: (v) => setState(() => q = v.trim().toLowerCase())),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: others.isEmpty
                  ? null
                  : () async {
                      final id = await pickOne(context, [for (final x in others) ('${x['id']}', Lucide.shieldCheck, '${x['name']}')], title: 'Copy from role…');
                      if (id == null) return;
                      safeSet(() => keys = {...widget.d.keysOf(id).where(allKeys.contains)});
                      toast('${tr('Copied from')} ${others.firstWhere((x) => '${x['id']}' == id)['name']}');
                    },
              icon: const Icon(Lucide.copy, size: 15),
              label: FitText(tr('Copy from role…')),
            ),
          ),
          TextButton(onPressed: () => setState(() => keys = {}), child: Text(tr('Clear all'))),
        ]),
        const SizedBox(height: 8),
        Text(tr('Pick a level for each page. Tap a page to fine-tune parts of it or individual actions.'),
            style: TextStyle(fontSize: 12, color: AppColors.muted)),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
          child: Column(children: [
            for (var i = 0; i < pages.length; i++) ...[if (i > 0) Divider(height: 1, color: AppColors.border.withValues(alpha: .6)), _page(pages[i])],
          ]),
        ),
      ]),
    );
  }
}

// ---------------- Assigned employees ----------------
class _RoleEmployees extends StatefulWidget {
  final Map<String, dynamic> role;
  final RbaData d;
  const _RoleEmployees({required this.role, required this.d});
  @override
  State<_RoleEmployees> createState() => _RoleEmployeesState();
}

class _RoleEmployeesState extends State<_RoleEmployees> {
  late RbaData d = widget.d;
  String q = '';
  String? busy;

  Future<void> _toggle(String userId, Map<String, dynamic>? a) async {
    setState(() => busy = userId);
    try {
      if (a != null) {
        await mustChange(db.from('rba_user_roles').delete().eq('id', a['id']));
      } else {
        await db.from('rba_user_roles').insert({
          'user_id': userId,
          'role_id': widget.role['id'],
          'status': 'active',
          'all_shops': false,
          'shop_scope': 'specific',
          'assigned_by': AppSession.instance.user!.id
        });
      }
      final n = await loadRba();
      if (mounted) setState(() => d = n);
    } catch (e) {
      showActionError(e);
    }
    if (mounted) setState(() => busy = null);
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.role['id'];
    final list = d.employees.where((e) => '${e['name']}'.toLowerCase().contains(q)).toList();
    return Scaffold(
      appBar: SheetBar(title: Text('${widget.role['name']} · ${tr('Assigned Employees')}: ${d.employeesOf(id)}')),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 20), children: [
        TextField(
            decoration: InputDecoration(isDense: true, prefixIcon: const Icon(Lucide.search, size: 18), hintText: tr('Search employees')),
            onChanged: (v) => setState(() => q = v.trim().toLowerCase())),
        if (d.keysOf(id).any((k) => isShopKey(k) || isPaperKey(k)))
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(tr("New assignments start with no shops selected. Set the shops from the user's Manage Access."),
                style: TextStyle(fontSize: 12, color: AppColors.muted)),
          ),
        const SizedBox(height: 8),
        if (list.isEmpty) EmptyState('No employees found'),
        for (final e in list)
          () {
            final u = d.users.where((x) => e['user_id'] != null && x['id'] == e['user_id']).firstOrNull;
            final a = u == null ? null : d.assigns.where((x) => x['user_id'] == u['id'] && x['role_id'] == id).firstOrNull;
            final sub = [
              if ('${e['shop_name'] ?? ''}'.isNotEmpty) '${e['shop_name']}',
              tr(u == null
                  ? 'No login'
                  : u['is_disabled'] == true
                      ? 'Inactive'
                      : 'Active'),
              if (a != null && a['status'] != 'active') tr('assignment off'),
            ].join(' · ');
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
              child: u == null || u['isAdmin'] == true
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(children: [
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('${e['name']}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                            Text(sub, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                          ]),
                        ),
                        TonePill(tr(u == null ? 'No login' : 'Admin'), u == null ? AppColors.muted : AppColors.primary),
                      ]),
                    )
                  : CheckLine('${e['name']}', a != null, busy == '${u['id']}' ? null : (_) => _toggle('${u['id']}', a), sub: sub),
            );
          }(),
      ]),
    );
  }
}
