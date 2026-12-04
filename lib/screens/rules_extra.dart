// Rules & Permission extra tabs: Overview (role/user × module), Tracking (who is tracked), Activity (rba_audit_logs),
// Entry Rules (entry-rules-settings.tsx) and Login & Security (own password; account list stays on the web).
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show UserAttributes;
import 'package:url_launcher/url_launcher.dart';

import '../core/calc.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/rules.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/widgets.dart';
import 'rules_screen.dart';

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
    final modules = <String, Set<String>>{};
    for (final p in d.perms) {
      final m = '${p['module'] ?? ''}';
      if (m.isEmpty || m == 'ai_insights') continue;
      modules.putIfAbsent(m, () => {}).add('${p['permission_key']}');
    }
    final mods = modules.keys.toList()..sort();
    final t = q.toLowerCase();
    final list = <({String name, String sub, Set<String> keys, bool full})>[
      if (mode == 'role')
        for (final r in d.roles.where((r) => r['status'] == 'active' && '${r['name']}'.toLowerCase().contains(t)))
          (name: '${r['name']}', sub: '${d.assigns.where((a) => a['role_id'] == r['id']).map((a) => a['user_id']).toSet().length} ${tr('users')}', keys: d.keysBy['${r['id']}'] ?? {}, full: false)
      else
        for (final u in d.users.where((u) => '${u['name']}'.toLowerCase().contains(t)))
          () {
            final as = d.assigns.where((a) => a['user_id'] == u['id'] && a['status'] == 'active');
            final keys = <String>{for (final a in as) ...?d.keysBy['${a['role_id']}']};
            final names = as.map((a) => '${d.roles.where((r) => r['id'] == a['role_id']).firstOrNull?['name'] ?? ''}').where((x) => x.isNotEmpty).join(', ');
            return (name: '${u['name']}', sub: u['isAdmin'] == true ? 'Admin' : (names.isEmpty ? 'Basic' : names), keys: keys, full: u['isAdmin'] == true);
          }(),
    ];
    Widget cell(String lv) {
      final (label, c) = switch (lv) { 'full' => ('Full', AppColors.success), 'partial' => ('Partial', AppColors.warning), _ => ('–', AppColors.danger) };
      return Container(
        width: 64,
        margin: const EdgeInsets.all(2),
        padding: const EdgeInsets.symmetric(vertical: 4),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: c.withValues(alpha: .12), borderRadius: BorderRadius.circular(6)),
        child: Text(tr(label), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: c)),
      );
    }

    return ListView(padding: const EdgeInsets.all(12), children: [
      Row(children: [
        SegmentedButton<String>(
          segments: [ButtonSegment(value: 'role', label: Text(tr('By role'))), ButtonSegment(value: 'user', label: Text(tr('By user')))],
          selected: {mode},
          onSelectionChanged: (s) => setState(() => mode = s.first),
        ),
        const SizedBox(width: 8),
        Expanded(child: TextField(decoration: InputDecoration(isDense: true, hintText: tr(mode == 'role' ? 'Search roles' : 'Search users')), onChanged: (v) => setState(() => q = v.trim()))),
      ]),
      const SizedBox(height: 8),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const SizedBox(width: 130),
            for (final m in mods) SizedBox(width: 68, child: Text(m.replaceAll('_', ' '), textAlign: TextAlign.center, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600))),
          ]),
          for (final r in list)
            Row(children: [
              SizedBox(
                width: 130,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
                  Text(tr(r.sub), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, color: AppColors.muted)),
                ]),
              ),
              for (final m in mods)
                cell(r.full
                    ? 'full'
                    : () {
                        final have = modules[m]!.where(r.keys.contains).length;
                        return have == 0 ? 'none' : have == modules[m]!.length ? 'full' : 'partial';
                      }()),
            ]),
          if (list.isEmpty) Padding(padding: const EdgeInsets.all(16), child: Text(tr('Nothing to show'))),
        ]),
      ),
      const SizedBox(height: 6),
      Text(tr(mode == 'user' ? 'Admins see everything.' : 'A user with several roles gets everything from all of them.'), style: const TextStyle(fontSize: 11, color: AppColors.muted)),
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
            Card(
              child: ListTile(
                leading: const Icon(Icons.location_on_outlined, color: AppColors.primary),
                title: Text(tr('Location tracking')),
                subtitle: Text('$tracked ${tr('of')} ${d[0].length} ${tr('people tracked. The live map opens in the web app.')}'),
                trailing: TextButton(onPressed: () => launchUrl(Uri.parse('https://shriah.shop/live-tracking'), mode: LaunchMode.externalApplication), child: Text(tr('Open map'))),
              ),
            ),
            TextField(decoration: InputDecoration(isDense: true, prefixIcon: const Icon(Icons.search), hintText: tr('Search people')), onChanged: (v) => setState(() => q = v.trim())),
            if (list.isEmpty) EmptyState('No people found.'),
            for (final p in list)
              () {
                final t = tmap['${p['user_id']}'];
                final on = t?['tracking_enabled'] == true;
                final online = on && t?['last_at'] != null && DateTime.now().difference(DateTime.parse('${t!['last_at']}')).inMinutes < 3;
                return SwitchListTile(
                  secondary: Icon(Icons.circle, size: 12, color: online ? Colors.blue : Colors.grey),
                  title: Text('${p['name']}${p['user_id'] == AppSession.instance.user?.id ? ' (${tr('You')})' : ''}'),
                  subtitle: Text(!on ? tr('Tracking off') : online ? tr('Online now') : '${tr('Last seen')} ${_ago(t?['last_at']?.toString())}'),
                  value: on,
                  onChanged: (v) async {
                    try {
                      await db.from('emp_tracking').upsert({'user_id': p['user_id'], 'tracking_enabled': v, 'updated_at': DateTime.now().toUtc().toIso8601String()});
                      toast('${tr(v ? 'Tracking on' : 'Tracking off')}: ${p['name']}');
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
  'role_assigned': 'Role given', 'role_removed': 'Role removed', 'role_changed': 'Role access changed', 'role_created': 'Role created',
  'role_deleted': 'Role deleted', 'role_updated': 'Role renamed / status changed', 'role_permissions_added': 'Role permissions added',
  'role_permissions_removed': 'Role permissions removed', 'level_granted': 'Account level granted', 'level_removed': 'Account level removed',
};

String _auditDetail(Map r) {
  final n = (r['new_value'] as Map?) ?? {}, o = (r['old_value'] as Map?) ?? {};
  switch (r['action_type']) {
    case 'role_assigned':
    case 'role_changed':
      final scope = n['all_shops'] == true ? 'all shops' : n['shop_scope'] == 'hide' ? 'no shops' : n['shop_scope'] == 'all_view' ? 'all shops (view)' : 'selected shops';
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
          rows(await db.from('rba_audit_logs').select('id,actor_user_id,target_user_id,role_name,action_type,old_value,new_value,created_at').order('created_at', ascending: false).limit(300)),
          await profileNames(),
        ),
        builder: (context, d, _) {
          final names = d.$2;
          final s = q.toLowerCase();
          final list = d.$1.where((r) => s.isEmpty || '${_auditLabel[r['action_type']]} ${_auditDetail(r)} ${names['${r['actor_user_id']}']} ${names['${r['target_user_id']}']}'.toLowerCase().contains(s)).toList();
          return ListView(padding: const EdgeInsets.all(12), children: [
            TextField(decoration: InputDecoration(isDense: true, prefixIcon: const Icon(Icons.search), hintText: tr('Search by person, role or action…')), onChanged: (v) => setState(() => q = v.trim())),
            if (list.isEmpty) EmptyState('No changes recorded yet. Role and access changes from now on appear here.'),
            for (final r in list)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(
                        child: Text(tr(_auditLabel[r['action_type']] ?? '${r['action_type']}'.replaceAll('_', ' ')),
                            style: TextStyle(fontWeight: FontWeight.w600, color: '${r['action_type']}'.contains('removed') || '${r['action_type']}'.contains('deleted') ? AppColors.danger : null)),
                      ),
                      Text(_fmtDt('${r['created_at']}'), style: const TextStyle(fontSize: 10, color: AppColors.muted)),
                    ]),
                    if (r['target_user_id'] != null) Text('${tr('For')} ${names['${r['target_user_id']}'] ?? tr('Unknown user')}', style: const TextStyle(fontSize: 12)),
                    Text(_auditDetail(r), style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                    Text('${tr('By')} ${r['actor_user_id'] == null ? 'System / Super Admin' : names['${r['actor_user_id']}'] ?? 'Unknown'}', style: const TextStyle(fontSize: 11, color: AppColors.muted)),
                  ]),
                ),
              ),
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
const _erTabs = [['shop', 'Shop', ''], ['price-compare', 'Price Compare', 'price_compare'], ['purchase-tax', 'Purchase Tax', 'purchase_tax'], ['company-vault', 'Company Vault', 'company_vault']];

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
      pending = [for (final a in rows(r[3])) {...a, 'who': names['${a['requested_by']}'] ?? '${a['requested_by']}'.substring(0, 8)}];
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
      final patch = mod.isNotEmpty ? {'modules': {mod: m}} : {for (final k in EntryRules.shopDefaults.keys) k: rules[k]};
      await db.rpc('er_save_rules', params: {'_user': scope == 'default' ? null : scope, '_patch': patch});
      toast('Saved');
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

  Widget _sw(String label, bool v, ValueChanged<bool> on, {String? detail}) => SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(tr(label)),
        subtitle: detail == null ? null : Text(tr(detail), style: const TextStyle(fontSize: 12)),
        value: v,
        onChanged: on,
      );

  Widget _num(String label, dynamic v, ValueChanged<num?> on, {String? hint, String? suffix}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: TextFormField(
          key: ValueKey('$formKey/$tab/$label'),
          initialValue: v == null ? '' : num2(v).replaceAll(',', ''),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: tr(label), helperText: hint == null ? null : tr(hint), hintText: tr('No limit'), suffixText: suffix == null ? null : tr(suffix)),
          onChanged: (s) => on(s.trim().isEmpty ? null : (num.tryParse(s) ?? 0).clamp(0, 1e12)),
        ),
      );

  Widget _sec(String t, List<Widget> c) => Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(tr(t).toUpperCase(), style: const TextStyle(fontSize: 11, color: AppColors.muted, fontWeight: FontWeight.w600)), ...c])));

  @override
  Widget build(BuildContext context) {
    if (loading) return const Loading();
    final hasOverride = scope != 'default' && ruleRows.any((r) => r['user_id'] == scope);
    final types = (rules['types'] as Map);
    final picked = ((m['visible_categories'] as List?) ?? const []).map((e) => '$e').toList();
    return Scaffold(
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(children: [
            Expanded(child: FilledButton(onPressed: saving ? null : _save, child: Text(tr(saving ? 'Saving…' : scope == 'default' ? 'Save default rules' : 'Save rules for this user')))),
            if (hasOverride) ...[const SizedBox(width: 8), OutlinedButton(onPressed: _resetUser, child: Text(tr('Use default')))],
          ]),
        ),
      ),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Text(tr('Limits for staff. Admins are never limited. Empty number = no limit.'), style: const TextStyle(fontSize: 12, color: AppColors.muted)),
        if (pending.isNotEmpty)
          Card(
            color: AppColors.warning.withValues(alpha: .06),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${tr('Waiting for your approval')} (${pending.length})', style: const TextStyle(fontWeight: FontWeight.w700)),
                for (final a in pending)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('${a['who']} · ${a['action']} ${a['entry_type'] == 'suppliers' ? 'supplier' : '${a['entry_type'] ?? ''}'.replaceAll('_', ' ')}${a['amount'] != null ? ' · ${sar(a['amount'])}' : ''}'),
                    subtitle: '${a['reason'] ?? ''}'.isEmpty ? null : Text('${a['reason']}'),
                    trailing: Wrap(children: [
                      IconButton(color: AppColors.success, icon: const Icon(Icons.check_circle_outline), onPressed: () => _decide('${a['id']}', true)),
                      IconButton(color: AppColors.danger, icon: const Icon(Icons.cancel_outlined), onPressed: () => _decide('${a['id']}', false)),
                    ]),
                  ),
              ]),
            ),
          ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: tab,
          decoration: InputDecoration(labelText: tr('Page')),
          items: [for (final t in _erTabs) DropdownMenuItem(value: t[0], child: Text(tr(t[1])))],
          onChanged: (v) async {
            setState(() { tab = v ?? 'shop'; scope = 'default'; loading = true; });
            await _load();
          },
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          key: ValueKey('scope/$tab'),
          isExpanded: true,
          initialValue: scope,
          decoration: InputDecoration(labelText: tr('Rules for')),
          items: [
            DropdownMenuItem(value: 'default', child: Text(tr('Everyone (default)'))),
            for (final u in users) DropdownMenuItem(value: '${u['id']}', child: Text('${u['full_name'] ?? u['email']}${ruleRows.any((r) => r['user_id'] == u['id']) ? ' ★' : ''}', overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => setState(() { scope = v ?? 'default'; _merge(); }),
        ),
        if (scope != 'default') Text(tr(hasOverride ? 'This user has their own rules (★).' : 'This user follows the default rules. Saving creates their own.'), style: const TextStyle(fontSize: 11, color: AppColors.muted)),
        const SizedBox(height: 8),
        if (tab == 'shop') ...[
          _sec('Entry types allowed', [
            for (final t in const [['sale', 'Sale'], ['purchase', 'Purchase'], ['expense', 'Expense'], ['withdraw', 'Withdraw']]) _sw(t[1], types[t[0]] != false, (v) => setState(() => types[t[0]] = v)),
          ]),
          _sec('Edit & delete', [
            _num('Can edit entries up to', rules['edit_days'], (v) => rules['edit_days'] = v, hint: "0 = only today's entries", suffix: 'days old'),
            _num('Can delete entries up to', rules['delete_days'], (v) => rules['delete_days'] = v, hint: "0 = only today's entries", suffix: 'days old'),
            _sw('Own entries only', rules['own_only'] == true, (v) => set('own_only', v), detail: 'Staff can change only entries they added'),
            _sw('Reason required to delete', rules['delete_reason'] == true, (v) => set('delete_reason', v)),
            _sw('Lock a date after daily closing', rules['lock_after_closing'] == true, (v) => set('lock_after_closing', v), detail: 'No add / edit / delete on a closed date'),
          ]),
          _sec('Limits', [
            _num('Max amount per entry', rules['max_amount'], (v) => rules['max_amount'] = v, hint: 'Above this, staff must ask for admin approval', suffix: 'SAR'),
            Row(children: [
              Expanded(child: _time('Work hours from (Saudi time)', 'work_from')),
              const SizedBox(width: 8),
              Expanded(child: _time('to', 'work_to')),
            ]),
            Text(tr('Entries are blocked outside these hours. Leave empty for any time.'), style: const TextStyle(fontSize: 12, color: AppColors.muted)),
          ]),
          _sec('What staff can see', [
            _sw('Cash balance', rules['view_cash'] != false, (v) => set('view_cash', v)),
            _sw('Reports', rules['can_view_reports'] != false, (v) => set('can_view_reports', v)),
            _sw('Export / download', rules['can_export'] != false, (v) => set('can_export', v), detail: 'PDF, Excel and share on the Shop page'),
            _num('Show only the last', rules['view_days'], (v) => rules['view_days'] = v, hint: 'Older entries are hidden from the shop page', suffix: 'days'),
          ]),
          _sec('App security', [
            _num('Auto sign-out after being idle', rules['idle_logout_min'], (v) => rules['idle_logout_min'] = v, suffix: 'minutes'),
            _sw('Ask for a PIN when the app opens', rules['require_pin'] == true, (v) => set('require_pin', v), detail: 'Each staff member sets their own PIN on their phone'),
          ]),
        ],
        if (tab == 'price-compare')
          _sec('What they can do', [
            _sw('Can add', m['can_add'] != false, (v) => setMod({'can_add': v}), detail: 'Products and price records. Off hides the Add buttons'),
            _sw('Can edit', m['can_edit'] != false, (v) => setMod({'can_edit': v}), detail: 'Off hides the Edit buttons'),
            _sw('Can delete', m['can_delete'] != false, (v) => setMod({'can_delete': v}), detail: 'Off hides the Delete buttons'),
            if (m['can_edit'] != false) _sw('Admin approval needed to edit', m['edit_needs_approval'] == true, (v) => setMod({'edit_needs_approval': v}), detail: 'Products and price records. Not changed until you approve'),
            if (m['can_delete'] != false) ...[
              _sw('Admin approval needed to delete', m['delete_needs_approval'] == true, (v) => setMod({'delete_needs_approval': v}), detail: 'Products and price records. Not deleted until you approve'),
              _sw('Reason required to delete', m['delete_reason'] == true, (v) => setMod({'delete_reason': v})),
            ],
          ]),
        if (tab == 'purchase-tax') ...[
          _sec('Edit & delete', [
            _num('Can edit entries up to', m['edit_days'], (v) => setModKey('edit_days', v), hint: "0 = only today's entries. Older ones need admin approval", suffix: 'days old'),
            _num('Can delete entries up to', m['delete_days'], (v) => setModKey('delete_days', v), hint: "0 = only today's entries. Older ones need admin approval", suffix: 'days old'),
            _num('Max amount per entry', m['max_amount'], (v) => setModKey('max_amount', v), hint: 'Above this, staff must ask for admin approval', suffix: 'SAR'),
          ]),
          _sec('Reports & export', [
            _sw('Cash Received entry', m['can_cash_in'] != false, (v) => setMod({'can_cash_in': v}), detail: 'Off = Purchase entries only. No cash needed in hand, and Cash Received / Cash Remaining are hidden in the summary'),
            _sw('Their entries need verification', m['needs_verify'] != false, (v) => setMod({'needs_verify': v}), detail: 'Off = their entries count as verified straight away, and they can still edit or delete their own'),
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
                _sw('Admin review needed', m['sup_needs_approval'] == true, (v) => setMod({'sup_needs_approval': v}), detail: 'Add / edit saves at once, but entries cannot be added to that supplier until you approve it on the Review page'),
            ],
          ]),
        ],
        if (tab == 'company-vault') ...[
          _sec('Which shops they can see', [
            DropdownButtonFormField<String>(
              key: ValueKey('vs/$formKey/$scope'),
              isExpanded: true,
              initialValue: m['shop_scope'] == 'own' ? 'own' : 'all',
              items: [DropdownMenuItem(value: 'all', child: Text(tr('All shops'))), DropdownMenuItem(value: 'own', child: Text(tr('Only their own shop')))],
              onChanged: (v) => setMod({'shop_scope': v ?? 'all'}),
            ),
            Text(tr('"Own shop" hides other shops\' papers and also stops adding, editing or deleting them. Papers with no shop are hidden too.'), style: const TextStyle(fontSize: 11, color: AppColors.muted)),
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
            Text(tr('Leave all unticked to show every type.'), style: const TextStyle(fontSize: 12, color: AppColors.muted)),
            for (final c in cats)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${c['name']}'),
                value: picked.contains('${c['id']}'),
                onChanged: (v) {
                  final next = v == true ? [...picked, '${c['id']}'] : picked.where((x) => x != '${c['id']}').toList();
                  setMod({'visible_categories': next.isEmpty ? null : next});
                },
              ),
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
          final init = cur.contains(':') ? TimeOfDay(hour: int.parse(cur.split(':')[0]), minute: int.parse(cur.split(':')[1])) : const TimeOfDay(hour: 8, minute: 0);
          final t = await showTimePicker(context: context, initialTime: init);
          if (t != null) set(key, '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}');
        },
        onLongPress: () => set(key, null),
        child: Text('${tr(label)}: ${rules[key] ?? '—'}', overflow: TextOverflow.ellipsis),
      );
}

