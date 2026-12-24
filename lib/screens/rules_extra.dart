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

part 'rules_extra_entry_rules_tab.dart';
part 'rules_extra_view.dart';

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
