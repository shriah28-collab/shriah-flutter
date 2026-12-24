part of 'vault_screen.dart';

Future<bool> vaultDocForm(BuildContext context, VaultData d, {Map<String, dynamic>? doc}) async {
  final e = doc ?? {};
  TextEditingController c(String k) => TextEditingController(text: e[k] == null ? '' : '${e[k]}');
  final name = c('name'), number = c('doc_number'), issuedBy = c('issued_by'), notes = c('notes');
  final tags = TextEditingController(text: ((e['tags'] as List?) ?? []).join(', '));
  String? cat = e['category_id']?.toString(), folder = e['folder_id']?.toString(), shop = e['shop_id']?.toString(), who = e['responsible_user_id']?.toString();
  String? issue = e['issue_date']?.toString(), expiry = e['expiry_date']?.toString(), renewal = e['renewal_date']?.toString();
  final reminders = <int>{
    ...((e['reminder_days'] as List?) ?? (doc == null ? [30, 7] : [])).map((x) => toNum(x).toInt())
  };
  var sensitive = e['is_sensitive'] == true, feePending = e['renewal_fee_pending'] == true;
  PickedFile? file;
  var asTxn = false;
  String? madeId; // the document is made once, also when its file has to be sent again
  final docCats = d.categories.where((x) => x['kind'] == 'document' && (x['is_active'] != false || x['id'] == cat)).toList();
  final ok = await pushSheet<bool>(
      context,
      (ctx) => StatefulBuilder(builder: (ctx, set) {
            Future<void> save() async {
              if (name.text.trim().isEmpty) return toast('Document name is required', error: true);
              if (issue != null && expiry != null && expiry!.compareTo(issue!) < 0) return toast('Expiry date cannot be before issue date', error: true);
              String? t(TextEditingController x) => x.text.trim().isEmpty ? null : x.text.trim();
              final payload = {
                'name': name.text.trim(),
                'category_id': cat,
                'folder_id': folder,
                'shop_id': shop,
                'doc_number': t(number),
                'issued_by': t(issuedBy),
                'issue_date': issue,
                'expiry_date': expiry,
                'renewal_date': renewal,
                'responsible_user_id': who,
                'tags': tags.text.split(',').map((x) => x.trim()).where((x) => x.isNotEmpty).toList(),
                'notes': t(notes),
                'reminder_days': reminders.toList()..sort((a, b) => b.compareTo(a)),
                'custom_reminders': e['custom_reminders'] ?? [],
                'is_sensitive': sensitive,
                'allowed_roles': sensitive ? (e['allowed_roles'] ?? []) : [],
                'allowed_users': sensitive ? (e['allowed_users'] ?? []) : [],
                'renewal_fee_pending': feePending,
              };
              try {
                if (doc != null) {
                  await mustChange(db.from('vault_documents').update(payload).eq('id', doc['id']));
                  if (file != null) {
                    final up = await uploadVaultFile(file!, 'docs/${doc['id']}');
                    await db.rpc('vault_add_version', params: {
                      '_doc': doc['id'],
                      '_file_path': up.path,
                      '_file_name': up.name,
                      '_mime': up.mime,
                      '_issue': issue,
                      '_expiry': expiry,
                      '_cost': null,
                      '_notes': null,
                      '_label': 'Replaced file',
                      '_kind': 'upload',
                      '_create_txn': false,
                      '_txn_method': null,
                    });
                  }
                } else {
                  if (madeId == null) {
                    madeId = '${(await db.from('vault_documents').insert(payload).select('id').single())['id']}';
                  } else {
                    await mustChange(db.from('vault_documents').update(payload).eq('id', madeId!));
                  }
                  final up = file == null ? null : await uploadVaultFile(file!, 'docs/$madeId');
                  await db.rpc('vault_add_version', params: {
                    '_doc': madeId,
                    '_file_path': up?.path,
                    '_file_name': up?.name,
                    '_mime': up?.mime,
                    '_issue': issue,
                    '_expiry': expiry,
                    '_cost': null,
                    '_notes': null,
                    '_label': issue != null ? '${issue!.substring(0, 4)} Version' : 'Original',
                    '_kind': 'initial',
                    '_create_txn': false,
                    '_txn_method': null,
                  });
                }
                toast(doc != null ? 'Document updated' : 'Document added');
                if (ctx.mounted) Navigator.pop(ctx, true);
              } catch (err) {
                toastError(err);
              }
            }

            return Scaffold(
              appBar: SheetBar(title: Text(tr(doc == null ? 'Add Document' : 'Edit Document'))),
              body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 16), children: [
                if (doc == null && d.perms.can('add_transactions'))
                  SegmentTabs(
                    items: const [
                      ['doc', 'Document'],
                      ['txn', 'Transaction']
                    ],
                    value: 'doc',
                    onChanged: (v) {
                      if (v != 'txn') return;
                      asTxn = true;
                      Navigator.pop(ctx, false);
                    },
                  ),
                Labeled(tr('Document name *'), child: TextField(key: const Key('vd-name'), controller: name, decoration: InputDecoration())),
                Labeled(tr('Category'),
                    child: DropdownButtonFormField<String?>(
                      icon: const Icon(Lucide.chevronDown, size: 16),
                      isExpanded: true,
                      initialValue: cat,
                      decoration: InputDecoration(),
                      items: [
                        DropdownMenuItem(value: null, child: Text('—')),
                        for (final x in docCats) DropdownMenuItem(value: '${x['id']}', child: Text('${x['name']}'))
                      ],
                      onChanged: (v) => set(() => cat = v),
                    )),
                Labeled(tr('Shop'),
                    child: DropdownButtonFormField<String?>(
                      icon: const Icon(Lucide.chevronDown, size: 16),
                      isExpanded: true,
                      initialValue: shop,
                      decoration: InputDecoration(),
                      items: [
                        DropdownMenuItem(value: null, child: Text('—')),
                        for (final x in d.shops) DropdownMenuItem(value: '${x['id']}', child: Text('${x['name']}'))
                      ],
                      onChanged: (v) => set(() => shop = v),
                    )),
                if (d.folders.isNotEmpty)
                  Labeled(tr('Folder'),
                      child: DropdownButtonFormField<String?>(
                        icon: const Icon(Lucide.chevronDown, size: 16),
                        isExpanded: true,
                        initialValue: folder,
                        decoration: InputDecoration(),
                        items: [
                          DropdownMenuItem(value: null, child: Text('—')),
                          for (final x in d.folders) DropdownMenuItem(value: '${x['id']}', child: Text('${x['name']}'))
                        ],
                        onChanged: (v) => set(() => folder = v),
                      )),
                Labeled(tr('Document number'), child: TextField(controller: number, decoration: InputDecoration())),
                Labeled(tr('Issued by'), child: TextField(controller: issuedBy, decoration: InputDecoration())),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: _dateBtn(ctx, 'Issue date', issue, (v) => set(() => issue = v))),
                  const SizedBox(width: 10),
                  Expanded(child: _dateBtn(ctx, 'Expiry date', expiry, (v) => set(() => expiry = v))),
                ]),
                _dateBtn(ctx, 'Renewal date', renewal, (v) => set(() => renewal = v)),
                Labeled(tr('Responsible'),
                    child: DropdownButtonFormField<String?>(
                      icon: const Icon(Lucide.chevronDown, size: 16),
                      isExpanded: true,
                      initialValue: who,
                      decoration: InputDecoration(),
                      items: [
                        DropdownMenuItem(value: null, child: Text('—')),
                        for (final u in d.users.entries) DropdownMenuItem(value: u.key, child: Text(u.value))
                      ],
                      onChanged: (v) => set(() => who = v),
                    )),
                const SizedBox(height: 8),
                FieldLabel('Reminders (days before expiry)'),
                Wrap(spacing: 6, children: [
                  for (final n in reminderOptions)
                    ChoicePill(label: Text('$n'), selected: reminders.contains(n), onSelected: (v) => set(() => v ? reminders.add(n) : reminders.remove(n))),
                ]),
                Labeled(tr('Tags (comma separated)'), child: TextField(controller: tags, decoration: InputDecoration())),
                Labeled(tr('Notes'), child: TextField(controller: notes, maxLines: 2, decoration: InputDecoration())),
                SwitchRow(title: Text(tr('Renewal fee pending')), value: feePending, onChanged: (v) => set(() => feePending = v)),
                SwitchRow(title: Text(tr('Sensitive document')), value: sensitive, onChanged: (v) => set(() => sensitive = v)),
                if ((doc == null && d.perms.can('upload_attachment')) || (doc != null && d.perms.can('replace_attachment', doc)))
                  Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        FormLabel(doc == null ? 'Attach file (PDF or image)' : 'Replace file'),
                        PickFileRow(file: file, hasOld: false, onPick: (f) => set(() => file = f))
                      ])),
              ]),
              bottomNavigationBar: FormFooter(SaveButton(key: const Key('vd-save'), onPressed: save, child: Text(tr('Save')))),
            );
          }));
  if (asTxn && context.mounted) return vaultTxnForm(context, d);
  return ok == true;
}

