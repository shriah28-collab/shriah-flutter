// Rules & Permission extra tabs: Overview (role/user × module), Tracking (who is tracked), Activity (rba_audit_logs),
// Entry Rules (entry-rules-settings.tsx) and Login & Security (login-security-settings.tsx).
import 'dart:async';

import 'package:flutter/material.dart';

import '../ui/lucide.dart';
import '../core/calc.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/rba_registry.dart';
import '../core/rules.dart';
import '../core/session.dart';
import '../core/location_tracker.dart';
import '../core/log.dart';
import '../core/theme.dart';
import '../ui/widgets.dart';
import 'live_tracking_screen.dart';
import 'pages.dart' show openPage;
import 'rules_screen.dart';
import '../core/num_input.dart';
import '../ui/unsaved.dart';

// ---------------- Overview ----------------
class RbaOverviewTab extends StatefulWidget {
  final RbaData d;
  const RbaOverviewTab({super.key, required this.d});
  @override
  State<RbaOverviewTab> createState() => _RbaOverviewTabState();
}

class _RbaOverviewTabState extends State<RbaOverviewTab> {
  String mode = 'role', q = '';

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    final pages = rbaPages.where((p) => p.key != 'ai_insights').toList();
    final t = q.toLowerCase();
    final list = <({String name, String sub, Set<String> keys, bool full, Map<String, dynamic>? user})>[
      if (mode == 'role')
        for (final r in d.allRoles.where((r) => r['status'] == 'active' && '${r['name']}'.toLowerCase().contains(t)))
          (
            name: '${r['name']}',
            sub: d.isBase(r) ? tr('everyone') : '${d.usersOf(r['id'])} ${tr(d.usersOf(r['id']) == 1 ? 'user' : 'users')}',
            keys: d.keysOf(r['id']),
            full: false,
            user: null
          )
      else
        for (final u in d.users.where((u) => '${u['name']}'.toLowerCase().contains(t)))
          () {
            final names = [
              for (final a in d.assigns.where((a) => a['user_id'] == u['id']))
                for (final r in d.roles.where((r) => r['id'] == a['role_id'])) '${r['name']}'
            ].join(', ');
            final admin = u['isAdmin'] == true;
            return (
              name: '${u['name']}',
              sub: u['isSuper'] == true
                  ? 'Super Admin'
                  : admin
                      ? 'Manager'
                      : (names.isEmpty ? 'Basic' : names),
              keys: d.effective(u['id'], base: true),
              full: admin,
              user: admin ? null : u
            );
          }(),
    ];
    const amber = AppColors.warning;
    Widget cell(String lv) {
      final (label, c) = switch (lv) {
        'full' => ('Full', AppColors.success),
        'none' => ('–', AppColors.danger),
        'view' => ('View', amber),
        'entry' => ('Entry', amber),
        _ => ('Custom', amber)
      };
      return Container(
        width: 64,
        margin: const EdgeInsets.all(2),
        padding: const EdgeInsets.symmetric(vertical: 5),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: c.withValues(alpha: .12), borderRadius: BorderRadius.circular(8)),
        child: Text(tr(label), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c)),
      );
    }

    return ListView(padding: const EdgeInsets.all(12), children: [
      SegmentTabs(items: [
        ['role', 'By role'],
        ['user', 'By user']
      ], value: mode, onChanged: (s) => setState(() => mode = s)),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
            child: TextField(
                decoration: InputDecoration(isDense: true, hintText: tr(mode == 'role' ? 'Search roles' : 'Search users')),
                onChanged: (v) => setState(() => q = v.trim()))),
      ]),
      const SizedBox(height: 8),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const SizedBox(width: 130),
            for (final p in pages)
              SizedBox(
                  width: 68,
                  child: Text(tr(p.label.replaceAll(' Management', '').replaceAll('Home / ', '')),
                      textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
          ]),
          for (final r in list)
            Row(children: [
              InkWell(
                onTap: r.user == null ? null : () => showEffective(context, r.user!, d),
                child: SizedBox(
                  width: 130,
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
                        Text(r.sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                      ]),
                    ),
                    if (r.user != null) Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Icon(Lucide.eye, size: 14, color: AppColors.muted)),
                  ]),
                ),
              ),
              for (final p in pages) cell(r.full ? 'full' : pageLevel(p, r.keys)),
            ]),
          if (list.isEmpty) Padding(padding: const EdgeInsets.all(16), child: Text(tr('Nothing to show'))),
        ]),
      ),
      const SizedBox(height: 6),
      Text(tr(mode == 'user' ? 'Tap a user to see exactly what they can see.' : 'A user with several roles gets everything from all of them.'),
          style: TextStyle(fontSize: 12, color: AppColors.muted)),
    ]);
  }
}

// ---------------- Tracking (who is tracked) ----------------
class TrackingAccessTab extends StatefulWidget {
  const TrackingAccessTab({super.key});
  @override
  State<TrackingAccessTab> createState() => _TrackingAccessTabState();
}

class _TrackingAccessTabState extends State<TrackingAccessTab> {
  final _k = GlobalKey<AsyncBodyState>();
  String q = '';

  String _ago(String? iso) {
    final t = DateTime.tryParse(iso ?? '');
    if (t == null) return tr('never');
    final m = DateTime.now().difference(t).inMinutes;
    if (m < 1) return tr('just now');
    if (m < 60) return '$m min ago';
    if (m < 1440) return '${m ~/ 60} h ago';
    return ymd(t.toLocal());
  }

