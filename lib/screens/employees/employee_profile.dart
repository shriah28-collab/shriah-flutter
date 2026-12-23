part of 'employees_screen.dart';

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
                  IconButton(tooltip: tr('Share statement'), icon: const Icon(Lucide.share2), onPressed: () => _shareStatement(emp, entries, given, received)),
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
                          child: DropdownButtonFormField<String>(icon: const Icon(Lucide.chevronDown, size: 16), 
                            initialValue: dateF,
                            isExpanded: true,
                            items: [for (final o in [['all', 'All Dates'], ['month', 'This Month'], ['prev_month', 'Previous Month'], ['custom', 'Custom Date Range']]) DropdownMenuItem(value: o[0], child: Text(tr(o[1])))],
                            onChanged: (v) => setState(() => dateF = v ?? 'all'),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: DropdownButtonFormField<String>(icon: const Icon(Lucide.chevronDown, size: 16), 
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
                        icon: const Icon(Lucide.plus),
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
                              if (e['attachment_url'] != null) const Icon(Lucide.paperclip, size: 14),
                              offlineTagFor(e, padding: const EdgeInsets.only(left: 6)),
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
            Expanded(child: OutlinedButton.icon(onPressed: () => showEditHistory(context, 'employee_entries', '${e['id']}'), icon: const Icon(Lucide.history), label: Text(tr('History')))),
            if (a.isAdmin) ...[
              const SizedBox(width: 6),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () async {
                    Navigator.pop(c);
                    if (await openEmployeeEntry(context, widget.employeeId, entry: e)) setState(() => reload++);
                  },
                  icon: const Icon(Lucide.pencil),
                  label: Text(tr('Edit')),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: FilledButton.icon(
                  style: solidButton(AppColors.danger),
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
                  icon: const Icon(Lucide.trash2),
                  label: Text(tr('Delete')),
                ),
              ),
            ],
          ]),
          const SizedBox(height: 8),
          FilledButton.icon(
            icon: const Icon(Lucide.share2),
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
          ListTile(leading: const Icon(Lucide.image), title: Text(tr('Share as Image')), onTap: () { Navigator.pop(c); _shareStatementImage(emp, entries, given, received); }),
          ListTile(
            leading: const Icon(Lucide.fileText),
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
