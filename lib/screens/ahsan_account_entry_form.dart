part of 'ahsan_account_screen.dart';

// ---------------- add / edit ----------------
class _EntryForm extends StatefulWidget {
  final Map<String, dynamic>? row;
  final String date;
  final _Lists lists;
  const _EntryForm({this.row, required this.date, required this.lists});
  @override
  State<_EntryForm> createState() => _EntryFormState();
}

class _EntryFormState extends State<_EntryForm> {
  Map<String, dynamic>? get r => widget.row;
  late String type = '${r?['txn_type'] ?? 'expense'}', date = '${r?['txn_date'] ?? widget.date}';
  late String category = '${r?['category'] ?? ''}',
      shop = '${r?['shop_id'] ?? ''}',
      emp = '${r?['employee_id'] ?? ''}',
      stored = '${r?['attachment_url'] ?? ''}';
  late final amount = TextEditingController(text: r == null ? '' : '${r!['amount']}');
  late final notes = TextEditingController(text: '${r?['notes'] ?? ''}');
  PickedFile? file;
  bool saving = false;

  @override
  void dispose() {
    amount.dispose();
    notes.dispose();
    super.dispose();
  }

  Future<void> _pick(String from) async {
    try {
      final f = await pickAttachmentFrom(from);
      if (f == null) return;
      if (f.bytes.length > 20 * 1024 * 1024) return toast('File is larger than 20 MB', error: true);
      safeSet(() => file = f);
    } catch (e) {
      toastError(e);
    }
  }

  Future<void> _save() async {
    final amt = parseNum(amount.text.trim()) ?? 0;
    if (amt <= 0) return toast('Enter a valid amount', error: true);
    if (category.isEmpty && shop.isEmpty && emp.isEmpty) return toast('Pick a category, shop or employee', error: true);
    setState(() => saving = true);
    try {
      final uid = AppSession.instance.user!.id, f = file;
      if (f != null) {
        final path = '$uid/${DateTime.now().millisecondsSinceEpoch}-${f.name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_')}';
        await db.storage.from(ahsanFilesBucket).uploadBinary(path, f.bytes, fileOptions: FileOptions(contentType: f.contentType));
        stored = path;
        file = null; // a second try after a failed save must not upload again
      }
      final payload = {
        'txn_date': date,
        'txn_type': type,
        'category': category.isEmpty ? null : category,
        'shop_id': shop.isEmpty ? null : shop,
        'employee_id': emp.isEmpty ? null : emp,
        'amount': amt,
        'notes': notes.text.trim().isEmpty ? null : notes.text.trim(),
        'attachment_url': stored.isEmpty ? null : stored,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };
      if (r != null) {
        await Books.ownerAccount.change(r!['id'], payload);
      } else {
        await Books.ownerAccount.add({...payload, 'created_by': uid});
      }
      toast(r != null ? 'Entry updated' : 'Entry saved');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      showActionError(e);
    }
    safeSet(() => saving = false);
  }

  Future<void> _delete() async {
    if (!await confirm(context, 'Delete this entry?',
        message: tr('It moves to the Recycle Bin in Settings. You can restore it there.'), ok: 'Delete', danger: true)) {
      return;
    }
    try {
      await Books.ownerAccount.remove(r!['id']);
      toast('Moved to Recycle Bin');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      showActionError(e);
    }
  }

  Widget _select(String k, String value, Iterable<(String, String)> items, ValueChanged<String> on) => DropdownButtonFormField<String>(
        icon: const Icon(Lucide.chevronDown, size: 16),
        key: ValueKey('aa-$k-$type-$value'),
        isExpanded: true,
        initialValue: value,
        items: [
          DropdownMenuItem(value: '', child: Text(tr('None'))),
          for (final i in items) DropdownMenuItem(value: i.$1, child: Text(i.$2, maxLines: 1, overflow: TextOverflow.ellipsis)),
          // Kept on the entry although it is no longer in the list (removed category, archived shop…).
          if (value.isNotEmpty && !items.any((i) => i.$1 == value)) DropdownMenuItem(value: value, child: Text(k == 'cat' ? value : tr('Not in the list now'))),
        ],
        onChanged: (v) => setState(() => on(v ?? '')),
      );

  @override
  Widget build(BuildContext context) {
    (String, String) opt(Map m) => ('${m['id']}', '${m['name']}');
    final cats = {
      for (final c in widget.lists.categories)
        if (c['kind'] == type) '${c['name']}'
    };
    Widget col(String label, Widget child) => Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [FieldLabel(label), child]));
    return Scaffold(
      appBar: SheetBar(title: Text(tr(r != null ? 'Edit entry' : (type == 'income' ? 'Add Money' : 'Add Spend')))),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 16), children: [
        SegmentTabs(
            items: [
              ['income', 'Money in'],
              ['expense', 'Spend']
            ],
            value: type,
            onChanged: (v) => setState(() {
                  type = v;
                  category = '';
                })),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          col('Date', DateField(label: '', value: date, onChanged: (v) => setState(() => date = v))),
          const SizedBox(width: 8),
          col(
              'Amount (SAR)',
              TextField(
                key: const Key('aa-amount'),
                controller: amount,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: numInput,
              )),
        ]),
        FieldLabel('Category'),
        _select('cat', category, [for (final c in cats) (c, tr(c))], (v) => category = v),
        if (cats.isEmpty) Text(tr('No categories yet. Add them from the ⋮ menu → Manage categories.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          col(
              'Shop (optional)',
              _select('shop', shop, widget.lists.shops.map(opt), (v) {
                shop = v;
                if (v.isNotEmpty) emp = '';
              })),
          const SizedBox(width: 8),
          col(
              'Employee (optional)',
              _select('emp', emp, widget.lists.employees.map(opt), (v) {
                emp = v;
                if (v.isNotEmpty) shop = '';
              })),
        ]),
        FieldLabel('Note'),
        TextField(key: const Key('aa-note'), controller: notes, minLines: 2, maxLines: 4, decoration: InputDecoration(hintText: tr('Optional description'))),
        FieldLabel('Attachment (optional)'),
        if (file != null || stored.isNotEmpty)
          Container(
            padding: const EdgeInsets.only(left: 12),
            decoration: BoxDecoration(border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              Icon(Lucide.paperclip, size: 16, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(child: Text(file?.name ?? tr('Attached file'), maxLines: 1, overflow: TextOverflow.ellipsis)),
              IconButton(
                  tooltip: tr('Remove'),
                  icon: const Icon(Lucide.x, size: 18),
                  onPressed: () => setState(() {
                        file = null;
                        stored = '';
                      })),
            ]),
          )
        else
          Row(children: [
            for (final (i, b)
                in const [('camera', 'Camera', Lucide.camera), ('gallery', 'Gallery', Lucide.image), ('pdf', 'PDF', Lucide.fileText)].indexed) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12)),
                  onPressed: () => _pick(b.$1),
                  icon: Icon(b.$3, size: 16),
                  label: FittedBox(child: Text(tr(b.$2))),
                ),
              ),
            ],
          ]),
      ]),
      bottomNavigationBar: FooterBar([
        if (r != null)
          OutlinedButton(
              key: const Key('aa-delete'),
              style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
              onPressed: saving ? null : _delete,
              child: Text(tr('Delete'))),
        OutlinedButton(onPressed: saving ? null : () => Navigator.pop(context, false), child: Text(tr('Cancel'))),
        FilledButton(key: const Key('aa-save'), onPressed: saving ? null : _save, child: Text(tr(saving ? 'Saving…' : 'Save'))),
      ]),
    );
  }
}

