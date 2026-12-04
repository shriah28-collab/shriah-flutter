// Port of routes/_app/employees.index.tsx + components/employee-profile.tsx, employee-form-dialog.tsx,
// employee-entry-dialog.tsx, employee-entry-detail-dialog.tsx, employee-login-account.tsx.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
                    decoration: InputDecoration(prefixIcon: const Icon(Icons.search, size: 19), hintText: tr('Search employees…')),
                    onChanged: (v) => setState(() => search = v),
                  ),
                ),
                const SizedBox(width: 6),
                sq(Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.tune, size: 16, color: AppColors.foreground), const SizedBox(width: 4), Text(tr('Filter'), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500))]),
                    onTap: () => setState(() => showFilters = !showFilters)),
                const SizedBox(width: 6),
                if (a.isAdmin) ...[
                  sq(Icon(Icons.account_balance_wallet_outlined, size: 17, color: AppColors.foreground), key: const Key('emp-payroll'), onTap: () => goRoute(context, 'payroll')),
                  const SizedBox(width: 6),
                ],
                sq(const Icon(Icons.add, color: Colors.white, size: 20), key: const Key('emp-add'), grad: true, onTap: () async {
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
                  child: Container(width: 34, height: 34, decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.border)), child: Icon(Icons.more_vert, size: 18, color: AppColors.foreground)),
                ),
              ),
              if (showFilters) ...[
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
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
                    child: DropdownButtonFormField<String>(
                      initialValue: shop,
                      isExpanded: true,
                      items: [DropdownMenuItem(value: 'all', child: Text(tr('All shops'))), for (final s in shops) DropdownMenuItem(value: '${s['id']}', child: Text('${s['name']}'))],
                      onChanged: (v) => setState(() => shop = v ?? 'all'),
                    ),
                  ),
                ]),
                if (a.isAdmin) ...[
                  const SizedBox(height: 6),
                  DropdownButtonFormField<String>(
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
              if (list.isEmpty) EmptyState(emps.isEmpty ? 'No employees yet' : 'No matching employees', icon: Icons.people_outline),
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
                      icon: Icon(Icons.more_vert, size: 18, color: AppColors.muted),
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
            DropdownButtonFormField<String>(isExpanded: true, 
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

class _EmployeeProfileState extends State<EmployeeProfile> {
  final a = AppSession.instance.access!;
  int reload = 0;
  String typeF = 'all', dateF = 'all', from = '', to = '';

  Future<List<dynamic>> _load() => Future.wait<dynamic>([
        db.from('employees').select().eq('id', widget.employeeId).maybeSingle(),
        db.from('employee_entries').select('id, employee_id, entry_type, amount, txn_date, notes, attachment_url, created_at, created_by')
            .eq('employee_id', widget.employeeId).eq('is_deleted', false).order('txn_date', ascending: false).order('created_at', ascending: false),
      ]);

  @override
  Widget build(BuildContext context) => AsyncBody<List<dynamic>>(
        key: ValueKey(reload),
        load: _load,
        builder: (context, d, _) {
          final emp = d[0] as Map<String, dynamic>?;
          if (emp == null) return EmptyState('Employee not found');
          final entries = rows(d[1]);
          double given = 0, received = 0;
          for (final e in entries) {
            if (e['entry_type'] == 'given') {
              given += toNum(e['amount']);
            } else {
              received += toNum(e['amount']);
            }
          }
          final month = riyadhMonth();
          final now = DateTime.now();
          final pm = DateTime(now.year, now.month - 1, 1);
          final pmKey = '${pm.year}-${pm.month.toString().padLeft(2, '0')}';
          final visible = entries.where((e) {
            if (typeF != 'all' && e['entry_type'] != typeF) return false;
            final dt = '${e['txn_date']}'.substring(0, 10);
            if (dateF == 'custom' && ((from.isNotEmpty && dt.compareTo(from) < 0) || (to.isNotEmpty && dt.compareTo(to) > 0))) return false;
            if (dateF == 'month' && !dt.startsWith(month)) return false;
            if (dateF == 'prev_month' && !dt.startsWith(pmKey)) return false;
            return true;
          }).toList();
          return DefaultTabController(
            length: 2,
            initialIndex: widget.initialTab,
            child: Scaffold(
              backgroundColor: Colors.transparent,
              body: Column(children: [
                Row(children: [
                  const SizedBox(width: 12),
                  Expanded(child: Text('${emp['name']}${emp['status'] == 'inactive' ? ' (${tr('Inactive')})' : ''}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
                  IconButton(tooltip: tr('Share statement'), icon: const Icon(Icons.share), onPressed: () => _shareStatement(emp, entries, given, received)),
                  PopupMenuButton<String>(
                    onSelected: (v) => _menu(v, emp, entries),
                    itemBuilder: (c) => [
                      PopupMenuItem(value: 'info', child: Text(tr('Employee Info'))),
                      if (a.isAdmin) PopupMenuItem(value: 'edit', child: Text(tr('Edit Employee'))),
                      if (a.isAdmin && emp['user_id'] != null) PopupMenuItem(value: 'roles', child: Text(tr('Manage Roles & Access'))),
                      PopupMenuItem(value: 'docs', child: Text(tr('Documents'))),
                      if (a.isAdmin) PopupMenuItem(value: 'activity', child: Text(tr('Activity Log'))),
                      if (a.isAdmin) PopupMenuItem(value: 'status', child: Text(tr(emp['status'] == 'inactive' ? 'Activate Employee' : 'Make Inactive'))),
                      if (a.isAdmin) PopupMenuItem(value: 'remove', child: Text(tr('Remove Employee'), style: const TextStyle(color: AppColors.danger))),
                    ],
                  ),
                ]),
                TabBar(tabs: [Tab(text: tr('Transactions')), Tab(text: tr('Employee Wallet'))]),
                Expanded(
                  child: TabBarView(children: [
                    ListView(padding: const EdgeInsets.all(12), children: [
                      Row(children: [
                        Expanded(child: StatTile('Given', given, color: AppColors.danger)),
                        const SizedBox(width: 6),
                        Expanded(child: StatTile('Received', received, color: AppColors.success)),
                        const SizedBox(width: 6),
                        Expanded(child: StatTile('Outstanding', given - received)),
                      ]),
                      const SizedBox(height: 8),
                      Row(children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: dateF,
                            isExpanded: true,
                            items: [for (final o in [['all', 'All Dates'], ['month', 'This Month'], ['prev_month', 'Previous Month'], ['custom', 'Custom Date Range']]) DropdownMenuItem(value: o[0], child: Text(tr(o[1])))],
                            onChanged: (v) => setState(() => dateF = v ?? 'all'),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: typeF,
                            isExpanded: true,
                            items: [for (final o in [['all', 'All Transactions'], ['given', 'Money Given'], ['received', 'Money Received']]) DropdownMenuItem(value: o[0], child: Text(tr(o[1])))],
                            onChanged: (v) => setState(() => typeF = v ?? 'all'),
                          ),
                        ),
                      ]),
                      if (dateF == 'custom')
                        Row(children: [
                          Expanded(child: OutlinedButton(onPressed: () async { final x = await pickDate(context, DateTime.now()); if (x != null) setState(() => from = ymd(x)); }, child: Text(from.isEmpty ? tr('From') : from))),
                          const SizedBox(width: 8),
                          Expanded(child: OutlinedButton(onPressed: () async { final x = await pickDate(context, DateTime.now()); if (x != null) setState(() => to = ymd(x)); }, child: Text(to.isEmpty ? tr('To') : to))),
                        ]),
                      const SizedBox(height: 6),
                      FilledButton.icon(
                        key: const Key('emp-entry-add'),
                        onPressed: () async {
                          if (await openEmployeeEntry(context, widget.employeeId, type: typeF == 'received' ? 'received' : 'given')) setState(() => reload++);
                        },
                        icon: const Icon(Icons.add),
                        label: Text(tr('Add')),
                      ),
                      const SizedBox(height: 6),
                      if (visible.isEmpty) Padding(padding: const EdgeInsets.all(20), child: Text(tr('No matching transactions.'), textAlign: TextAlign.center)),
                      for (final e in visible)
                        Card(
                          margin: const EdgeInsets.only(bottom: 6),
                          child: ListTile(
                            onTap: () => _entryDetail(emp, e),
                            title: Row(children: [
                              Text(tr(e['entry_type'] == 'given' ? 'Money Given' : 'Money Received'), style: const TextStyle(fontWeight: FontWeight.w600)),
                              if (e['attachment_url'] != null) const Icon(Icons.attach_file, size: 14),
                            ]),
                            subtitle: Text('${fmtDateTime(e['created_at'] ?? e['txn_date'])}\n${or(e['notes'], 'Ref ${'${e['id']}'.substring(0, 8).toUpperCase()}')}', maxLines: 2),
                            trailing: Text('${e['entry_type'] == 'given' ? '−' : '+'}${sar(e['amount'])}',
                                style: TextStyle(fontWeight: FontWeight.w700, color: e['entry_type'] == 'given' ? AppColors.danger : AppColors.success)),
                          ),
                        ),
                    ]),
                    _EmployeeWalletTab(employeeId: widget.employeeId),
                  ]),
                ),
              ]),
            ),
          );
        },
      );

  void _entryDetail(Map emp, Map<String, dynamic> e) {
    final given = e['entry_type'] == 'given';
    showSheet(
      context,
      (c) => FutureBuilder<Map<String, String>>(
        future: profileNames(),
        builder: (c, names) => ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
          Text(tr(given ? 'Money Given' : 'Money Received'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          KV('Employee', '${emp['name']}'),
          KV('Amount', sar(e['amount']), bold: true, color: given ? AppColors.danger : AppColors.success),
          KV('Date', '${e['txn_date']}'),
          KV('Entered by', names.data?['${e['created_by']}'] ?? '—'),
          if ('${e['notes'] ?? ''}'.isNotEmpty) KV('Notes', '${e['notes']}'),
          AttachmentView(e['attachment_url']?.toString()),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: OutlinedButton.icon(onPressed: () => showEditHistory(context, 'employee_entries', '${e['id']}'), icon: const Icon(Icons.history), label: Text(tr('History')))),
            if (a.isAdmin) ...[
              const SizedBox(width: 6),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () async {
                    Navigator.pop(c);
                    if (await openEmployeeEntry(context, widget.employeeId, entry: e)) setState(() => reload++);
                  },
                  icon: const Icon(Icons.edit),
                  label: Text(tr('Edit')),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
                  onPressed: () async {
                    if (!await confirm(c, 'Delete this entry?', danger: true, ok: 'Delete')) return;
                    try {
                      await softDelete('employee_entries', '${e['id']}');
                      toast('Entry deleted');
                      if (c.mounted) Navigator.pop(c);
                      setState(() => reload++);
                    } catch (err) {
                      toastError(err);
                    }
                  },
                  icon: const Icon(Icons.delete_outline),
                  label: Text(tr('Delete')),
                ),
              ),
            ],
          ]),
          const SizedBox(height: 8),
          FilledButton.icon(
            icon: const Icon(Icons.share),
            label: Text(tr('Share as Image')),
            onPressed: () => shareCardImage(
              context,
              ShareCardData(
                subtitle: '${emp['name']}${emp['shop_name'] != null ? ' • ${emp['shop_name']}' : ''}',
                amount: sar(e['amount']),
                amountLabel: given ? 'Money Given' : 'Money Received',
                date: fmtDate(e['txn_date']),
                badge: given ? 'Money Given' : 'Money Received',
                accent: given ? const Color(0xFFDC2626) : const Color(0xFF059669),
                rows: [ShareRow('Employee', '${emp['name']}'), ShareRow('Date', '${e['txn_date']}')],
                notes: e['notes']?.toString(),
                footerNote: 'Employee Entry By ShRiAh Group',
                caption: 'Employee Entry By ShRiAh Group',
              ),
            ),
          ),
        ]),
      ),
    );
  }

  void _shareStatement(Map emp, List<Map<String, dynamic>> entries, double given, double received) {
    showSheet(context, (c) => Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.image_outlined), title: Text(tr('Share as Image')), onTap: () { Navigator.pop(c); _shareStatementImage(emp, entries, given, received); }),
          ListTile(
            leading: const Icon(Icons.picture_as_pdf_outlined),
            title: Text(tr('Statement PDF')),
            onTap: () {
              Navigator.pop(c);
              final asc = [...entries]..sort((a, b) => '${a['txn_date']}${a['created_at'] ?? ''}'.compareTo('${b['txn_date']}${b['created_at'] ?? ''}'));
              double run = 0;
              sharePdf('Employee_Statement_${'${emp['name']}'.replaceAll(RegExp(r'[^\w-]+'), '_')}.pdf', [
                pdfHeader('Employee Statement', subtitle: '${emp['name']} · ${employeeReference('${emp['id']}')}'),
                pdfTable(['Date', 'Type', 'Notes', 'Given', 'Received', 'Balance'], [
                  for (final e in asc)
                    () {
                      final g = e['entry_type'] == 'given';
                      run += g ? toNum(e['amount']).toDouble() : -toNum(e['amount']).toDouble();
                      return ['${e['txn_date']}', g ? 'Money Given' : 'Money Received', '${e['notes'] ?? ''}', g ? xMoney(e['amount']) : '', g ? '' : xMoney(e['amount']), xMoney(run)];
                    }(),
                ], right: {3, 4, 5}, widths: {0: 1.2, 1: 1.4, 2: 2.6, 3: 1.1, 4: 1.1, 5: 1.2}),
                pdfSummary([['Total Given', xMoney(given)], ['Total Received', xMoney(received)], ['Outstanding', xMoney(given - received)]]),
              ], text: '${emp['name']} — Statement').catchError((e) => toastError(e));
              toast('Making PDF…');
            },
          ),
        ]));
  }

  void _shareStatementImage(Map emp, List<Map<String, dynamic>> entries, double given, double received) {
    shareCardImage(
      context,
      ShareCardData(
        subtitle: '${emp['name']} · ${employeeReference('${emp['id']}')}',
        subtitleSecondary: 'Employee Statement',
        amount: sar(given - received),
        amountLabel: 'Outstanding',
        date: fmtDate(riyadhToday()),
        badge: 'Statement',
        rows: [
          ShareRow('Total Given', sar(given)),
          ShareRow('Total Received', sar(received)),
          for (final e in entries.take(10)) ShareRow('${e['txn_date']} · ${e['entry_type'] == 'given' ? 'Given' : 'Received'}', sar(e['amount'])),
        ],
        footerNote: 'Employee Statement By ShRiAh Group',
        caption: '${emp['name']} — Statement',
      ),
    );
  }

  Future<void> _menu(String v, Map<String, dynamic> emp, List<Map<String, dynamic>> entries) async {
    switch (v) {
      case 'info':
        await _info(emp);
      case 'edit':
        if (await openEmployeeForm(context, employee: emp)) setState(() => reload++);
      case 'roles':
        goRoute(context, 'rules-by-ahsan');
      case 'docs':
        showSheet(context, (c) => ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
              Text(tr('Documents'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              if (emp['attachment_url'] != null) AttachmentView('${emp['attachment_url']}'),
              for (final e in entries.where((e) => e['attachment_url'] != null)) ...[
                Text('${tr(e['entry_type'] == 'given' ? 'Money Given attachment' : 'Money Received attachment')} · ${e['txn_date']}'),
                AttachmentView('${e['attachment_url']}'),
              ],
              if (emp['attachment_url'] == null && !entries.any((e) => e['attachment_url'] != null)) Text(tr('No attachments yet.')),
            ]));
      case 'activity':
        await showEditHistory(context, 'employee_login', '${emp['id']}');
      case 'status':
        await toggleEmployeeStatus(context, emp, emp['status'] == 'inactive');
        setState(() => reload++);
      case 'remove':
        if (!await confirm(context, 'Remove this employee?', danger: true, ok: 'Remove')) return;
        try {
          await softDelete('employees', '${emp['id']}');
          toast('Employee removed');
          if (mounted) Navigator.pop(context);
        } catch (e) {
          toastError(e);
        }
    }
  }

  Future<void> _info(Map<String, dynamic> emp) async {
    Map? login;
    if (a.isAdmin && emp['user_id'] != null) {
      try {
        login = await callServer(_fnEmp, 'getEmployeeLogin', {'user_id': emp['user_id']}) as Map?;
      } catch (e, st) {
        logError('employees_screen:634', e, st);
      }
    }
    if (!mounted) return;
    await showSheet(
      context,
      (c) => ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
        Text(tr('Employee Info'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        KV('Name', '${emp['name']}'),
        KV('Employee ID', employeeReference('${emp['id']}')),
        KV('Phone', '${emp['mobile'] ?? '—'}'),
        KV('Username', '${login?['username'] ?? '—'}'),
        KV('Status', tr(emp['status'] == 'inactive' ? 'Inactive' : 'Active')),
        KV('Monthly salary', sar(emp['monthly_salary'])),
        KV('Joined', fmtDate(emp['created_at'])),
        KV('Shop', '${emp['shop_name'] ?? '—'}'),
        KV('Iqama', '${emp['iqama'] ?? '—'}'),
        if ('${emp['notes'] ?? ''}'.isNotEmpty) KV('Notes', '${emp['notes']}'),
        const Divider(),
        if (emp['user_id'] == null) Text(tr('App login not enabled')),
        if (emp['user_id'] != null && !a.isAdmin) Text(tr('Login account linked')),
        if (emp['user_id'] != null && a.isAdmin && login != null) ...[
          Text(tr('Login account'), style: const TextStyle(fontWeight: FontWeight.w600)),
          KV('Login', tr(login['disabled'] == true ? 'Disabled' : 'Enabled')),
          if (login['last_sign_in_at'] != null) KV('Last sign in', fmtDateTime(login['last_sign_in_at'])),
          Wrap(spacing: 6, runSpacing: 6, children: [
            OutlinedButton(
              onPressed: () async {
                final pw = await promptText(c, 'New password', hint: 'At least 6 characters');
                if (pw == null) return;
                try {
                  await callServer(_fnEmp, 'resetEmployeePassword', {'employee_id': emp['id'], 'password': pw});
                  toast('Password updated');
                } catch (e) {
                  toastError(e);
                }
              },
              child: Text(tr('Reset Password')),
            ),
            OutlinedButton(
              onPressed: () async {
                final u = await promptText(c, 'New username', initial: '${login?['username'] ?? ''}');
                if (u == null) return;
                try {
                  await callServer(_fnEmp, 'changeEmployeeUsername', {'employee_id': emp['id'], 'username': u});
                  toast('Username changed');
                  if (c.mounted) Navigator.pop(c);
                } catch (e) {
                  toastError(e);
                }
              },
              child: Text(tr('Change username')),
            ),
            OutlinedButton(
              onPressed: () async {
                final dis = login?['disabled'] != true;
                try {
                  await callServer(_fnEmp, 'setEmployeeLoginDisabled', {'employee_id': emp['id'], 'disabled': dis});
                  toast(dis ? 'Login disabled' : 'Login enabled');
                  if (c.mounted) Navigator.pop(c);
                } catch (e) {
                  toastError(e);
                }
              },
              child: Text(tr(login['disabled'] == true ? 'Enable login' : 'Disable login')),
            ),
            OutlinedButton(
              onPressed: () async {
                if (!await confirm(c, 'Unlink this login?')) return;
                try {
                  await callServer(_fnEmp, 'linkEmployeeLogin', {'employee_id': emp['id'], 'user_id': null});
                  toast('Login unlinked');
                  if (c.mounted) Navigator.pop(c);
                  setState(() => reload++);
                } catch (e) {
                  toastError(e);
                }
              },
              child: Text(tr('Unlink')),
            ),
          ]),
        ],
      ]),
    );
  }
}

