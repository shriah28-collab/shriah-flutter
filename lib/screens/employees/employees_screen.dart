// Port of routes/_app/employees.index.tsx + components/employee-profile.tsx, employee-form-dialog.tsx,
// employee-entry-dialog.tsx, employee-entry-detail-dialog.tsx, employee-login-account.tsx.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../ui/lucide.dart';
import '../../core/calc.dart';
import '../../core/export_kit.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/rules.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../ui/attachments.dart';
import '../../ui/share_card.dart';
import '../../ui/widgets.dart';
import '../pages.dart';
import '../shell.dart';
import 'wallet.dart';
import '../../core/log.dart';
import '../../ui/offline_bar.dart';

part 'employee_profile.dart';
part 'employee_wallet_tab.dart';

String employeeReference(String id) => 'EMP-${id.substring(0, 8).toUpperCase()}';
const _fnEmp = 'flutter-employee';

Future<List<Map<String, dynamic>>> _roleRows() async =>
    rows(await db.from('rba_user_roles').select('user_id, role_id, status, rba_roles(name, status)').eq('status', 'active'));

class EmployeesScreen extends StatefulWidget {
  const EmployeesScreen({super.key});
  @override
  State<EmployeesScreen> createState() => _EmployeesScreenState();
}

class _EmployeesScreenState extends State<EmployeesScreen> {
  final a = AppSession.instance.access!;
  String search = '', status = 'active', shop = 'all';
  int reload = 0;
  bool showFilters = false;
  String role = 'all';