// ---------------- categories ----------------
class _Categories extends StatefulWidget {
  const _Categories();
  @override
  State<_Categories> createState() => _CategoriesState();
}

class _CategoriesState extends State<_Categories> {
  final text = {'income': TextEditingController(), 'expense': TextEditingController()};

  @override
  void dispose() {
    for (final c in text.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _run(Future<void> Function() f, String ok, VoidCallback reload) async {
    try {
      await f();
      toast(ok);
      reload();
    } catch (e) {
      showActionError(e);
    }
  }

  @override
  Widget build(BuildContext context) => AsyncBody<List<Map<String, dynamic>>>(
        load: () async => rows(await db.from('ahsan_account_categories').select('id, kind, name').eq('is_active', true).order('created_at')),
        builder: (context, all, reload) {
          void add(String k) {
            final name = text[k]!.text.trim();
            if (name.isEmpty) return toast('Type a category name', error: true);
            _run(() async {
              await db
                  .from('ahsan_account_categories')
                  .upsert({'kind': k, 'name': name, 'is_active': true, 'created_by': AppSession.instance.user!.id}, onConflict: 'kind,name');
              text[k]!.clear();
            }, 'Category added', reload);
          }

          return ListView(padding: const EdgeInsets.all(16), children: [
            for (final k in const [('income', 'Money in categories'), ('expense', 'Spend categories')]) ...[
              _eyebrow(k.$2),
              const SizedBox(height: 8),
              if (!all.any((c) => c['kind'] == k.$1)) Text(tr('No categories.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
              for (final c in all.where((c) => c['kind'] == k.$1))
                Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.only(left: 12),
                  decoration: BoxDecoration(border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(12)),
                  child: Row(children: [
                    Expanded(child: Text(tr('${c['name']}'), maxLines: 1, overflow: TextOverflow.ellipsis)),
                    IconButton(
                      tooltip: tr('Remove'),
                      icon: const Icon(Lucide.x, size: 18),
                      onPressed: () => _run(
                          () => mustChange(db.from('ahsan_account_categories').update({'is_active': false}).eq('id', c['id'])), 'Category removed', reload),
                    ),
                  ]),
                ),
              Row(children: [
                Expanded(
                    child: TextField(controller: text[k.$1], decoration: InputDecoration(hintText: tr('New category name')), onSubmitted: (_) => add(k.$1))),
                const SizedBox(width: 8),
                FilledButton(onPressed: () => add(k.$1), child: Text(tr('Add'))),
              ]),
              const SizedBox(height: 20),
            ],
          ]);
        },
      );
}