Future<void> toggleEmployeeStatus(BuildContext context, Map emp, bool active) async {
  final ok = await confirm(
    context,
    active ? 'Activate employee?' : 'Make employee inactive?',
    message: active
        ? 'Activate ${emp['name']}? They can sign in again with their existing account.'
        : 'Make ${emp['name']} inactive?\n\nThis employee will no longer be able to log in, but all Employee data, Wallet history and assigned Roles will be preserved.',
    ok: active ? 'Activate' : 'Make Inactive',
    danger: !active,
  );
  if (!ok) return;
  try {
    await callServer(_fnEmp, 'setEmployeeStatus', {'employee_id': emp['id'], 'active': active});
    toast(active ? 'Employee activated' : 'Employee made inactive');
  } catch (e) {
    toastError(e);
  }
}

class _EmployeeWalletTab extends StatelessWidget {
  final String employeeId;
  const _EmployeeWalletTab({required this.employeeId});
  @override
  Widget build(BuildContext context) => AsyncBody<List<Map<String, dynamic>>>(
        load: () async => rows(await db.from('employee_expenses').select(walletCols).eq('employee_id', employeeId).eq('is_deleted', false).order('txn_date', ascending: false)),
        builder: (context, list, reload) {
          final t = computeWalletTotals(list);
          final admin = AppSession.instance.access!.isAdmin;
          return ListView(padding: const EdgeInsets.all(12), children: [
            Row(children: [
              Expanded(child: StatTile('Deposit', t.deposit, color: AppColors.success)),
              const SizedBox(width: 6),
              Expanded(child: StatTile('Expense', t.expense, color: AppColors.danger)),
              const SizedBox(width: 6),
              Expanded(child: StatTile('Balance', t.balance)),
            ]),
            const SizedBox(height: 8),
            if (admin)
              OutlinedButton.icon(
                onPressed: () async {
                  if (await openWalletEntry(context, employeeId)) reload();
                },
                icon: const Icon(Icons.add),
                label: Text(tr('Add wallet entry')),
              ),
            if (list.isEmpty) EmptyState('No wallet entries yet.'),
            for (final r in list)
              walletRow(
                context,
                r,
                trailing: admin && r['kind'] == 'deposit' && r['status'] == 'pending'
                    ? IconButton(
                        icon: const Icon(Icons.verified_outlined, color: AppColors.success),
                        onPressed: () async {
                          try {
                            await db.from('employee_expenses').update({'status': 'verified', 'verified_by': AppSession.instance.user!.id, 'verified_at': DateTime.now().toUtc().toIso8601String()}).eq('id', r['id']);
                            toast('Deposit verified');
                            reload();
                          } catch (e) {
                            toastError(e);
                          }
                        },
                      )
                    : null,
              ),
          ]);
        },
      );
}