  @override
  Widget build(BuildContext context) => AsyncBody<List<dynamic>>(
        key: ValueKey(reload),
        load: () => Future.wait<dynamic>([
          fetchEmployeeBalances(),
          db.from('shops').select('id,name').eq('is_deleted', false).order('name'),
          if (a.isAdmin) _roleRows() else Future.value(<Map<String, dynamic>>[]),
          if (a.isAdmin) db.from('profiles').select('id,username') else Future.value([]),
        ]),
        builder: (context, d, reloadFn) {
          final emps = d[0] as List<Map<String, dynamic>>;
          final shops = rows(d[1]);
          final roleRows = d[2] as List<Map<String, dynamic>>;
          final usernames = {for (final p in rows(d[3])) '${p['id']}': '${p['username'] ?? ''}'};
          List<String> rolesOf(String? uid) => [
                for (final r in roleRows)
                  if (r['user_id'] == uid && (r['rba_roles'] as Map?)?['status'] == 'active') '${(r['rba_roles'] as Map)['name']}',
              ];
          final q = search.trim().toLowerCase();
          final list = emps.where((e) {
            final active = e['status'] != 'inactive';
            if (status == 'active' && !active || status == 'inactive' && active) return false;
            if (status == 'no_role' && rolesOf(e['user_id']?.toString()).isNotEmpty) return false;
            if (shop != 'all' && e['shop_id'] != shop) return false;
            if (role != 'all' && !roleRows.any((r) => r['user_id'] == e['user_id'] && '${r['role_id']}' == role)) return false;
            if (q.isEmpty) return true;
            return [e['name'], e['id'], employeeReference('${e['id']}'), e['mobile'], e['iqama'], e['shop_name'], usernames['${e['user_id']}'], ...rolesOf(e['user_id']?.toString())]
                .any((v) => v != null && '$v'.toLowerCase().contains(q));
          }).toList();
          Widget sq(Widget child, {VoidCallback? onTap, Key? key, bool grad = false}) => InkWell(
                key: key,
                borderRadius: BorderRadius.circular(grad ? 999 : 12),
                onTap: onTap,
                child: Container(
                  height: 40,
                  constraints: const BoxConstraints(minWidth: 40),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    gradient: grad ? primaryGradient() : null,
                    color: grad ? null : AppColors.card,
                    shape: grad ? BoxShape.circle : BoxShape.rectangle,
                    borderRadius: grad ? null : BorderRadius.circular(12),
                    border: grad ? null : Border.all(color: AppColors.border),
                  ),
                  child: child,
                ),
              );
          return Scaffold(
            backgroundColor: Colors.transparent,
            body: ListView(padding: const EdgeInsets.fromLTRB(14, 8, 14, 90), children: [
              Row(children: [
                Expanded(
                  child: TextField(
                    decoration: InputDecoration(prefixIcon: const Icon(Lucide.search, size: 19), hintText: tr('Search employees…')),
                    onChanged: (v) => setState(() => search = v),
                  ),
                ),
                const SizedBox(width: 6),
                sq(Row(mainAxisSize: MainAxisSize.min, children: [Icon(Lucide.slidersHorizontal, size: 16, color: AppColors.foreground), const SizedBox(width: 4), Text(tr('Filter'), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500))]),
                    onTap: () => setState(() => showFilters = !showFilters)),
                const SizedBox(width: 6),
                if (a.isAdmin) ...[
                  sq(Icon(Lucide.wallet, size: 17, color: AppColors.foreground), key: const Key('emp-payroll'), onTap: () => goRoute(context, 'payroll')),
                  const SizedBox(width: 6),
                ],
                sq(const Icon(Lucide.plus, color: Colors.white, size: 20), key: const Key('emp-add'), grad: true, onTap: () async {
                  if (await openEmployeeForm(context)) setState(() => reload++);
                }),
              ]),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: PopupMenuButton<String>(
                  onSelected: (v) {
                    if (v == 'overview') _overview(emps, roleRows);
                    if (v == 'wallet') goRoute(context, 'my-expenses');
                    if (v == 'payroll') goRoute(context, 'payroll');
                    if (v == 'tracking') goRoute(context, 'live-tracking');
                    if (v == 'pdf') _exportBalances(emps);
                  },
                  itemBuilder: (c) => [
                    PopupMenuItem(value: 'overview', child: Text(tr('Employee Overview'))),
                    PopupMenuItem(value: 'pdf', child: Text(tr('Export PDF'))),
                    PopupMenuItem(value: 'wallet', child: Text(tr('Employee Wallet'))),
                    if (a.isAdmin) PopupMenuItem(value: 'payroll', child: Text(tr('Payroll'))),
                    if (a.isAdmin) PopupMenuItem(value: 'tracking', child: Text(tr('Live Tracking'))),
                  ],
                  child: Container(width: 34, height: 34, decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.border)), child: Icon(Lucide.ellipsisVertical, size: 18, color: AppColors.foreground)),
                ),
              ),
              if (showFilters) ...[
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(icon: const Icon(Lucide.chevronDown, size: 16), 
                      initialValue: status,
                      isExpanded: true,
                      items: [
                        for (final o in [['active', 'Active Employees'], ['inactive', 'Inactive Employees'], ['all', 'All Employees'], if (a.isAdmin) ['no_role', 'No Role']])
                          DropdownMenuItem(value: o[0], child: Text(tr(o[1]))),
                      ],
                      onChanged: (v) => setState(() => status = v ?? 'active'),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: DropdownButtonFormField<String>(icon: const Icon(Lucide.chevronDown, size: 16), 
                      initialValue: shop,
                      isExpanded: true,
                      items: [DropdownMenuItem(value: 'all', child: Text(tr('All shops'))), for (final s in shops) DropdownMenuItem(value: '${s['id']}', child: Text('${s['name']}'))],
                      onChanged: (v) => setState(() => shop = v ?? 'all'),
                    ),
                  ),
                ]),
                if (a.isAdmin) ...[
                  const SizedBox(height: 6),
                  DropdownButtonFormField<String>(icon: const Icon(Lucide.chevronDown, size: 16), 
                    initialValue: role,
                    isExpanded: true,
                    items: [
                      DropdownMenuItem(value: 'all', child: Text(tr('Any role'))),
                      for (final r in {for (final x in roleRows) '${x['role_id']}': '${(x['rba_roles'] as Map?)?['name'] ?? ''}'}.entries) DropdownMenuItem(value: r.key, child: Text(r.value)),
                    ],
                    onChanged: (v) => setState(() => role = v ?? 'all'),
                  ),
                ],
              ],
              const SizedBox(height: 6),
              Text('${list.length} ${tr('employees')}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
              if (list.isEmpty) EmptyState(emps.isEmpty ? 'No employees yet' : 'No matching employees', icon: Lucide.users),
              for (final e in list)
                Panel(
                  key: Key('emp-${e['id']}'),
                  padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  onTap: () async {
                    await openPage(context, '${e['name']}', (c) => EmployeeProfile(employeeId: '${e['id']}'));
                    setState(() => reload++);
                  },
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${e['name']}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                        if (e['status'] == 'inactive') Text(tr('Inactive'), style: TextStyle(fontSize: 11, color: AppColors.muted)),
                      ]),
                    ),
                    Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Text(tr('Outstanding'), style: TextStyle(fontSize: 10.5, color: AppColors.muted)),
                      Money(toNum(e['balance']) > 0 ? e['balance'] : 0, size: 14),
                    ]),
                    PopupMenuButton<String>(
                      icon: Icon(Lucide.ellipsisVertical, size: 18, color: AppColors.muted),
                      onSelected: (v) async {
                        switch (v) {
                          case 'view':
                            await openPage(context, '${e['name']}', (c) => EmployeeProfile(employeeId: '${e['id']}'));
                          case 'wallet':
                            await openPage(context, '${e['name']}', (c) => EmployeeProfile(employeeId: '${e['id']}', initialTab: 1));
                          case 'edit':
                            await openEmployeeForm(context, employee: e);
                          case 'roles':
                            goRoute(context, 'rules-by-ahsan');
                            return;
                          case 'status':
                            await toggleEmployeeStatus(context, e, e['status'] == 'inactive');
                        }
                        if (mounted) setState(() => reload++);
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(value: 'view', child: Text(tr('View Details'))),
                        if (a.isAdmin) PopupMenuItem(value: 'edit', child: Text(tr('Edit Employee'))),
                        if (a.isAdmin && e['user_id'] != null) PopupMenuItem(value: 'roles', child: Text(tr('Manage Roles & Access'))),
                        PopupMenuItem(value: 'wallet', child: Text(tr('View Wallet'))),
                        if (a.isAdmin)
                          PopupMenuItem(value: 'status', child: Text(tr(e['status'] == 'inactive' ? 'Activate Employee' : 'Make Inactive'), style: TextStyle(color: e['status'] == 'inactive' ? null : AppColors.danger))),
                      ],
                    ),
                  ]),
                ),
            ]),
          );
        },
      );

  Future<void> _exportBalances(List<Map<String, dynamic>> emps) async {
    try {
      final l = [...emps]..sort((x, y) => '${x['name']}'.compareTo('${y['name']}'));
      double g = 0, r = 0;
      final body = [
        for (var i = 0; i < l.length; i++)
          () {
            final e = l[i];
            g += toNum(e['total_given']).toDouble();
            r += toNum(e['total_received']).toDouble();
            return ['${i + 1}', '${e['name']}', xMoney(e['total_received']), xMoney(e['total_given']), xMoney(toNum(e['total_given']) - toNum(e['total_received']))];
          }(),
      ];
      await sharePdf('Employee_Balance_${riyadhToday()}.pdf', [
        pdfHeader('Employee Balance Report'),
        if (l.isEmpty) ptext('No data available.', size: 12) else pdfTable(['#', 'Employee Name', 'Receivable', 'Money Given', 'Outstanding'], body, right: {2, 3, 4}, widths: {0: .5, 1: 3, 2: 1.4, 3: 1.4, 4: 1.4}),
        if (l.isNotEmpty) pdfSummary([['Total Employees', '${l.length}'], ['Total Receivable', xMoney(r)], ['Total Money Given', xMoney(g)], ['Total Outstanding', xMoney(g - r)]]),
      ], text: 'Employee Balance Report');
    } catch (e) {
      toastError(e);
    }
  }

  void _overview(List<Map<String, dynamic>> emps, List<Map<String, dynamic>> roleRows) {
    String preset = 'all';
    String from = '', to = '';
    showSheet(
      context,
      (c) => StatefulBuilder(
        builder: (c, set) {
          ({String? from, String? to})? range() {
            final d = DateTime.now();
            if (preset == 'this_month') return (from: ymd(DateTime(d.year, d.month, 1)), to: ymd(DateTime(d.year, d.month + 1, 0)));
            if (preset == 'last_month') return (from: ymd(DateTime(d.year, d.month - 1, 1)), to: ymd(DateTime(d.year, d.month, 0)));
            if (preset == 'custom' && (from.isNotEmpty || to.isNotEmpty)) return (from: from.isEmpty ? null : from, to: to.isEmpty ? null : to);
            return null;
          }

          final r = range();
          return ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
            Text(tr('Employee Overview'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              _count('Total Employees', emps.length),
              _count('Active Employees', emps.where((e) => e['status'] != 'inactive').length),
              _count('Inactive Employees', emps.where((e) => e['status'] == 'inactive').length),
            ]),
            FieldLabel('Period'),
            DropdownButtonFormField<String>(icon: const Icon(Lucide.chevronDown, size: 16), isExpanded: true, 
              initialValue: preset,
              items: [for (final o in [['all', 'All time'], ['this_month', 'This Month'], ['last_month', 'Last Month'], ['custom', 'Custom Date Range']]) DropdownMenuItem(value: o[0], child: Text(tr(o[1])))],
              onChanged: (v) => set(() => preset = v ?? 'all'),
            ),
            if (preset == 'custom')
              Row(children: [
                Expanded(child: OutlinedButton(onPressed: () async { final x = await pickDate(c, DateTime.now()); if (x != null) set(() => from = ymd(x)); }, child: Text(from.isEmpty ? tr('From') : from))),
                const SizedBox(width: 8),
                Expanded(child: OutlinedButton(onPressed: () async { final x = await pickDate(c, DateTime.now()); if (x != null) set(() => to = ymd(x)); }, child: Text(to.isEmpty ? tr('To') : to))),
              ]),
            const SizedBox(height: 8),
            FutureBuilder<({double g, double r})>(
              future: r == null
                  ? Future.value((
                      g: emps.fold<double>(0, (s, e) => s + toNum(e['total_given'])),
                      r: emps.fold<double>(0, (s, e) => s + toNum(e['total_received'])),
                    ))
                  : () async {
                      var qq = db.from('employee_entries').select('entry_type,amount').eq('is_deleted', false);
                      if (r.from != null) qq = qq.gte('txn_date', r.from!);
                      if (r.to != null) qq = qq.lte('txn_date', r.to!);
                      double g = 0, rr = 0;
                      for (final e in rows(await qq)) {
                        if (e['entry_type'] == 'given') {
                          g += toNum(e['amount']);
                        } else {
                          rr += toNum(e['amount']);
                        }
                      }
                      return (g: g, r: rr);
                    }(),
              builder: (c, s) => Row(children: [
                Expanded(child: StatTile('Total Given', s.data?.g ?? 0, color: AppColors.danger)),
                const SizedBox(width: 6),
                Expanded(child: StatTile('Total Received', s.data?.r ?? 0, color: AppColors.success)),
                const SizedBox(width: 6),
                Expanded(child: StatTile('Outstanding', sumEmployeeOutstanding(emps))),
              ]),
            ),
            if (r != null) Text(tr('Given and Received follow the selected period. Outstanding is always the current balance.'), style: TextStyle(fontSize: 11, color: AppColors.muted)),
          ]);
        },
      ),
    );
  }

  Widget _count(String l, int v) => Container(
        width: 150,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(tr(l), style: TextStyle(fontSize: 11, color: AppColors.muted)), Text('$v', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700))]),
      );
}

// ---------------- profile ----------------
class EmployeeProfile extends StatefulWidget {
  final String employeeId;
  final int initialTab;
  const EmployeeProfile({super.key, required this.employeeId, this.initialTab = 0});
  @override
  State<EmployeeProfile> createState() => _EmployeeProfileState();
}
