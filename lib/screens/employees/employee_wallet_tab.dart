part of 'employees_screen.dart';

class _EmployeeWalletTab extends StatelessWidget {
  final String employeeId;
  const _EmployeeWalletTab({required this.employeeId});
  @override
  Widget build(BuildContext context) => AsyncBody<List<Map<String, dynamic>>>(
        load: () async => rows(
            await db.from('employee_expenses').select(walletCols).eq('employee_id', employeeId).eq('is_deleted', false).order('txn_date', ascending: false)),
        builder: (context, list, reload) {
          final t = computeWalletTotals(list);
          final admin = AppSession.instance.access!.isAdmin;
          Future<void> add(String kind) async {
            if (await openWalletEntry(context, employeeId, kind: kind)) reload();
          }

          Future<void> act(String v, Map<String, dynamic> r) async {
            try {
              if (v == 'verify') {
                await Books.wallet.change(
                    r['id'], {'status': 'verified', 'verified_by': AppSession.instance.user!.id, 'verified_at': DateTime.now().toUtc().toIso8601String()});
                toast('Deposit verified');
              } else if (v == 'edit') {
                if (!await openWalletEntry(context, employeeId, entry: r)) return;
              } else {
                if (!await confirm(context, 'Delete this entry?', danger: true, ok: 'Delete')) return;
                await Books.wallet.remove(r['id']);
                toast('Entry deleted');
              }
              reload();
            } catch (e) {
              toastError(e);
            }
          }

          final small = OutlinedButton.styleFrom(
              minimumSize: const Size(40, 36),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              textStyle: TextStyle(fontFamily: UiPrefs.instance.font, fontSize: 13, fontWeight: FontWeight.w500));
          return ListView(padding: const EdgeInsets.all(12), children: [
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr('Employee Wallet'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                  Text(tr('Tracking only — does not affect company accounting.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                ]),
              ),
              if (admin) ...[
                const SizedBox(width: 6),
                OutlinedButton.icon(style: small, onPressed: () => add('expense'), icon: const Icon(Lucide.plus, size: 14), label: Text(tr('Expense'))),
                const SizedBox(width: 6),
                OutlinedButton.icon(style: small, onPressed: () => add('deposit'), icon: const Icon(Lucide.plus, size: 14), label: Text(tr('Deposit'))),
              ],
            ]),
            const SizedBox(height: 6),
            MoneyStrip([
              ('Balance', t.balance, t.balance >= 0 ? AppColors.primary : AppColors.danger),
              ('Deposit', t.deposit, AppColors.success),
              ('Expense', t.expense, AppColors.danger)
            ], flat: true),
            if (list.isEmpty)
              Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(tr('No wallet entries yet.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: AppColors.muted)))
            else
              const Padding(padding: EdgeInsets.only(top: 6), child: Align(alignment: Alignment.centerLeft, child: SmallCaps('Wallet activity'))),
            for (final r in list)
              walletRow(
                context,
                r,
                menu: admin
                    ? PopupMenuButton<String>(
                        icon: Icon(Lucide.ellipsisVertical, size: 17, color: AppColors.muted),
                        onSelected: (v) => act(v, r),
                        itemBuilder: (_) => [
                          if (r['status'] == 'pending') menuItem('verify', Lucide.badgeCheck, 'Verify deposit'),
                          menuItem('edit', Lucide.pencil, 'Edit'),
                          const PopupMenuDivider(),
                          menuItem('delete', Lucide.trash2, 'Delete', danger: true),
                        ],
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
    final amt = parseNum(amount.text) ?? 0;
    if (amt <= 0) return toast('Enter a valid amount', error: true);
    setState(() => busy = true);
    try {
      var url = keepUrl;
      if (file != null) url = await uploadAttachment(file!, 'employees/entries');
      final payload = {
        'employee_id': widget.employeeId,
        'entry_type': type,
        'amount': amt,
        'txn_date': date,
        'notes': notes.text.trim().isEmpty ? null : notes.text.trim(),
        'attachment_url': url
      };
      if (widget.entry != null) {
        await Books.employeeEntries.change(widget.entry!['id'], payload);
      } else {
        await Books.employeeEntries.add({...payload, 'created_by': AppSession.instance.user!.id});
      }
      toast(widget.entry != null ? 'Entry updated' : 'Entry saved');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      toastError(e);
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  void dispose() {
    for (final c in [amount, notes]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: SheetBar(title: Text(tr(widget.entry != null ? 'Edit entry' : 'New entry'))),
        body: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 16), children: [
          InOutTiles(
              outItem: const ('given', 'Money Given'), inItem: const ('received', 'Money Received'), value: type, onChanged: (v) => setState(() => type = v)),
          const SizedBox(height: 14),
          SarField('Amount (SAR) *', amount, fieldKey: const Key('ee-amount')),
          const SizedBox(height: 14),
          const FormLabel('Date'),
          DateField(label: '', value: date, onChanged: (v) => setState(() => date = v)),
          const SizedBox(height: 14),
          const FormLabel('Notes'),
          TextField(controller: notes, minLines: 2, maxLines: 4, maxLength: 500, decoration: const InputDecoration(counterText: '')),
          const SizedBox(height: 14),
          const FormLabel('Attachment'),
          PickFileRow(file: file, hasOld: keepUrl != null, onPick: (f) => setState(() => file = f), onRemoveOld: () => setState(() => keepUrl = null)),
        ]),
        bottomNavigationBar: FormFooter(FilledButton(
            key: const Key('ee-save'),
            onPressed: busy ? null : _save,
            child: Text(tr(busy
                ? 'Saving…'
                : widget.entry != null
                    ? 'Save changes'
                    : 'Save entry')))),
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
      safeSet(() => unlinked = rows(r['users']));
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
        'name': name.text.trim(),
        'shop_id': shopId.isEmpty ? null : shopId,
        'shop_name': shop?['name'],
        'mobile': mobile.text.trim().isEmpty ? null : mobile.text.trim(),
        'iqama': iqama.text.trim().isEmpty ? null : iqama.text.trim(),
        'notes': notes.text.trim().isEmpty ? null : notes.text.trim(),
        'monthly_salary': needNum(salary.text, tr('Monthly salary')),
        'attachment_url': url,
      };
      var empId = '${emp?['id'] ?? ''}';
      if (emp != null) {
        await mustChange(db.from('employees').update(payload).eq('id', empId));
      } else {
        final r = await db.from('employees').insert({...payload, 'created_by': AppSession.instance.user!.id}).select('id').single();
        empId = '${r['id']}';
      }
      if (wantsCreate) {
        try {
          await callServer(_fnEmp, 'createEmployeeLogin', {
            'employee_id': empId,
            'username': u,
            'password': pw.text,
            'roles': [
              for (final e in pendingRoles.entries) {'role_id': e.key, 'scope': e.value.scope, 'shop_ids': e.value.shops.toList()}
            ],
          });
        } catch (e) {
          if (emp == null) {
            await mustChange(db.from('employees').delete().eq('id', empId));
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

  Widget _hint(String t) => Padding(padding: const EdgeInsets.only(top: 4), child: Text(tr(t), style: TextStyle(fontSize: 12, color: AppColors.muted)));

  @override
  void dispose() {
    for (final c in [name, mobile, iqama, notes, salary, username, pw]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: SheetBar(title: Text(tr(emp != null ? 'Edit employee' : 'Add employee'))),
        body: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 16), children: [
          const FormLabel('Name *'),
          TextField(key: const Key('emp-name'), controller: name, maxLength: 120, decoration: InputDecoration(hintText: tr('e.g. Morshed'), counterText: '')),
          const SizedBox(height: 14),
          const FormLabel('Shop'),
          SelectBox(
              value: shopId, options: [('', '— None —'), for (final s in shops) ('${s['id']}', '${s['name']}')], onChanged: (v) => setState(() => shopId = v)),
          const SizedBox(height: 14),
          const FormLabel('Mobile'),
          TextField(
              controller: mobile, keyboardType: TextInputType.phone, maxLength: 20, decoration: const InputDecoration(hintText: '05XXXXXXXX', counterText: '')),
          const SizedBox(height: 14),
          const FormLabel('Iqama'),
          TextField(controller: iqama, maxLength: 30, decoration: InputDecoration(hintText: tr('ID number'), counterText: '')),
          const SizedBox(height: 14),
          const FormLabel('Monthly Salary (SAR)'),
          TextField(
              controller: salary,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: numInput,
              decoration: InputDecoration(hintText: tr('e.g. 1500'))),
          _hint('Used in Profit Summary salary calculation. Does not affect the employee ledger.'),
          if (admin) ...[
            const SizedBox(height: 6),
            SwitchRow(
              title: Text(tr('Active Employee')),
              subtitle: Text(tr(active ? 'Active — can sign in if login is enabled.' : 'Inactive — archived, login blocked. Nothing is deleted.')),
              value: active,
              onChanged: (v) => setState(() => active = v),
            ),
            BoxCard(children: [
              Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tr('Employee Login Account'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                    Text(tr(emp?['user_id'] != null ? 'This employee can sign in to the app.' : "Allow App Login to create the employee's sign-in."),
                        style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  ]),
                ),
                if (emp?['user_id'] == null) ...[
                  Text(tr('Allow App Login'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  SizedBox(height: 36, child: Transform.scale(scale: .8, child: Switch(value: allowLogin, onChanged: (v) => setState(() => allowLogin = v)))),
                ],
              ]),
              if (emp?['user_id'] == null && !allowLogin)
                Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(tr('Status: No Login Account'), style: TextStyle(fontSize: 12, color: AppColors.muted))),
              if (emp?['user_id'] == null && allowLogin) ...[
                const SizedBox(height: 10),
                SegmentTabs(
                  items: const [
                    ['create', 'Create New Login'],
                    ['link', 'Link Existing Login User']
                  ],
                  value: loginMode,
                  onChanged: (v) {
                    setState(() => loginMode = v);
                    if (v == 'link' && unlinked.isEmpty) _loadUnlinked();
                  },
                ),
                const SizedBox(height: 10),
                if (loginMode == 'create') ...[
                  const FormLabel('Login Username'),
                  TextField(
                      key: const Key('emp-username'),
                      controller: username,
                      autocorrect: false,
                      maxLength: 60,
                      decoration: InputDecoration(hintText: tr('e.g. wsuperv'), counterText: '')),
                  _hint('This username will be used by the employee to sign in.'),
                  const SizedBox(height: 10),
                  const FormLabel('Password'),
                  TextField(key: const Key('emp-password'), controller: pw, obscureText: true),
                ] else
                  SelectBox(
                    value: linkUserId.isEmpty ? null : linkUserId,
                    hint: '— Select login user —',
                    options: [
                      for (final u in unlinked)
                        ('${u['id']}', '${u['full_name'] ?? u['username'] ?? u['email']}${u['username'] != null ? ' · ${u['username']}' : ''}')
                    ],
                    onChanged: (v) => setState(() => linkUserId = v),
                  ),
              ],
            ]),
            if (emp?['user_id'] == null && allowLogin && loginMode == 'create')
              BoxCard(title: 'Role & Access', children: [
                for (final r in roles) ...[
                  CheckLine(
                      '${r['name']}',
                      pendingRoles.containsKey('${r['id']}'),
                      (v) => setState(() {
                            if (v) {
                              pendingRoles['${r['id']}'] = (scope: shopId.isEmpty ? 'all_view' : 'specific', shops: {if (shopId.isNotEmpty) shopId});
                            } else {
                              pendingRoles.remove('${r['id']}');
                            }
                          })),
                  if (pendingRoles.containsKey('${r['id']}'))
                    Padding(
                      padding: const EdgeInsets.only(left: 30, bottom: 6),
                      child: SelectBox(
                        value: pendingRoles['${r['id']}']!.scope,
                        options: const [('specific', 'Employee shop only'), ('all_view', 'All Shops'), ('hide', 'No shop visibility')],
                        onChanged: (v) => setState(() => pendingRoles['${r['id']}'] = (scope: v, shops: pendingRoles['${r['id']}']!.shops)),
                      ),
                    ),
                ],
              ]),
          ],
          const SizedBox(height: 14),
          const FormLabel('Notes'),
          TextField(controller: notes, minLines: 2, maxLines: 4, maxLength: 500, decoration: const InputDecoration(counterText: '')),
          const SizedBox(height: 14),
          const FormLabel('Attachment (image or PDF)'),
          PickFileRow(file: file, hasOld: keepUrl != null, onPick: (f) => setState(() => file = f), onRemoveOld: () => setState(() => keepUrl = null)),
        ]),
        bottomNavigationBar: FormFooter(FilledButton(
            key: const Key('emp-save'),
            onPressed: busy ? null : _save,
            child: Text(tr(busy
                ? 'Saving…'
                : emp != null
                    ? 'Save changes'
                    : 'Add employee')))),
      );
}