// ---------------- entry form ----------------
Future<bool> openEmployeeEntry(BuildContext context, String employeeId, {String type = 'given', Map<String, dynamic>? entry}) async =>
    await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => _EntryForm(employeeId, type, entry))) == true;

class _EntryForm extends StatefulWidget {
  final String employeeId, type;
  final Map<String, dynamic>? entry;
  const _EntryForm(this.employeeId, this.type, this.entry);
  @override
  State<_EntryForm> createState() => _EntryFormState();
}

class _EntryFormState extends State<_EntryForm> {
  late String type = widget.entry?['entry_type']?.toString() ?? widget.type;
  late final amount = TextEditingController(text: widget.entry == null ? '' : '${widget.entry!['amount']}');
  late final notes = TextEditingController(text: '${widget.entry?['notes'] ?? ''}');
  late String date = widget.entry?['txn_date']?.toString() ?? WorkingDate.instance.date;
  late String? keepUrl = widget.entry?['attachment_url']?.toString();
  PickedFile? file;
  bool busy = false;

  Future<void> _save() async {
    final amt = double.tryParse(amount.text) ?? 0;
    if (amt <= 0) return toast('Enter a valid amount', error: true);
    setState(() => busy = true);
    try {
      var url = keepUrl;
      if (file != null) url = await uploadAttachment(file!, 'employees/entries');
      final payload = {'employee_id': widget.employeeId, 'entry_type': type, 'amount': amt, 'txn_date': date, 'notes': notes.text.trim().isEmpty ? null : notes.text.trim(), 'attachment_url': url};
      if (widget.entry != null) {
        await db.from('employee_entries').update(payload).eq('id', widget.entry!['id']);
      } else {
        await db.from('employee_entries').insert({...payload, 'created_by': AppSession.instance.user!.id});
      }
      toast(widget.entry != null ? 'Entry updated' : 'Entry saved');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      toastError(e);
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr(widget.entry != null ? 'Edit entry' : 'New entry'))),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          SegmentedButton<String>(
            segments: [ButtonSegment(value: 'given', label: Text(tr('Money Given'))), ButtonSegment(value: 'received', label: Text(tr('Money Received')))],
            selected: {type},
            onSelectionChanged: (v) => setState(() => type = v.first),
          ),
          FieldLabel('Amount'),
          TextField(
            key: const Key('ee-amount'),
            controller: amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
            decoration: const InputDecoration(prefixText: 'SAR  '),
          ),
          FieldLabel('Date'),
          OutlinedButton(onPressed: () async { final x = await pickDate(context, DateTime.parse(date)); if (x != null) setState(() => date = ymd(x)); }, child: Text(fmtDate(date))),
          FieldLabel('Notes'),
          TextField(controller: notes, minLines: 2, maxLines: 4),
          FieldLabel('Attachment (image / PDF)'),
          OutlinedButton.icon(
            icon: const Icon(Icons.attach_file),
            label: Text(file?.name ?? (keepUrl != null ? tr('Change file') : tr('Choose file'))),
            onPressed: () async {
              final f = await pickAttachment(context);
              if (f != null) setState(() => file = f);
            },
          ),
        ]),
        bottomNavigationBar: SafeArea(child: Padding(padding: const EdgeInsets.all(12), child: FilledButton(key: const Key('ee-save'), onPressed: busy ? null : _save, child: Text(tr(busy ? 'Saving…' : 'Save'))))),
      );
}