  @override
  Widget build(BuildContext context) => AsyncBody<List<List<Map<String, dynamic>>>>(
        key: _k,
        load: () async {
          final r = await Future.wait<dynamic>([db.rpc('emp_track_people'), db.from('emp_tracking').select('user_id,tracking_enabled,last_at')]);
          return [rows(r[0]), rows(r[1])];
        },
        builder: (context, d, reload) {
          final tmap = {for (final t in d[1]) '${t['user_id']}': t};
          final list = d[0].where((p) => '${p['name']}'.toLowerCase().contains(q.toLowerCase())).toList();
          final tracked = d[0].where((p) => tmap['${p['user_id']}']?['tracking_enabled'] == true).length;
          return ListView(padding: const EdgeInsets.all(12), children: [
            Panel(
                padding: const EdgeInsets.all(12),
                child: Row(children: [
                  IconTile(Lucide.mapPin, size: 38, bg: AppColors.accent, color: AppColors.primary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(tr('Location tracking'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                      Text('$tracked ${tr('of')} ${d[0].length} ${tr('people tracked.')}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                    ]),
                  ),
                  OutlinedButton(
                      key: const Key('tracking-open-map'),
                      style: OutlinedButton.styleFrom(minimumSize: const Size(40, 36), padding: const EdgeInsets.symmetric(horizontal: 12)),
                      onPressed: () => openPage(context, 'Live Tracking', (_) => const LiveTrackingScreen()),
                      child: Text(tr('Open map'))),
                ])),
            TextField(
                decoration: InputDecoration(isDense: true, prefixIcon: const Icon(Lucide.search), hintText: tr('Search people')),
                onChanged: (v) => setState(() => q = v.trim())),
            if (list.isEmpty) EmptyState('No people found.'),
            for (final p in list)
              () {
                final t = tmap['${p['user_id']}'];
                final on = t?['tracking_enabled'] == true;
                final online = on && t?['last_at'] != null && DateTime.now().difference(DateTime.parse('${t!['last_at']}')).inMinutes < 3;
                return SwitchRow(
                  secondary: Icon(Icons.circle, size: 12, color: online ? Colors.blue : Colors.grey),
                  title: Text('${p['name']}${p['user_id'] == AppSession.instance.user?.id ? ' (${tr('You')})' : ''}'),
                  subtitle: Text(!on
                      ? tr('Tracking off')
                      : online
                          ? tr('Online now')
                          : '${tr('Last seen')} ${_ago(t?['last_at']?.toString())}'),
                  value: on,
                  onChanged: (v) async {
                    try {
                      await db
                          .from('emp_tracking')
                          .upsert({'user_id': p['user_id'], 'tracking_enabled': v, 'updated_at': DateTime.now().toUtc().toIso8601String()});
                      toast('${tr(v ? 'Tracking on' : 'Tracking off')}: ${p['name']}');
                      // Own switch: start/stop this phone's tracking now, not at the next 2-min check.
                      if (p['user_id'] == AppSession.instance.user?.id) {
                        final t = LocationTracker.instance;
                        if (v && !t.permitted) {
                          await t.requestPermission();
                        } else {
                          await t.refresh();
                        }
                      }
                      reload();
                    } catch (e) {
                      toastError(e);
                    }
                  },
                );
              }(),
          ]);
        },
      );
}

// ---------------- Activity (role changes) ----------------
const _auditLabel = {
  'role_assigned': 'Role given',
  'role_removed': 'Role removed',
  'role_changed': 'Role access changed',
  'role_created': 'Role created',
  'role_deleted': 'Role deleted',
  'role_updated': 'Role renamed / status changed',
  'role_permissions_added': 'Role permissions added',
  'role_permissions_removed': 'Role permissions removed',
  'level_granted': 'Account level granted',
  'level_removed': 'Account level removed',
};

String _auditDetail(Map r) {
  final n = (r['new_value'] as Map?) ?? {}, o = (r['old_value'] as Map?) ?? {};
  switch (r['action_type']) {
    case 'role_assigned':
    case 'role_changed':
      final scope = n['all_shops'] == true
          ? 'all shops'
          : n['shop_scope'] == 'hide'
              ? 'no shops'
              : n['shop_scope'] == 'all_view'
                  ? 'all shops (view)'
                  : 'selected shops';
      return '${r['role_name'] ?? 'Role'} · $scope${n['status'] != null && n['status'] != 'active' ? ' · ${n['status']}' : ''}';
    case 'role_permissions_added':
      return '${r['role_name']} · +${n['count']} permission${n['count'] == 1 ? '' : 's'}';
    case 'role_permissions_removed':
      return '${r['role_name']} · −${o['count']} permission${o['count'] == 1 ? '' : 's'}';
    case 'role_updated':
      return '${o['name'] ?? ''}${o['name'] != n['name'] ? ' → ${n['name']}' : ''}${o['status'] != n['status'] ? ' (${o['status']} → ${n['status']})' : ''}';
    case 'level_granted':
      return '${n['level'] ?? ''}'.replaceAll('_', ' ');
    case 'level_removed':
      return '${o['level'] ?? ''}'.replaceAll('_', ' ');
  }
  return '${r['role_name'] ?? ''}';
}

class RbaAuditTab extends StatefulWidget {
  const RbaAuditTab({super.key});
  @override
  State<RbaAuditTab> createState() => _RbaAuditTabState();
}

class _RbaAuditTabState extends State<RbaAuditTab> {
  String q = '';
  @override
  Widget build(BuildContext context) => AsyncBody<(List<Map<String, dynamic>>, Map<String, String>)>(
        load: () async => (
          rows(await db
              .from('rba_audit_logs')
              .select('id,actor_user_id,target_user_id,role_name,action_type,old_value,new_value,created_at')
              .order('created_at', ascending: false)
              .limit(300)),
          await profileNames(),
        ),
        builder: (context, d, _) {
          final names = d.$2;
          final s = q.toLowerCase();
          final list = d.$1
              .where((r) =>
                  s.isEmpty ||
                  '${_auditLabel[r['action_type']]} ${_auditDetail(r)} ${names['${r['actor_user_id']}']} ${names['${r['target_user_id']}']}'
                      .toLowerCase()
                      .contains(s))
              .toList();
          return ListView(padding: const EdgeInsets.all(12), children: [
            TextField(
                decoration: InputDecoration(isDense: true, prefixIcon: const Icon(Lucide.search), hintText: tr('Search by person, role or action…')),
                onChanged: (v) => setState(() => q = v.trim())),
            if (list.isEmpty) EmptyState('No changes recorded yet. Role and access changes from now on appear here.'),
            for (final r in list)
              Panel(
                  padding: const EdgeInsets.all(10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(
                        child: Text(tr(_auditLabel[r['action_type']] ?? '${r['action_type']}'.replaceAll('_', ' ')),
                            style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: '${r['action_type']}'.contains('removed') || '${r['action_type']}'.contains('deleted') ? AppColors.danger : null)),
                      ),
                      Text(_fmtDt('${r['created_at']}'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                    ]),
                    if (r['target_user_id'] != null)
                      Text('${tr('For')} ${names['${r['target_user_id']}'] ?? tr('Unknown user')}', style: const TextStyle(fontSize: 12)),
                    Text(_auditDetail(r), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                    Text('${tr('By')} ${r['actor_user_id'] == null ? 'System / Super Admin' : names['${r['actor_user_id']}'] ?? 'Unknown'}',
                        style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  ])),
          ]);
        },
      );
}

String _fmtDt(String iso) {
  final t = DateTime.tryParse(iso);
  if (t == null) return '';
  final r = t.toUtc().add(const Duration(hours: 3));
  return '${ymd(r)} ${r.hour.toString().padLeft(2, '0')}:${r.minute.toString().padLeft(2, '0')}';
}

// ---------------- Entry Rules ----------------
const _erTabs = [
  ['shop', 'Shop', ''],
  ['price-compare', 'Price Compare', 'price_compare'],
  ['purchase-tax', 'Purchase Tax', 'purchase_tax'],
  ['company-vault', 'Company Vault', 'company_vault']
];

class EntryRulesTab extends StatefulWidget {
  const EntryRulesTab({super.key});
  @override
  State<EntryRulesTab> createState() => _EntryRulesTabState();
}

class _EntryRulesTabState extends State<EntryRulesTab> {
  String tab = 'shop', scope = 'default';
  List<Map<String, dynamic>> users = [], ruleRows = [], cats = [], pending = [];
  Map<String, dynamic> rules = {};
  bool loading = true, saving = false;
  int formKey = 0;

  String get mod => _erTabs.firstWhere((t) => t[0] == tab)[2];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait<dynamic>([
        db.rpc('er_page_users', params: {'_page': tab}),
        db.from('entry_rules').select('user_id,rules'),
        db.from('vault_categories').select('id,name,kind').eq('is_active', true).order('sort_order'),
        db.from('entry_approvals').select('*').eq('status', 'pending').order('created_at', ascending: false),
        profileNames(),
      ]);
      users = rows(r[0]);
      ruleRows = rows(r[1]);
      cats = rows(r[2]);
      final names = r[4] as Map<String, String>;
      pending = [
        for (final a in rows(r[3])) {...a, 'who': names['${a['requested_by']}'] ?? '${a['requested_by']}'.substring(0, 8)}
      ];
      _merge();
    } catch (e) {
      toastError(e);
    }
    safeSet(() => loading = false);
  }

  void _merge() {
    Map<String, dynamic> of(String? uid) => ((ruleRows.where((x) => x['user_id'] == uid).firstOrNull?['rules'] as Map?) ?? {}).cast<String, dynamic>();
    final def = of(null), own = scope == 'default' ? <String, dynamic>{} : of(scope);
    rules = {...EntryRules.shopDefaults, ...def, ...own};
    rules['types'] = {...(EntryRules.shopDefaults['types'] as Map), ...((def['types'] as Map?) ?? {}), ...((own['types'] as Map?) ?? {})};
    rules['modules'] = {
      for (final m in EntryRules.moduleDefaults.keys)
        m: {...EntryRules.moduleDefaults[m]!, ...(((def['modules'] as Map?)?[m] as Map?) ?? {}), ...(((own['modules'] as Map?)?[m] as Map?) ?? {})},
    };
    formKey++;
  }

  Map<String, dynamic> get m => mod.isEmpty ? <String, dynamic>{} : Map<String, dynamic>.from(((rules['modules'] as Map?)?[mod] as Map?) ?? {});
  void setMod(Map<String, dynamic> p) => setState(() => (rules['modules'] as Map)[mod] = {...m, ...p});
  void setModKey(String k, dynamic v) => (rules['modules'] as Map)[mod] = {...m, k: v};
  void set(String k, dynamic v) => setState(() => rules[k] = v);

  Future<void> _save() async {
    setState(() => saving = true);
    try {
      final patch = mod.isNotEmpty
          ? {
              'modules': {mod: m}
            }
          : {for (final k in EntryRules.shopDefaults.keys) k: rules[k]};
      await db.rpc('er_save_rules', params: {'_user': scope == 'default' ? null : scope, '_patch': patch});
      toast('Saved');
      if (mounted) UnsavedGuard.saved(context);
      ruleRows = rows(await db.from('entry_rules').select('user_id,rules'));
    } catch (e) {
      toastError(e);
    }
    safeSet(() => saving = false);
  }

  Future<void> _resetUser() async {
    try {
      await db.from('entry_rules').delete().eq('user_id', scope);
      toast('This user now follows the default rules');
      ruleRows = rows(await db.from('entry_rules').select('user_id,rules'));
      safeSet(_merge);
    } catch (e) {
      toastError(e);
    }
  }

  Future<void> _decide(String id, bool ok) async {
    try {
      await db.rpc('er_decide_approval', params: {'_id': id, '_approve': ok, '_hours': 24});
      toast(ok ? 'Approved for 24 hours (one use)' : 'Rejected');
      pending.removeWhere((a) => a['id'] == id);
      safeSet(() {});
    } catch (e) {
      toastError(e);
    }
  }

  Widget _sw(String label, bool v, ValueChanged<bool> on, {String? detail}) => SwitchRow(
        title: Text(tr(label)),
        subtitle: detail == null ? null : Text(tr(detail), style: const TextStyle(fontSize: 12)),
        value: v,
        onChanged: on,
      );

  Widget _num(String label, dynamic v, ValueChanged<num?> on, {String? hint, String? suffix}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Labeled(tr(label),
            child: TextFormField(
              key: ValueKey('$formKey/$tab/$label'),
              initialValue: v == null ? '' : num2(v).replaceAll(',', ''),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: numInput,
              decoration: InputDecoration(helperText: hint == null ? null : tr(hint), hintText: tr('No limit'), suffixText: suffix == null ? null : tr(suffix)),
              onChanged: (s) => on(s.trim().isEmpty ? null : (num.tryParse(s) ?? 0).clamp(0, 1e12)),
            )),
      );

  Widget _sec(String t, List<Widget> c) => Panel(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr(t).toUpperCase(), style: TextStyle(fontSize: 12, letterSpacing: .5, color: AppColors.muted, fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        ...c
      ]));