Future<bool> vaultRenewForm(BuildContext context, Map<String, dynamic> doc, String mode, bool canAddTxn) async {
  PickedFile? file;
  String? issue = mode == 'renew' ? riyadhToday() : doc['issue_date']?.toString();
  String? expiry = mode == 'renew' ? null : doc['expiry_date']?.toString();
  final cost = TextEditingController(), notes = TextEditingController();
  var createTxn = canAddTxn;
  var method = 'cash';
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => SheetDialog(
        title: Text(tr(mode == 'renew' ? 'Renew Document' : 'Replace File')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('${doc['name']} — ${tr('previous version is kept in history')}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
            const SizedBox(height: 12),
            const FormLabel('New file (PDF or image)'),
            PickFileRow(file: file, hasOld: false, onPick: (f) => set(() => file = f)),
            _dateBtn(c, 'Issue date', issue, (v) => set(() => issue = v)),
            _dateBtn(c, 'Expiry date', expiry, (v) => set(() => expiry = v)),
            if (mode == 'renew') ...[
              Labeled(tr('Renewal cost'),
                  child: TextField(
                      controller: cost,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: numInput,
                      decoration: InputDecoration())),
              if (canAddTxn) CheckLine(tr('Also record payment transaction'), createTxn, (v) => set(() => createTxn = v)),
              if (createTxn)
                Labeled(tr('Payment method'),
                    child: DropdownButtonFormField<String>(
                      icon: const Icon(Lucide.chevronDown, size: 16),
                      isExpanded: true,
                      initialValue: method,
                      decoration: InputDecoration(),
                      items: [for (final m in paymentMethods) DropdownMenuItem(value: m, child: Text(tr(m)))],
                      onChanged: (v) => set(() => method = v ?? 'cash'),
                    )),
            ],
            Labeled(tr('Notes'), child: TextField(controller: notes, decoration: InputDecoration())),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel'))),
          SaveButton(
            onPressed: () async {
              if (cost.text.trim().isNotEmpty && parseNum(cost.text) == null) return toast('Enter a valid amount', error: true);
              if (mode == 'replace' && file == null) return toast('Choose the new file', error: true);
              if (mode == 'renew' && expiry == null) return toast('Enter the new expiry date', error: true);
              if (issue != null && expiry != null && expiry!.compareTo(issue!) < 0) return toast('Expiry date cannot be before issue date', error: true);
              try {
                final up = file == null ? null : await uploadVaultFile(file!, 'docs/${doc['id']}');
                await db.rpc('vault_add_version', params: {
                  '_doc': doc['id'],
                  '_file_path': up?.path,
                  '_file_name': up?.name,
                  '_mime': up?.mime,
                  '_issue': issue,
                  '_expiry': expiry,
                  '_cost': parseNum(cost.text),
                  '_notes': notes.text.trim().isEmpty ? null : notes.text.trim(),
                  '_label': mode == 'renew' ? '${(issue ?? riyadhToday()).substring(0, 4)} Version' : 'Replaced file',
                  '_kind': mode == 'renew' ? 'renewal' : 'upload',
                  '_create_txn': mode == 'renew' && createTxn,
                  '_txn_method': method,
                });
                toast(mode == 'renew' ? 'Document renewed' : 'New file uploaded');
                if (c.mounted) Navigator.pop(c, true);
              } catch (err) {
                toastError(err);
              }
            },
            child: Text(tr('Save')),
          ),
        ],
      ),
    ),
  );
  return r == true;
}