// ---------------- employee form ----------------
Future<bool> openEmployeeForm(BuildContext context, {Map<String, dynamic>? employee}) async =>
    await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => _EmployeeForm(employee))) == true;

class _EmployeeForm extends StatefulWidget {
  final Map<String, dynamic>? employee;
  const _EmployeeForm(this.employee);
  @override
  State<_EmployeeForm> createState() => _EmployeeFormState();
}

class _EmployeeFormState extends State<_EmployeeForm> {
  Map<String, dynamic>? get emp => widget.employee;
  late final name = TextEditingController(text: '${emp?['name'] ?? ''}');
  late final mobile = TextEditingController(text: '${emp?['mobile'] ?? ''}');
  late final iqama = TextEditingController(text: '${emp?['iqama'] ?? ''}');
  late final notes = TextEditingController(text: '${emp?['notes'] ?? ''}');
  late final salary = TextEditingController(text: emp?['monthly_salary'] != null ? '${emp!['monthly_salary']}' : '');
  late String shopId = '${emp?['shop_id'] ?? ''}';
  late bool active = (emp?['status'] ?? 'active') != 'inactive';
  late bool allowLogin = emp?['user_id'] != null;
  String loginMode = 'create';
  final username = TextEditingController(), pw = TextEditingController();
  String linkUserId = '';
  final Map<String, ({String scope, Set<String> shops})> pendingRoles = {};
  List<Map<String, dynamic>> shops = [], roles = [], unlinked = [];
  late String? keepUrl = emp?['attachment_url']?.toString();
  PickedFile? file;
  bool busy = false;

