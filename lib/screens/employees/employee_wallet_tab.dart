part of 'employees_screen.dart';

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
                icon: const Icon(Lucide.plus),
                label: Text(tr('Add wallet entry')),
              ),
            if (list.isEmpty) EmptyState('No wallet entries yet.'),
            for (final r in list)
              walletRow(
                context,
                r,
                trailing: admin && r['kind'] == 'deposit' && r['status'] == 'pending'
                    ? IconButton(
                        icon: const Icon(Lucide.badgeCheck, color: AppColors.success),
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
    await pushSheet<bool>(context, (_) => _EntryForm(employeeId, type, entry)) == true;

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
        appBar: SheetBar(title: Text(tr(widget.entry != null ? 'Edit entry' : 'New entry'))),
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
            icon: const Icon(Lucide.paperclip),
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
    await pushSheet<bool>(context, (_) => _EmployeeForm(employee)) == true;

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
        appBar: SheetBar(title: Text(tr(emp != null ? 'Edit employee' : 'Add employee'))),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          FieldLabel('Name *'),
          TextField(key: const Key('emp-name'), controller: name, maxLength: 120),
          FieldLabel('Shop'),
          DropdownButtonFormField<String>(icon: const Icon(Lucide.chevronDown, size: 16), isExpanded: true, 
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
            icon: const Icon(Lucide.paperclip),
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
                  DropdownButtonFormField<String>(icon: const Icon(Lucide.chevronDown, size: 16), 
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