Future<bool> vaultActionForm(BuildContext context, VaultData d, Map<String, dynamic> doc, {Map<String, dynamic>? action}) async {
  var type = '${action?['action_type'] ?? 'Renew'}';
  if (!actionTypes.contains(type)) type = 'Custom Action';
  final custom = TextEditingController(text: actionTypes.contains(action?['action_type']) ? '' : '${action?['action_type'] ?? ''}');
  String? due = action?['due_date']?.toString(), who = action?['responsible_user_id']?.toString();
  final notes = TextEditingController(text: '${action?['notes'] ?? ''}');
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => SheetDialog(
        title: Text(tr(action == null ? 'Add Next Action' : 'Edit Next Action')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<String>(
                icon: const Icon(Lucide.chevronDown, size: 16),
                isExpanded: true,
                initialValue: type,
                items: [for (final a in actionTypes) DropdownMenuItem(value: a, child: Text(tr(a)))],
                onChanged: (v) => set(() => type = v ?? type)),
            if (type == 'Custom Action') Labeled(tr('Custom action'), child: TextField(controller: custom, decoration: InputDecoration())),
            _dateBtn(c, 'Due date', due, (v) => set(() => due = v)),
            Labeled(tr('Responsible'),
                child: DropdownButtonFormField<String?>(
                  icon: const Icon(Lucide.chevronDown, size: 16),
                  isExpanded: true,
                  initialValue: who,
                  decoration: InputDecoration(),
                  items: [
                    DropdownMenuItem(value: null, child: Text('—')),
                    for (final u in d.users.entries) DropdownMenuItem(value: u.key, child: Text(u.value))
                  ],
                  onChanged: (v) => set(() => who = v),
                )),
            Labeled(tr('Notes'), child: TextField(controller: notes, decoration: InputDecoration())),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel'))),
          SaveButton(
            onPressed: () async {
              final t = type == 'Custom Action' ? custom.text.trim() : type;
              if (t.isEmpty) return toast('Enter the action', error: true);
              final payload = {
                'document_id': doc['id'],
                'action_type': t,
                'due_date': due,
                'responsible_user_id': who,
                'notes': notes.text.trim().isEmpty ? null : notes.text.trim()
              };
              try {
                if (action == null) {
                  await db.from('vault_actions').insert(payload);
                } else {
                  await mustChange(db.from('vault_actions').update(payload).eq('id', action['id']));
                }
                toast('Next action saved');
                if (c.mounted) Navigator.pop(c, true);
              } catch (err) {
                toastError(err);
              }
            },
            child: Text(tr('Save action')),
          ),
        ],
      ),
    ),
  );
  return r == true;
}