  bool get admin => AppSession.instance.access!.isAdmin;

  @override
  void initState() {
    super.initState();
    db.from('shops').select('id, name').eq('is_deleted', false).neq('status', 'archived').order('name').then((s) => safeSet(() => shops = rows(s)));
    if (admin) {
      db.from('rba_roles').select('id, name, status').eq('status', 'active').order('name').then((r) => safeSet(() => roles = rows(r)));
    }
  }

  Future<void> _loadUnlinked() async {
    try {
      final r = await callServer(_fnEmp, 'listUnlinkedLogins') as Map;
      setState(() => unlinked = rows(r['users']));
    } catch (e) {
      toastError(e);
    }
  }

  Future<void> _save() async {
    if (name.text.trim().isEmpty) return toast('Name is required', error: true);
    final existing = emp?['user_id'];
    final wantsCreate = allowLogin && existing == null && loginMode == 'create';
    final wantsLink = allowLogin && existing == null && loginMode == 'link';
    final u = username.text.trim().toLowerCase();
    if (wantsCreate) {
      if (!RegExp(r'^[a-z0-9._-]{2,60}$').hasMatch(u)) return toast('Username: 2–60 letters, numbers, dot, dash or underscore', error: true);
      if (pw.text.length < 6) return toast('Password must be at least 6 characters', error: true);
    }
    if (wantsLink && linkUserId.isEmpty) return toast('Select a login user to link', error: true);
    setState(() => busy = true);
    try {
      if (wantsCreate) {
        final r = await callServer(_fnEmp, 'checkLoginUsername', {'username': u}) as Map;
        if (r['available'] != true) throw Exception('This username is already taken');
      }
      var url = keepUrl;
      if (file != null) url = await uploadAttachment(file!, 'employees');
      final shop = shops.where((s) => s['id'] == shopId).firstOrNull;
      final payload = {
        'name': name.text.trim(), 'shop_id': shopId.isEmpty ? null : shopId, 'shop_name': shop?['name'],
        'mobile': mobile.text.trim().isEmpty ? null : mobile.text.trim(), 'iqama': iqama.text.trim().isEmpty ? null : iqama.text.trim(),
        'notes': notes.text.trim().isEmpty ? null : notes.text.trim(), 'monthly_salary': double.tryParse(salary.text) ?? 0, 'attachment_url': url,
      };
      var empId = '${emp?['id'] ?? ''}';
      if (emp != null) {
        await db.from('employees').update(payload).eq('id', empId);
      } else {
        final r = await db.from('employees').insert({...payload, 'created_by': AppSession.instance.user!.id}).select('id').single();
        empId = '${r['id']}';
      }
      if (wantsCreate) {
        try {
          await callServer(_fnEmp, 'createEmployeeLogin', {
            'employee_id': empId, 'username': u, 'password': pw.text,
            'roles': [for (final e in pendingRoles.entries) {'role_id': e.key, 'scope': e.value.scope, 'shop_ids': e.value.shops.toList()}],
          });
        } catch (e) {
          if (emp == null) {
            await db.from('employees').delete().eq('id', empId);
            throw Exception('Nothing was saved — login could not be created: ${friendlyError(e)}');
          }
          throw Exception('Employee details saved, but login was not created: ${friendlyError(e)}');
        }
      } else if (wantsLink) {
        await callServer(_fnEmp, 'linkEmployeeLogin', {'employee_id': empId, 'user_id': linkUserId});
      }
      final wasActive = (emp?['status'] ?? 'active') != 'inactive';
      if (active != wasActive) await callServer(_fnEmp, 'setEmployeeStatus', {'employee_id': empId, 'active': active});
      toast(emp != null ? 'Employee updated' : 'Employee added');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      toastError(e);
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr(emp != null ? 'Edit employee' : 'Add employee'))),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          FieldLabel('Name *'),
          TextField(key: const Key('emp-name'), controller: name, maxLength: 120),
          FieldLabel('Shop'),
          DropdownButtonFormField<String>(isExpanded: true, 
            initialValue: shopId,
            items: [DropdownMenuItem(value: '', child: Text(tr('— None —'))), for (final s in shops) DropdownMenuItem(value: '${s['id']}', child: Text('${s['name']}'))],
            onChanged: (v) => setState(() => shopId = v ?? ''),
          ),
          FieldLabel('Mobile'),
          TextField(controller: mobile, keyboardType: TextInputType.phone),
          FieldLabel('Iqama'),
          TextField(controller: iqama),
          FieldLabel('Monthly salary'),
          TextField(controller: salary, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(prefixText: 'SAR  ')),
          FieldLabel('Notes'),
          TextField(controller: notes, minLines: 2, maxLines: 4),
          FieldLabel('Document'),
          OutlinedButton.icon(
            icon: const Icon(Icons.attach_file),
            label: Text(file?.name ?? (keepUrl != null ? tr('Change file') : tr('Choose file'))),
            onPressed: () async {
              final f = await pickAttachment(context);
              if (f != null) setState(() => file = f);
            },
          ),
          if (admin) ...[
            SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr('Active')), value: active, onChanged: (v) => setState(() => active = v)),
            if (emp?['user_id'] == null) ...[
              SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr('Allow app login')), value: allowLogin, onChanged: (v) => setState(() => allowLogin = v)),
              if (allowLogin) ...[
                SegmentedButton<String>(
                  segments: [ButtonSegment(value: 'create', label: Text(tr('New login'))), ButtonSegment(value: 'link', label: Text(tr('Link existing')))],
                  selected: {loginMode},
                  onSelectionChanged: (v) {
                    setState(() => loginMode = v.first);
                    if (v.first == 'link' && unlinked.isEmpty) _loadUnlinked();
                  },
                ),
                if (loginMode == 'create') ...[
                  FieldLabel('Username'),
                  TextField(key: const Key('emp-username'), controller: username),
                  FieldLabel('Password'),
                  TextField(key: const Key('emp-password'), controller: pw, obscureText: true),
                  FieldLabel('Roles'),
                  for (final r in roles)
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text('${r['name']}'),
                      value: pendingRoles.containsKey('${r['id']}'),
                      onChanged: (v) => setState(() {
                        if (v == true) {
                          pendingRoles['${r['id']}'] = (scope: shopId.isEmpty ? 'all_view' : 'specific', shops: {if (shopId.isNotEmpty) shopId});
                        } else {
                          pendingRoles.remove('${r['id']}');
                        }
                      }),
                      subtitle: pendingRoles.containsKey('${r['id']}')
                          ? DropdownButton<String>(
                              value: pendingRoles['${r['id']}']!.scope,
                              items: [for (final o in [['specific', 'Employee shop only'], ['all_view', 'All Shops'], ['hide', 'No shop visibility']]) DropdownMenuItem(value: o[0], child: Text(tr(o[1])))],
                              onChanged: (v) => setState(() => pendingRoles['${r['id']}'] = (scope: v ?? 'specific', shops: pendingRoles['${r['id']}']!.shops)),
                            )
                          : null,
                    ),
                ] else ...[
                  FieldLabel('Login user'),
                  DropdownButtonFormField<String>(
                    initialValue: linkUserId.isEmpty ? null : linkUserId,
                    isExpanded: true,
                    items: [for (final u in unlinked) DropdownMenuItem(value: '${u['id']}', child: Text('${u['full_name'] ?? u['username'] ?? u['email']}'))],
                    onChanged: (v) => setState(() => linkUserId = v ?? ''),
                  ),
                ],
              ],
            ],
          ],
        ]),
        bottomNavigationBar: SafeArea(child: Padding(padding: const EdgeInsets.all(12), child: FilledButton(key: const Key('emp-save'), onPressed: busy ? null : _save, child: Text(tr(busy ? 'Saving…' : 'Save'))))),
      );
}
