part of 'employees_screen.dart';

class _EmployeeProfileState extends State<EmployeeProfile> {
  final a = AppSession.instance.access!;
  int reload = 0;
  String typeF = 'all', dateF = 'all', from = '', to = '';

  Future<List<dynamic>> _load() => Future.wait<dynamic>([
        db.from('employees').select().eq('id', widget.employeeId).maybeSingle(),
        db
            .from('employee_entries')
            .select('id, employee_id, entry_type, amount, txn_date, notes, attachment_url, created_at, created_by')
            .eq('employee_id', widget.employeeId)
            .eq('is_deleted', false)
            .order('txn_date', ascending: false)
            .order('created_at', ascending: false),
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
                  Expanded(
                      child: Text('${emp['name']}${emp['status'] == 'inactive' ? ' (${tr('Inactive')})' : ''}',
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
                  IconButton(
                      tooltip: tr('Share statement'),
                      icon: const Icon(Lucide.messageCircle, color: AppColors.success, size: 20),
                      onPressed: () => _shareStatementImage(emp, entries, given, received)),
                  PopupMenuButton<String>(
                    icon: const Icon(Lucide.ellipsisVertical, size: 19),
                    onSelected: (v) => _menu(v, emp, entries),
                    itemBuilder: (c) => [
                      menuItem('info', Lucide.idCard, 'Employee Info'),
                      if (a.isAdmin) menuItem('edit', Lucide.pencil, 'Edit Employee'),
                      if (a.isAdmin && emp['user_id'] != null) menuItem('roles', Lucide.shieldCheck, 'Manage Roles & Access'),
                      menuItem('docs', Lucide.fileText, 'Documents'),
                      menuItem('export', Lucide.download, 'Export Statement'),
                      if (a.isAdmin) menuItem('activity', Lucide.history, 'Activity Log'),
                      if (a.isAdmin && emp['user_id'] != null) menuItem('reset', Lucide.keyRound, 'Reset Password'),
                      if (a.isAdmin) ...[
                        const PopupMenuDivider(),
                        menuItem('status', Lucide.power, emp['status'] == 'inactive' ? 'Activate Employee' : 'Make Inactive'),
                        menuItem('remove', Lucide.trash2, 'Remove Employee', danger: true),
                      ],
                    ],
                  ),
                ]),
                TabBar(tabs: [Tab(text: tr('Transactions')), Tab(text: tr('Employee Wallet'))]),
                Expanded(
                  child: TabBarView(children: [
                    ListView(padding: const EdgeInsets.all(12), children: [
                      MoneyStrip([
                        ('Given', given, AppColors.danger),
                        ('Received', received, AppColors.success),
                        ('Outstanding', given - received, given - received < 0 ? AppColors.danger : AppColors.primary)
                      ]),
                      const SizedBox(height: 6),
                      Row(children: [
                        Expanded(
                          child: SelectBox(
                            value: dateF,
                            options: const [('all', 'All Dates'), ('month', 'This Month'), ('prev_month', 'Previous Month'), ('custom', 'Custom Date Range')],
                            onChanged: (v) => v == 'custom' ? _filter(custom: true) : setState(() => dateF = v),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Stack(clipBehavior: Clip.none, children: [
                          OutlinedButton(
                              style: OutlinedButton.styleFrom(minimumSize: const Size(44, 44), padding: EdgeInsets.zero),
                              onPressed: () => _filter(),
                              child: const Icon(Lucide.slidersHorizontal, size: 17)),
                          if (typeF != 'all' || dateF != 'all')
                            Positioned(
                                right: 4,
                                top: 4,
                                child: Container(width: 8, height: 8, decoration: const BoxDecoration(shape: BoxShape.circle, color: AppColors.danger))),
                        ]),
                        const SizedBox(width: 8),
                        SaveButton.icon(
                          key: const Key('emp-entry-add'),
                          onPressed: () async {
                            if (await openEmployeeEntry(context, widget.employeeId, type: typeF == 'received' ? 'received' : 'given')) safeSet(() => reload++);
                          },
                          icon: const Icon(Lucide.plus, size: 16),
                          label: Text(tr('Add')),
                        ),
                      ]),
                      const SizedBox(height: 6),
                      if (visible.isEmpty)
                        Padding(
                            padding: const EdgeInsets.all(28),
                            child: Text(tr('No matching transactions.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: AppColors.muted))),
                      for (final e in visible) _entryRow(emp, e),
                    ]),
                    _EmployeeWalletTab(employeeId: widget.employeeId),
                  ]),
                ),
              ]),
            ),
          );
        },
      );

  Widget _entryRow(Map emp, Map<String, dynamic> e) {
    final given = e['entry_type'] == 'given';
    return InkWell(
      onTap: () => _entryDetail(emp, e),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border.withValues(alpha: .7)))),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(
                    child: Text(tr(given ? 'Money Given' : 'Money Received'),
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
                if (e['attachment_url'] != null)
                  Padding(padding: const EdgeInsets.only(left: 5), child: Icon(Lucide.paperclip, size: 13, color: AppColors.primary)),
                offlineTagFor(e, padding: const EdgeInsets.only(left: 6)),
              ]),
              const SizedBox(height: 2),
              Text(fmtDateTime(e['created_at'] ?? e['txn_date']), style: TextStyle(fontSize: 12, color: AppColors.muted)),
              Text(or(e['notes'], 'Ref ${'${e['id']}'.substring(0, 8).toUpperCase()}'),
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
            ]),
          ),
          const SizedBox(width: 10),
          Text('${given ? '−' : '+'}${sar(e['amount'])}',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: given ? AppColors.danger : AppColors.success)),
        ]),
      ),
    );
  }

  void _filter({bool custom = false}) {
    var ty = typeF, da = custom ? 'custom' : dateF, f = from, t = to;
    showSheet<void>(
      context,
      (c) => StatefulBuilder(
        builder: (c, set) => ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), children: [
          SheetTitle(tr('Filter transactions')),
          RadioRows(
              'Transaction Type', const [('all', 'All Transactions'), ('given', 'Money Given'), ('received', 'Money Received')], ty, (v) => set(() => ty = v)),
          const SizedBox(height: 10),
          RadioRows('Date', const [('all', 'All Dates'), ('month', 'This Month'), ('prev_month', 'Previous Month'), ('custom', 'Custom Date Range')], da,
              (v) => set(() => da = v)),
          if (da == 'custom')
            Row(children: [
              Expanded(child: DateField(label: 'From', value: f, onChanged: (v) => set(() => f = v))),
              const SizedBox(width: 8),
              Expanded(child: DateField(label: 'To', value: t, onChanged: (v) => set(() => t = v))),
            ]),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(
                child: OutlinedButton(
                    onPressed: () => set(() {
                          ty = 'all';
                          da = 'all';
                          f = '';
                          t = '';
                        }),
                    child: Text(tr('Reset')))),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                onPressed: () {
                  Navigator.pop(c);
                  setState(() {
                    typeF = ty;
                    dateF = da;
                    from = f;
                    to = t;
                  });
                },
                child: Text(tr('Apply Filter')),
              ),
            ),
          ]),
        ]),
      ),
    );
  }

  void _entryDetail(Map emp, Map<String, dynamic> e) {
    final given = e['entry_type'] == 'given';
    showSheet(
      context,
      (c) => FutureBuilder<Map<String, String>>(
        future: profileNames(),
        builder: (c, names) => ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), children: [
          MoneyHead(given ? 'Money Given' : 'Money Received', toNum(e['amount']), isIn: !given, tag: '${emp['name']}'),
          BoxCard(children: [
            IconFact(Lucide.calendarDays, 'Date & time',
                '${fmtDate(e['txn_date'])}${e['created_at'] != null ? ' · ${fmtDateTime(e['created_at']).split(', ').last}' : ''}'),
            IconFact(Lucide.fileText, 'Reference', '${e['id']}'.substring(0, 8).toUpperCase()),
            if ('${e['notes'] ?? ''}'.isNotEmpty) IconFact(Lucide.fileText, 'Notes', '${e['notes']}'),
            if (names.data?['${e['created_by']}'] != null) IconFact(Lucide.user, 'Created by', names.data!['${e['created_by']}']!),
          ]),
          if (e['attachment_url'] != null) ...[
            const SizedBox(height: 14),
            const Align(alignment: Alignment.centerLeft, child: SmallCaps('Attachment', icon: Lucide.paperclip)),
            AttachmentView(e['attachment_url']?.toString()),
          ],
          const SizedBox(height: 10),
          Wrap(spacing: 2, children: [
            TextButton.icon(onPressed: () => _shareEntry(emp, e), icon: const Icon(Lucide.share2, size: 15), label: Text(tr('Share'))),
            TextButton.icon(
                onPressed: () => showEditHistory(context, 'employee_entries', '${e['id']}'),
                icon: const Icon(Lucide.history, size: 15),
                label: Text(tr('History'))),
            if (a.isAdmin) ...[
              TextButton.icon(
                onPressed: () async {
                  Navigator.pop(c);
                  if (await openEmployeeEntry(context, widget.employeeId, entry: e)) safeSet(() => reload++);
                },
                icon: const Icon(Lucide.pencil, size: 15),
                label: Text(tr('Edit')),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: AppColors.danger),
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
                icon: const Icon(Lucide.trash2, size: 15),
                label: Text(tr('Delete')),
              ),
            ],
          ]),
        ]),
      ),
    );
  }

  void _shareEntry(Map emp, Map<String, dynamic> e) {
    final given = e['entry_type'] == 'given';
    shareCardImage(
      context,
      ShareCardData(
        subtitle: '${emp['name']}${emp['shop_name'] != null ? ' • ${emp['shop_name']}' : ''}',
        amount: sar(e['amount']),
        amountLabel: given ? 'Money Given' : 'Money Received',
        date: fmtDate(e['txn_date']),
        badge: given ? 'Money Given' : 'Money Received',
        accent: given ? AppColors.danger : AppColors.success,
        rows: [ShareRow('Employee', '${emp['name']}'), ShareRow('Date', fmtDate(e['txn_date']))],
        notes: e['notes']?.toString(),
        footerNote: 'Employee Entry By ShRiAh Group',
        caption: 'Employee Entry By ShRiAh Group',
      ),
    );
  }

  void _statementPdf(Map emp, List<Map<String, dynamic>> entries) {
    double given = 0, received = 0;
    for (final e in entries) {
      if (e['entry_type'] == 'given') {
        given += toNum(e['amount']);
      } else {
        received += toNum(e['amount']);
      }
    }
    final asc = [...entries]..sort((a, b) => '${a['txn_date']}${a['created_at'] ?? ''}'.compareTo('${b['txn_date']}${b['created_at'] ?? ''}'));
    double run = 0;
    sharePdf(
            'Employee_Statement_${'${emp['name']}'.replaceAll(RegExp(r'[^\w-]+'), '_')}.pdf',
            [
              pdfHeader('Employee Statement', subtitle: '${emp['name']} · ${employeeReference('${emp['id']}')}'),
              pdfTable([
                'Date',
                'Type',
                'Notes',
                'Given',
                'Received',
                'Balance'
              ], [
                for (final e in asc)
                  () {
                    final g = e['entry_type'] == 'given';
                    run += g ? toNum(e['amount']).toDouble() : -toNum(e['amount']).toDouble();
                    return [
                      '${e['txn_date']}',
                      g ? 'Money Given' : 'Money Received',
                      '${e['notes'] ?? ''}',
                      g ? xMoney(e['amount']) : '',
                      g ? '' : xMoney(e['amount']),
                      xMoney(run)
                    ];
                  }(),
              ], right: {
                3,
                4,
                5
              }, widths: {
                0: 1.2,
                1: 1.4,
                2: 2.6,
                3: 1.1,
                4: 1.1,
                5: 1.2
              }),
              pdfSummary([
                ['Total Given', xMoney(given)],
                ['Total Received', xMoney(received)],
                ['Outstanding', xMoney(given - received)]
              ]),
            ],
            text: '${emp['name']} — Statement')
        .catchError((e) => toastError(e));
    toast('Making PDF…');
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
          for (final e in entries.take(10)) ShareRow('${fmtDate(e['txn_date'])} · ${e['entry_type'] == 'given' ? 'Given' : 'Received'}', sar(e['amount'])),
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
        if (await openEmployeeForm(context, employee: emp)) safeSet(() => reload++);
      case 'roles':
        goRoute(context, 'rules-by-ahsan');
      case 'docs':
        showSheet(
            context,
            (c) => ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
                  SheetTitle(tr('Documents')),
                  if (emp['attachment_url'] != null) AttachmentView('${emp['attachment_url']}'),
                  for (final e in entries.where((e) => e['attachment_url'] != null)) ...[
                    Text('${tr(e['entry_type'] == 'given' ? 'Money Given attachment' : 'Money Received attachment')} · ${fmtDate(e['txn_date'])}'),
                    AttachmentView('${e['attachment_url']}'),
                  ],
                  if (emp['attachment_url'] == null && !entries.any((e) => e['attachment_url'] != null)) Text(tr('No attachments yet.')),
                ]));
      case 'export':
        _statementPdf(emp, entries);
      case 'reset':
        await _resetPassword(context, emp);
      case 'activity':
        await showEditHistory(context, 'employee_login', '${emp['id']}');
      case 'status':
        await toggleEmployeeStatus(context, emp, emp['status'] == 'inactive');
        safeSet(() => reload++);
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

  Future<void> _resetPassword(BuildContext c, Map emp) async {
    final pw = await promptText(c, 'New password', hint: 'At least 6 characters');
    if (pw == null) return;
    try {
      await callServer(_fnEmp, 'resetEmployeePassword', {'employee_id': emp['id'], 'password': pw});
      toast('Password updated');
    } catch (e) {
      toastError(e);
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
        SheetTitle(tr('Employee Info')),
        InfoGrid([
          ('Name', '${emp['name']}'),
          ('Employee ID', employeeReference('${emp['id']}')),
          ('Phone', (or(emp['mobile'], '—'))),
          ('Username', '${login?['username'] ?? '—'}'),
          ('Status', tr(emp['status'] == 'inactive' ? 'Inactive' : 'Active')),
          ('Monthly salary', sar(emp['monthly_salary'])),
          ('Joined', fmtDate(emp['created_at'])),
          ('Shop', (or(emp['shop_name'], '—'))),
          ('Iqama', (or(emp['iqama'], '—'))),
          if ('${emp['notes'] ?? ''}'.isNotEmpty) ('Notes', '${emp['notes']}'),
        ]),
        const Divider(),
        if (emp['user_id'] == null) Text(tr('App login not enabled')),
        if (emp['user_id'] != null && !a.isAdmin) Text(tr('Login account linked')),
        if (emp['user_id'] != null && a.isAdmin && login != null) ...[
          Text(tr('Login account'), style: const TextStyle(fontWeight: FontWeight.w600)),
          KV('Login', tr(login['disabled'] == true ? 'Disabled' : 'Enabled')),
          if (login['last_sign_in_at'] != null) KV('Last sign in', fmtDateTime(login['last_sign_in_at'])),
          Wrap(spacing: 6, runSpacing: 6, children: [
            OutlinedButton(
              onPressed: () => _resetPassword(c, emp),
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