Future<bool> vaultTxnForm(BuildContext context, VaultData d, {Map<String, dynamic>? txn, String? docId}) async {
  final e = txn ?? {};
  final title = TextEditingController(text: '${e['title'] ?? ''}'), amount = TextEditingController(text: e['amount'] == null ? '' : '${e['amount']}');
  final party = TextEditingController(text: '${e['party'] ?? ''}'),
      ref = TextEditingController(text: '${e['reference'] ?? ''}'),
      notes = TextEditingController(text: '${e['notes'] ?? ''}');
  var type = '${e['txn_type'] ?? 'payment'}', method = '${e['payment_method'] ?? 'cash'}';
  String date = '${e['txn_date'] ?? riyadhToday()}';
  String? cat = e['category_id']?.toString(), shop = e['shop_id']?.toString();
  docId ??= e['document_id']?.toString();
  PickedFile? file;
  final txCats = d.categories.where((x) => x['kind'] == 'transaction' && (x['is_active'] != false || x['id'] == cat)).toList();
  final r = await pushSheet<bool>(
      context,
      (ctx) => StatefulBuilder(
            builder: (ctx, set) => Scaffold(
              appBar: SheetBar(title: Text(tr(txn == null ? 'Add Transaction' : 'Edit Transaction'))),
              body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 16), children: [
                Labeled(tr('Title *'), child: TextField(controller: title, decoration: InputDecoration())),
                const SizedBox(height: 12),
                InOutTiles(
                    outItem: const ('payment', 'Payment (out)'),
                    inItem: const ('receipt', 'Received (in)'),
                    value: type,
                    onChanged: (s) => set(() => type = s)),
                Labeled(tr('Amount *'),
                    child: TextField(
                        controller: amount,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: numInput,
                        decoration: InputDecoration())),
                _dateBtn(ctx, 'Date', date, (v) => set(() => date = v ?? date)),
                Labeled(tr('Payment method'),
                    child: DropdownButtonFormField<String>(
                        icon: const Icon(Lucide.chevronDown, size: 16),
                        isExpanded: true,
                        initialValue: method,
                        decoration: InputDecoration(),
                        items: [for (final m in paymentMethods) DropdownMenuItem(value: m, child: Text(tr(m)))],
                        onChanged: (v) => set(() => method = v ?? 'cash'))),
                Labeled(tr('Category'),
                    child: DropdownButtonFormField<String?>(
                        icon: const Icon(Lucide.chevronDown, size: 16),
                        isExpanded: true,
                        initialValue: cat,
                        decoration: InputDecoration(),
                        items: [
                          DropdownMenuItem(value: null, child: Text('—')),
                          for (final x in txCats) DropdownMenuItem(value: '${x['id']}', child: Text('${x['name']}'))
                        ],
                        onChanged: (v) => set(() => cat = v))),
                Labeled(tr('Shop'),
                    child: DropdownButtonFormField<String?>(
                        icon: const Icon(Lucide.chevronDown, size: 16),
                        isExpanded: true,
                        initialValue: shop,
                        decoration: InputDecoration(),
                        items: [
                          DropdownMenuItem(value: null, child: Text('—')),
                          for (final x in d.shops) DropdownMenuItem(value: '${x['id']}', child: Text('${x['name']}'))
                        ],
                        onChanged: (v) => set(() => shop = v))),
                Labeled(tr('Linked document'),
                    child: DropdownButtonFormField<String?>(
                        icon: const Icon(Lucide.chevronDown, size: 16),
                        initialValue: docId,
                        isExpanded: true,
                        decoration: InputDecoration(),
                        items: [
                          DropdownMenuItem(value: null, child: Text('—')),
                          for (final x in d.docs) DropdownMenuItem(value: '${x['id']}', child: Text('${x['name']}', overflow: TextOverflow.ellipsis))
                        ],
                        onChanged: (v) => set(() => docId = v))),
                Labeled(tr('Party'), child: TextField(controller: party, decoration: InputDecoration())),
                Labeled(tr('Reference'), child: TextField(controller: ref, decoration: InputDecoration())),
                Labeled(tr('Notes'), child: TextField(controller: notes, decoration: InputDecoration())),
                const SizedBox(height: 14),
                const FormLabel('Receipt'),
                PickFileRow(file: file, hasOld: false, onPick: (f) => set(() => file = f)),
              ]),
              bottomNavigationBar: FormFooter(SaveButton(
                onPressed: () async {
                  final amt = parseNum(amount.text);
                  if (title.text.trim().isEmpty) return toast('Title is required', error: true);
                  if (amt == null || amt < 0) return toast('Enter a valid amount', error: true);
                  String? t(TextEditingController x) => x.text.trim().isEmpty ? null : x.text.trim();
                  try {
                    final up = file == null ? null : await uploadVaultFile(file!, 'receipts');
                    final payload = <String, dynamic>{
                      'title': title.text.trim(),
                      'txn_type': type,
                      'category_id': cat,
                      'amount': amt,
                      'txn_date': date,
                      'party': t(party),
                      'payment_method': method,
                      'reference': t(ref),
                      'shop_id': shop,
                      'document_id': docId,
                      'notes': t(notes),
                      if (up != null) 'receipt_path': up.path,
                      if (up != null) 'receipt_mime': up.mime,
                    };
                    if (txn == null) {
                      await Books.vault.add(payload);
                    } else {
                      await Books.vault.change(txn['id'], payload);
                    }
                    toast(txn == null ? 'Transaction added' : 'Transaction updated');
                    if (ctx.mounted) Navigator.pop(ctx, true);
                  } catch (err) {
                    toastError(err);
                  }
                },
                child: Text(tr('Save')),
              )),
            ),
          ));
  return r == true;
}