  @override
  Widget build(BuildContext context) {
    if (loading) return const Loading();
    final hasOverride = scope != 'default' && ruleRows.any((r) => r['user_id'] == scope);
    final types = (rules['types'] as Map);
    final picked = ((m['visible_categories'] as List?) ?? const []).map((e) => '$e').toList();
    return Scaffold(
      bottomNavigationBar: FooterBar([
        FilledButton(
            onPressed: saving ? null : _save,
            child: Text(tr(saving
                ? 'Saving…'
                : scope == 'default'
                    ? 'Save default rules'
                    : 'Save rules for this user'))),
        if (hasOverride) OutlinedButton(onPressed: _resetUser, child: Text(tr('Use default'))),
      ]),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Text(tr('Limits for staff. Admins are never limited. Empty number = no limit.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
        if (pending.isNotEmpty)
          Panel(
              color: AppColors.warning.withValues(alpha: .06),
              padding: const EdgeInsets.all(10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${tr('Waiting for your approval')} (${pending.length})', style: const TextStyle(fontWeight: FontWeight.w700)),
                for (final a in pending)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(
                              '${a['who']} · ${a['action']} ${a['entry_type'] == 'suppliers' ? 'supplier' : '${a['entry_type'] ?? ''}'.replaceAll('_', ' ')}${a['amount'] != null ? ' · ${sar(a['amount'])}' : ''}',
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                          if ('${a['reason'] ?? ''}'.isNotEmpty) Text('${a['reason']}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                        ]),
                      ),
                      IconButton(
                          tooltip: tr('Allow'), color: AppColors.success, icon: const Icon(Lucide.circleCheck), onPressed: () => _decide('${a['id']}', true)),
                      IconButton(tooltip: tr('Deny'), color: AppColors.danger, icon: const Icon(Lucide.circleX), onPressed: () => _decide('${a['id']}', false)),
                    ]),
                  ),
              ])),
        const SizedBox(height: 8),
        Labeled(tr('Page'),
            child: DropdownButtonFormField<String>(
              icon: const Icon(Lucide.chevronDown, size: 16),
              isExpanded: true,
              initialValue: tab,
              decoration: InputDecoration(),
              items: [for (final t in _erTabs) DropdownMenuItem(value: t[0], child: Text(tr(t[1])))],
              onChanged: (v) async {
                setState(() {
                  tab = v ?? 'shop';
                  scope = 'default';
                  loading = true;
                });
                await _load();
              },
            )),
        const SizedBox(height: 8),
        Labeled(tr('Rules for'),
            child: DropdownButtonFormField<String>(
              icon: const Icon(Lucide.chevronDown, size: 16),
              key: ValueKey('scope/$tab'),
              isExpanded: true,
              initialValue: scope,
              decoration: InputDecoration(),
              items: [
                DropdownMenuItem(value: 'default', child: Text(tr('Everyone (default)'))),
                for (final u in users)
                  DropdownMenuItem(
                      value: '${u['id']}',
                      child:
                          Text('${u['full_name'] ?? u['email']}${ruleRows.any((r) => r['user_id'] == u['id']) ? ' ★' : ''}', overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => setState(() {
                scope = v ?? 'default';
                _merge();
              }),
            )),
        if (scope != 'default')
          Text(tr(hasOverride ? 'This user has their own rules (★).' : 'This user follows the default rules. Saving creates their own.'),
              style: TextStyle(fontSize: 12, color: AppColors.muted)),
        const SizedBox(height: 8),
        if (tab == 'shop') ...[
          _sec('Entry types allowed', [
            for (final t in const [
              ['sale', 'Sale'],
              ['purchase', 'Purchase'],
              ['expense', 'Expense'],
              ['withdraw', 'Withdraw']
            ])
              _sw(t[1], types[t[0]] != false, (v) => setState(() => types[t[0]] = v)),
          ]),
          _sec('Edit & delete', [
            _num('Can edit entries up to', rules['edit_days'], (v) => rules['edit_days'] = v, hint: "0 = only today's entries", suffix: 'days old'),
            _num('Can delete entries up to', rules['delete_days'], (v) => rules['delete_days'] = v, hint: "0 = only today's entries", suffix: 'days old'),
            _sw('Own entries only', rules['own_only'] == true, (v) => set('own_only', v), detail: 'Staff can change only entries they added'),
            _sw('Reason required to delete', rules['delete_reason'] == true, (v) => set('delete_reason', v)),
            _sw('Lock a date after daily closing', rules['lock_after_closing'] == true, (v) => set('lock_after_closing', v),
                detail: 'No add / edit / delete on a closed date'),
          ]),
          _sec('Limits', [
            _num('Max amount per entry', rules['max_amount'], (v) => rules['max_amount'] = v,
                hint: 'Above this, staff must ask for admin approval', suffix: 'SAR'),
            Row(children: [
              Expanded(child: _time('Work hours from (Saudi time)', 'work_from')),
              const SizedBox(width: 8),
              Expanded(child: _time('to', 'work_to')),
            ]),
            Text(tr('Entries are blocked outside these hours. Leave empty for any time.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
          ]),
          _sec('What staff can see', [
            _sw('Cash balance', rules['view_cash'] != false, (v) => set('view_cash', v)),
            _sw('Reports', rules['can_view_reports'] != false, (v) => set('can_view_reports', v)),
            _sw('Export / download', rules['can_export'] != false, (v) => set('can_export', v), detail: 'PDF, Excel and share on the Shop page'),
            _num('Show only the last', rules['view_days'], (v) => rules['view_days'] = v, hint: 'Older entries are hidden from the shop page', suffix: 'days'),
          ]),
          _sec('App security', [
            _num('Auto sign-out after being idle', rules['idle_logout_min'], (v) => rules['idle_logout_min'] = v, suffix: 'minutes'),
            _sw('Ask for a PIN when the app opens', rules['require_pin'] == true, (v) => set('require_pin', v),
                detail: 'Each staff member sets their own PIN on their phone'),
          ]),
        ],
        if (tab == 'price-compare')
          _sec('What they can do', [
            _sw('Can add', m['can_add'] != false, (v) => setMod({'can_add': v}), detail: 'Products and price records. Off hides the Add buttons'),
            _sw('Can edit', m['can_edit'] != false, (v) => setMod({'can_edit': v}), detail: 'Off hides the Edit buttons'),
            _sw('Can delete', m['can_delete'] != false, (v) => setMod({'can_delete': v}), detail: 'Off hides the Delete buttons'),
            if (m['can_edit'] != false)
              _sw('Admin approval needed to edit', m['edit_needs_approval'] == true, (v) => setMod({'edit_needs_approval': v}),
                  detail: 'Products and price records. Not changed until you approve'),
            if (m['can_delete'] != false) ...[
              _sw('Admin approval needed to delete', m['delete_needs_approval'] == true, (v) => setMod({'delete_needs_approval': v}),
                  detail: 'Products and price records. Not deleted until you approve'),
              _sw('Reason required to delete', m['delete_reason'] == true, (v) => setMod({'delete_reason': v})),
            ],
          ]),
        if (tab == 'purchase-tax') ...[
          _sec('Edit & delete', [
            _num('Can edit entries up to', m['edit_days'], (v) => setModKey('edit_days', v),
                hint: "0 = only today's entries. Older ones need admin approval", suffix: 'days old'),
            _num('Can delete entries up to', m['delete_days'], (v) => setModKey('delete_days', v),
                hint: "0 = only today's entries. Older ones need admin approval", suffix: 'days old'),
            _num('Max amount per entry', m['max_amount'], (v) => setModKey('max_amount', v),
                hint: 'Above this, staff must ask for admin approval', suffix: 'SAR'),
          ]),
          _sec('Reports & export', [
            _sw('Cash Received entry', m['can_cash_in'] != false, (v) => setMod({'can_cash_in': v}),
                detail: 'Off = Purchase entries only. No cash needed in hand, and Cash Received / Cash Remaining are hidden in the summary'),
            _sw('Their entries need verification', m['needs_verify'] != false, (v) => setMod({'needs_verify': v}),
                detail: 'Off = their entries count as verified straight away, and they can still edit or delete their own'),
            _sw('Tax Ledger (report) tab', m['can_report'] == true, (v) => setMod({'can_report': v})),
            _sw('Export', m['can_export'] == true, (v) => setMod({'can_export': v}), detail: 'Supplier list download'),
          ]),
          _sec('Suppliers tab', [
            _sw('Can see the Suppliers tab', m['sup_view'] == true, (v) => setMod({'sup_view': v})),
            if (m['sup_view'] == true) ...[
              _sw('Add supplier', m['sup_add'] == true, (v) => setMod({'sup_add': v})),
              _sw('Edit supplier', m['sup_edit'] == true, (v) => setMod({'sup_edit': v})),
              _sw('Delete (deactivate) supplier', m['sup_delete'] == true, (v) => setMod({'sup_delete': v})),
              if (m['sup_add'] == true || m['sup_edit'] == true || m['sup_delete'] == true)
                _sw('Admin review needed', m['sup_needs_approval'] == true, (v) => setMod({'sup_needs_approval': v}),
                    detail: 'Add / edit saves at once, but entries cannot be added to that supplier until you approve it on the Review page'),
            ],
          ]),
        ],
        if (tab == 'company-vault') ...[
          _sec('Which shops they can see', [
            DropdownButtonFormField<String>(
              icon: const Icon(Lucide.chevronDown, size: 16),
              key: ValueKey('vs/$formKey/$scope'),
              isExpanded: true,
              initialValue: m['shop_scope'] == 'own' ? 'own' : 'all',
              items: [DropdownMenuItem(value: 'all', child: Text(tr('All shops'))), DropdownMenuItem(value: 'own', child: Text(tr('Only their own shop')))],
              onChanged: (v) => setMod({'shop_scope': v ?? 'all'}),
            ),
            Text(tr('"Own shop" hides other shops\' papers and also stops adding, editing or deleting them. Papers with no shop are hidden too.'),
                style: TextStyle(fontSize: 12, color: AppColors.muted)),
          ]),
          _sec('What they can do', [
            _sw('Add', m['can_add'] != false, (v) => setMod({'can_add': v})),
            _sw('Edit', m['can_edit'] != false, (v) => setMod({'can_edit': v})),
            _sw('Delete', m['can_delete'] != false, (v) => setMod({'can_delete': v})),
          ]),
          _sec('Delete', [
            _sw('Reason required to delete a document', m['delete_reason'] == true, (v) => setMod({'delete_reason': v})),
            _sw('Admin approval needed to delete', m['delete_needs_approval'] == true, (v) => setMod({'delete_needs_approval': v})),
          ]),
          _sec('Document types they can see', [
            Text(tr('Leave all unticked to show every type.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
            for (final c in cats)
              CheckLine('${c['name']}', picked.contains('${c['id']}'), (v) {
                final next = v ? [...picked, '${c['id']}'] : picked.where((x) => x != '${c['id']}').toList();
                setMod({'visible_categories': next.isEmpty ? null : next});
              }),
            if (cats.isEmpty) Text(tr('No document types yet.')),
          ]),
        ],
        const SizedBox(height: 80),
      ]),
    );
  }

  Widget _time(String label, String key) => OutlinedButton(
        onPressed: () async {
          final cur = '${rules[key] ?? ''}';
          final init =
              cur.contains(':') ? TimeOfDay(hour: int.parse(cur.split(':')[0]), minute: int.parse(cur.split(':')[1])) : const TimeOfDay(hour: 8, minute: 0);
          final t = await showTimePicker(context: context, initialTime: init);
          if (t != null) set(key, '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}');
        },
        onLongPress: () => set(key, null),
        child: Text('${tr(label)}: ${rules[key] ?? '—'}', overflow: TextOverflow.ellipsis),
      );
}

// ---------------- Login & Security (port of web components/settings/login-security-settings.tsx) ----------------
class LoginSecurityTab extends StatefulWidget {
  const LoginSecurityTab({super.key});
  @override
  State<LoginSecurityTab> createState() => _LoginSecurityTabState();
}

String _ago(dynamic v) {
  final t = DateTime.tryParse('${v ?? ''}');
  if (v == null) return 'never';
  if (t == null) return '—';
  final m = (DateTime.now().difference(t).inSeconds / 60).round();
  if (m < 2) return 'just now';
  if (m < 60) return '$m min ago';
  final h = (m / 60).round();
  if (h < 24) return '$h h ago';
  final d = (h / 24).round();
  if (d < 7) return '$d day${d == 1 ? '' : 's'} ago';
  return fmtDate(v).substring(0, 6);
}

bool _online(dynamic v) {
  final t = DateTime.tryParse('${v ?? ''}');
  return t != null && DateTime.now().difference(t).inMinutes < 10;
}

String _device(dynamic ua) {
  final s = '${ua ?? ''}';
  if (s.isEmpty) return 'Unknown device';
  bool has(String p) => RegExp(p, caseSensitive: false).hasMatch(s);
  final os = has('Android')
      ? 'Android'
      : has(r'iPhone|iPad|iOS')
          ? 'iPhone'
          : has('Windows')
              ? 'Windows'
              : has('Mac OS')
                  ? 'Mac'
                  : has('Linux')
                      ? 'Linux'
                      : 'Unknown';
  final app = has(r'; wv\)|Capacitor|Dart/')
      ? 'ShRiAh app'
      : RegExp(r'Edg/').hasMatch(s)
          ? 'Edge'
          : RegExp(r'Chrome/').hasMatch(s)
              ? 'Chrome'
              : RegExp(r'Firefox/').hasMatch(s)
                  ? 'Firefox'
                  : RegExp(r'Safari/').hasMatch(s)
                      ? 'Safari'
                      : 'Browser';
  return '$app · $os';
}

String _initials(String s) {
  final w = s.trim().split(RegExp(r'[\s@._]+')).where((x) => x.isNotEmpty).take(2).map((x) => x[0].toUpperCase()).join();
  return w.isEmpty ? '?' : w;
}

String _riyadhTime(dynamic v) {
  final t = DateTime.tryParse('${v ?? ''}')?.toUtc().add(const Duration(hours: 3));
  if (t == null) return '';
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '$h:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'AM' : 'PM'}';
}

class _LoginSecurityTabState extends State<LoginSecurityTab> {
  Map<String, dynamic>? data;
  bool loading = true, failed = false;
  String q = '';
  String? openDev;
  Timer? _timer;

  bool get isAdmin => AppSession.instance.access?.isAdmin == true;
  bool get isSuper => AppSession.instance.access?.isSuperAdmin == true;

  @override
  void initState() {
    super.initState();
    if (isAdmin) {
      _load();
      _timer = Timer.periodic(const Duration(seconds: 60), (_) => _load());
    } else {
      loading = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await callServer('flutter-employee', 'getLoginSecurity');
      safeSet(() {
        data = Map<String, dynamic>.from(r as Map);
        failed = false;
      });
    } catch (e, st) {
      logError('login security', e, st);
      safeSet(() => failed = true);
    }
    safeSet(() => loading = false);
  }

  List<Map<String, dynamic>> get users => [for (final u in (data?['users'] as List? ?? [])) Map<String, dynamic>.from(u as Map)];

  Future<void> _passwordSheet({required bool mine, String? userId, required String title}) async {
    final cur = TextEditingController(), pw = TextEditingController(), pw2 = TextEditingController();
    var out = true, busy = false;
    await showSheet(
        context,
        (c) => StatefulBuilder(builder: (c, set) {
              Future<void> go() async {
                if (pw.text.length < 6) return toast('At least 6 characters', error: true);
                if (pw.text != pw2.text) return toast('Passwords do not match', error: true);
                set(() => busy = true);
                try {
                  if (mine) {
                    await callServer('flutter-employee', 'changeMyPassword', {'current': cur.text, 'password': pw.text});
                  } else {
                    await callServer('flutter-employee', 'adminSetPassword', {'userId': userId, 'password': pw.text});
                    if (out) {
                      try {
                        await callServer('flutter-employee', 'forceLogoutUser', {'userId': userId});
                      } catch (e, st) {
                        logError('force logout after password', e, st);
                      }
                    }
                  }
                  toast('Password saved');
                  if (c.mounted) Navigator.of(c).pop();
                  _load();
                } catch (e) {
                  toastError(e);
                }
                if (c.mounted) set(() => busy = false);
              }

              return Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.of(c).viewInsets.bottom),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(tr(title), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 12),
                  if (mine) ...[
                    TextField(
                        key: const Key('ls-current'),
                        controller: cur,
                        obscureText: true,
                        autofillHints: const [AutofillHints.password],
                        decoration: InputDecoration(hintText: tr('Current password')),
                        onChanged: (_) => set(() {})),
                    const SizedBox(height: 10),
                  ],
                  TextField(
                      key: const Key('ls-new'),
                      controller: pw,
                      obscureText: true,
                      autofillHints: const [AutofillHints.newPassword],
                      decoration: InputDecoration(hintText: tr('New password')),
                      onChanged: (_) => set(() {})),
                  const SizedBox(height: 10),
                  TextField(key: const Key('ls-new2'), controller: pw2, obscureText: true, decoration: InputDecoration(hintText: tr('Repeat new password'))),
                  if (!mine) CheckLine(tr('Sign out from all devices'), out, (v) => set(() => out = v)),
                  const SizedBox(height: 10),
                  FilledButton(
                      key: const Key('ls-save'),
                      onPressed: busy || pw.text.length < 6 || (mine && cur.text.isEmpty) ? null : go,
                      child: Text(tr('Save password'))),
                  if (!mine) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(color: const Color(0xFFFFFBEB), borderRadius: BorderRadius.circular(12)),
                      child: Text(tr('Give this password to the employee now. It cannot be read again later.'),
                          style: const TextStyle(fontSize: 12, color: AppColors.warning)),
                    ),
                  ],
                ]),
              );
            }));
  }

  Future<void> _logout(Map<String, dynamic> u) async {
    final name = '${u['full_name'] ?? u['email'] ?? ''}';
    if (!await confirm(context, 'Sign out this user?',
        message: '$name ${tr('will be signed out from all devices and must log in again.')}', ok: 'Sign out', danger: true)) return;
    try {
      final r = await callServer('flutter-employee', 'forceLogoutUser', {'userId': u['user_id']});
      final n = toNum((r as Map)['sessions']).toInt();
      toast('${tr('Signed out')} ($n device${n == 1 ? '' : 's'})');
      _load();
    } catch (e) {
      toastError(e);
    }
  }

  Widget _stat(String label, String value, {Color? color}) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr(label).toUpperCase(), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: .4, color: AppColors.muted)),
            Text(value, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: color)),
          ]),
        ),
      );

  /// Nobody can read a password, not even a Super Admin; a forgotten one is replaced.
  Widget _passwordView() => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          Icon(Lucide.lock, size: 14, color: AppColors.muted),
          const SizedBox(width: 8),
          Expanded(child: Text(tr('Nobody can see a password. If it is forgotten, set a new one.'), style: TextStyle(fontSize: 12, color: AppColors.muted))),
        ]),
      );

  Widget _user(Map<String, dynamic> u) {
    final id = '${u['user_id']}';
    final on = _online(u['last_active']);
    final devs = [for (final d in (u['devices'] as List? ?? [])) Map<String, dynamic>.from(d as Map)];
    final name = '${u['full_name'] ?? ''}'.isNotEmpty ? '${u['full_name']}' : '${u['email'] ?? ''}';
    final failedN = toNum(u['failed_logins']).toInt();
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Stack(clipBehavior: Clip.none, children: [
            CircleAvatar(
                radius: 20,
                backgroundColor: AppColors.primary.withValues(alpha: .15),
                child: Text(_initials(name), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.primary))),
            Positioned(
                right: -1,
                bottom: -1,
                child: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: on ? const Color(0xFF10B981) : AppColors.muted.withValues(alpha: .4),
                        border: Border.all(color: AppColors.card, width: 2)))),
          ]),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              Text(
                  '${on ? tr('Active now') : '${tr('Last activity')} ${_ago(u['last_active'])}'}${devs.isNotEmpty ? ' · ${_device(devs.first['agent'])}' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: AppColors.muted)),
            ]),
          ),
          if (u['banned'] == true)
            Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: AppColors.danger.withValues(alpha: .1), borderRadius: BorderRadius.circular(99)),
                child: Text(tr('Blocked'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.danger)))
          else
            InkWell(
              borderRadius: BorderRadius.circular(99),
              onTap: devs.isEmpty ? null : () => setState(() => openDev = openDev == id ? null : id),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: devs.isEmpty ? AppColors.soft : const Color(0x1A10B981), borderRadius: BorderRadius.circular(99)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(devs.isEmpty ? tr('offline') : '${devs.length} device${devs.length == 1 ? '' : 's'}',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: devs.isEmpty ? AppColors.muted : AppColors.success)),
                  if (devs.isNotEmpty) Icon(openDev == id ? Lucide.chevronUp : Lucide.chevronDown, size: 12, color: AppColors.success),
                ]),
              ),
            ),
        ]),
        if (openDev == id && devs.isNotEmpty) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
            child: Column(children: [
              for (final d in devs)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(children: [
                    Icon(RegExp(r'Android|iPhone|iPad', caseSensitive: false).hasMatch('${d['agent'] ?? ''}') ? Lucide.smartphone : Lucide.monitor,
                        size: 14, color: AppColors.muted),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text.rich(
                        TextSpan(children: [
                          TextSpan(text: _device(d['agent']), style: const TextStyle(fontWeight: FontWeight.w500)),
                          if ('${d['ip'] ?? ''}'.isNotEmpty) TextSpan(text: ' · ${d['ip']}', style: TextStyle(color: AppColors.muted)),
                        ]),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    Text(_ago(d['last']), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  ]),
                ),
            ]),
          ),
        ],
        const SizedBox(height: 10),
        _passwordView(),
        if (u['locked_until'] != null)
          Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('${tr('Login locked until')} ${_riyadhTime(u['locked_until'])} (${tr('3 wrong passwords')})',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.danger))),
        if (failedN > 0)
          Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('${tr('Failed password attempts')}: $failedN${u['last_failed_at'] != null ? ' (last ${_ago(u['last_failed_at'])})' : ''}',
                  style: const TextStyle(fontSize: 12, color: AppColors.warning))),
        if (isSuper) ...[
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
                child: OutlinedButton.icon(
                    onPressed: () => _passwordSheet(mine: false, userId: id, title: '${tr('New password')} — $name'),
                    icon: const Icon(Lucide.key, size: 16),
                    label: Text(tr('New password')))),
            if (toNum(u['sessions']) > 0) ...[
              const SizedBox(width: 8),
              Expanded(
                  child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
                      onPressed: () => _logout(u),
                      icon: const Icon(Lucide.logOut, size: 16),
                      label: Text(tr('Sign out')))),
            ],
          ]),
        ],
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final meId = data?['me'];
    final all = users;
    final mine = all.where((u) => u['user_id'] == meId).toList();
    final me = mine.isEmpty ? null : mine.first;
    final ql = q.trim().toLowerCase();
    final list = all.where((u) => u['user_id'] != meId && (ql.isEmpty || '${u['full_name'] ?? ''} ${u['email'] ?? ''}'.toLowerCase().contains(ql))).toList();
    final onlineCount = all.where((u) => _online(u['last_active'])).length;
    final devCount = all.fold<int>(0, (a, u) => a + toNum(u['sessions']).toInt());
    final myEmail = me?['email'] ?? AppSession.instance.user?.email ?? '';
    final myName = '${me?['full_name'] ?? ''}'.isNotEmpty ? '${me!['full_name']}' : '$myEmail';
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.all(12), children: [
        if (isAdmin)
          Row(children: [
            _stat('Accounts', '${all.length}'),
            const SizedBox(width: 8),
            _stat('Online now', '$onlineCount', color: AppColors.success),
            const SizedBox(width: 8),
            _stat('Devices', '$devCount')
          ]),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(gradient: primaryGradient(), borderRadius: BorderRadius.circular(16)),
          child: Row(children: [
            CircleAvatar(
                radius: 20,
                backgroundColor: Colors.white.withValues(alpha: .2),
                child: Text(_initials(myName.isEmpty ? 'Me' : myName), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Colors.white))),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('My account'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white)),
                Text('$myEmail${me != null ? ' · ${me['sessions']} device${toNum(me['sessions']) == 1 ? '' : 's'}' : ''}',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Colors.white70)),
              ]),
            ),
            FilledButton.icon(
              key: const Key('ls-change-mine'),
              style: FilledButton.styleFrom(
                      backgroundColor: Colors.white.withValues(alpha: .2),
                      foregroundColor: Colors.white,
                      minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 10))
                  .copyWith(backgroundBuilder: (context, states, child) => child ?? const SizedBox.shrink()),
              onPressed: () => _passwordSheet(mine: true, title: 'Change my password'),
              icon: const Icon(Lucide.key, size: 14),
              label: Text(tr('Change password'), style: const TextStyle(fontSize: 12)),
            ),
          ]),
        ),
        if (isAdmin) ...[
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
                child: TextField(
                    decoration: InputDecoration(prefixIcon: const Icon(Lucide.search), hintText: tr('Search staff name or email…')),
                    onChanged: (v) => setState(() => q = v))),
            const SizedBox(width: 8),
            IconButton.outlined(tooltip: tr('Refresh'), onPressed: _load, icon: const Icon(Lucide.refreshCw)),
          ]),
          const SizedBox(height: 10),
          if (loading) Text(tr('Loading…'), style: TextStyle(fontSize: 13, color: AppColors.muted)),
          if (failed) Text(tr('Could not load login information.'), style: const TextStyle(fontSize: 13, color: AppColors.danger)),
          for (final u in list) _user(u),
          if (!loading && list.isEmpty)
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
              child: Text(tr('No match'), textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: AppColors.muted)),
            ),
          const SizedBox(height: 8),
          Text(
              tr('Signing a user out ends their sessions on all devices. They can log in again with their password. To stop a person for good, deactivate them from Employees or Rules & Permission.'),
              style: TextStyle(fontSize: 12, color: AppColors.muted)),
        ],
      ]),
    );
  }
}