// ---------------- Login & Security ----------------
class LoginSecurityTab extends StatefulWidget {
  const LoginSecurityTab({super.key});
  @override
  State<LoginSecurityTab> createState() => _LoginSecurityTabState();
}

class _LoginSecurityTabState extends State<LoginSecurityTab> {
  final cur = TextEditingController(), pw = TextEditingController(), pw2 = TextEditingController();
  bool busy = false;

  Future<void> _change() async {
    if (pw.text.length < 6) return toast('At least 6 characters', error: true);
    if (pw.text != pw2.text) return toast('Passwords do not match', error: true);
    setState(() => busy = true);
    try {
      final me = AppSession.instance.user!;
      final res = await db.functions.invoke('flutter-login', body: {'identifier': me.email ?? AppSession.instance.profile?['username'] ?? '', 'password': cur.text});
      final ok = res.data is Map && (res.data as Map)['ok'] == true;
      if (!ok) {
        toast('Current password is wrong', error: true);
      } else {
        await db.auth.updateUser(UserAttributes(password: pw.text));
        toast('Password changed');
        cur.clear();
        pw.clear();
        pw2.clear();
      }
    } catch (e) {
      toastError(e);
    }
    safeSet(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(12), children: [
        SectionCard(
          title: 'Change my password',
          child: Column(children: [
            TextField(controller: cur, obscureText: true, autofillHints: const [AutofillHints.password], decoration: InputDecoration(labelText: tr('Current password'))),
            const SizedBox(height: 8),
            TextField(controller: pw, obscureText: true, autofillHints: const [AutofillHints.newPassword], decoration: InputDecoration(labelText: tr('New password'))),
            const SizedBox(height: 8),
            TextField(controller: pw2, obscureText: true, decoration: InputDecoration(labelText: tr('Repeat new password'))),
            const SizedBox(height: 10),
            SizedBox(width: double.infinity, child: FilledButton(onPressed: busy ? null : _change, child: Text(tr('Change password')))),
          ]),
        ),
        const SizedBox(height: 8),
        Card(
          child: ListTile(
            leading: const Icon(Icons.devices_other, color: AppColors.primary),
            title: Text(tr('Accounts, devices & sign-out')),
            subtitle: Text(tr('Last login, active devices, setting a password for staff and signing them out run on the server — open the web app.')),
            trailing: const Icon(Icons.open_in_new),
            onTap: () => launchUrl(Uri.parse('https://shriah.shop/rules-by-ahsan'), mode: LaunchMode.externalApplication),
          ),
        ),
      ]);
}
