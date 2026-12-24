part of 'price_compare_screen.dart';

/// One save = one database transaction (web saveProductPrices → pc_save_product). The same [request] id sent again
/// (retry after a lost answer) never saves twice.
Future<Map<String, dynamic>> _saveProductPrices(String request, String? id, Map<String, dynamic> product, List<Map<String, dynamic>> changes) async {
  final r = await db.rpc('pc_save_product', params: {'_request': request, '_id': id, '_product': product, '_changes': changes});
  return Map<String, dynamic>.from((r is List ? r.first : r) as Map);
}

/// Only the fields that differ from the saved row.
Map<String, dynamic> _changed(Map old, Map<String, dynamic> now) => {
      for (final e in now.entries)
        if (e.value is num || old[e.key] is num
            ? (e.value == null) != (old[e.key] == null) || toNum(e.value) != toNum(old[e.key])
            : '${e.value ?? ''}' != '${old[e.key] ?? ''}')
          e.key: e.value,
    };

const _priceInput = numInput;

/// "= 9.10 per piece" under a price.
Widget _convHint(String price, String unit, int? pcs) {
  final p = parseNum(price) ?? 0;
  if (p <= 0) return const SizedBox.shrink();
  final v = convPrice(p, unit, pcs, unit == 'ctn' ? 'pc' : 'ctn');
  return Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Text(
      v == null
          ? tr(unit == 'ctn' ? 'Pieces per carton not set — saved per carton' : 'Pieces per carton not set — saved per piece')
          : '= ${v.toStringAsFixed(2)} ${tr(unit == 'ctn' ? 'per piece' : 'per carton')}',
      style: TextStyle(fontSize: 12, color: v == null ? AppColors.warning : AppColors.primary),
    ),
  );
}

/// Back / Cancel with typed changes asks first.
Future<bool> _leaveForm(BuildContext context) async =>
    await askSheet(context, 'Unsaved Changes', const [('stay', 'Continue Editing', false), ('drop', 'Discard Changes', true)]) == 'drop';

/// Company, price, date and memo of one purchase: a new one, or a saved one being edited.
class _Block {
  final Map<String, dynamic>? old;
  late String company = '${old?['supplier_name'] ?? ''}', date = '${old?['record_date'] ?? riyadhToday()}';
  late final price = TextEditingController(text: toNum(old?['purchase_price']) > 0 ? '${old!['purchase_price']}' : '');
  late final invoice = TextEditingController(text: '${old?['invoice_no'] ?? ''}');
  late String? memo = or(old?['image_url'], '').isEmpty ? null : '${old!['image_url']}';
  bool uploading = false, deleted = false;
  _Block([this.old]);

  double get amount => parseNum(price.text.trim()) ?? 0;
  bool get isEmpty => company.trim().isEmpty && price.text.trim().isEmpty && memo == null && invoice.text.trim().isEmpty;
  String get stamp => '$company|${price.text}|$date|$memo|${invoice.text}|$deleted';

  Map<String, dynamic> get draft =>
      {'id': old?['id'], 'company': company, 'price': price.text, 'date': date, 'memo': memo, 'invoice': invoice.text, 'deleted': deleted};
  void fill(Map d) {
    company = '${d['company'] ?? ''}';
    price.text = '${d['price'] ?? ''}';
    date = '${d['date'] ?? date}';
    memo = d['memo']?.toString();
    invoice.text = '${d['invoice'] ?? ''}';
    deleted = d['deleted'] == true;
  }

  Map<String, dynamic> values(String companyName, {required bool withInvoice}) => {
        'record_date': date,
        'supplier_name': companyName.trim().isEmpty ? null : companyName.trim(),
        'purchase_price': amount,
        'image_url': memo,
        if (withInvoice) 'invoice_no': invoice.text.trim().isEmpty ? null : invoice.text.trim(),
      };

  void dispose() {
    price.dispose();
    invoice.dispose();
  }
}

class _MemoField extends StatelessWidget {
  final _Block b;
  final VoidCallback refresh;
  const _MemoField(this.b, this.refresh);

  Future<void> _pick(BuildContext context) async {
    final f = await pickAttachment(context);
    if (f == null) return;
    b.uploading = true;
    refresh();
    try {
      b.memo = await uploadMemo(f);
    } catch (e) {
      toastError(e);
    }
    b.uploading = false;
    refresh();
  }

  @override
  Widget build(BuildContext context) {
    final memo = b.memo;
    if (memo == null) {
      return InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: b.uploading ? null : () => _pick(context),
        child: Container(
          height: 70,
          decoration: BoxDecoration(
              color: AppColors.soft.withValues(alpha: .45), borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border, width: 1.5)),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            b.uploading
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : Icon(Lucide.camera, size: 17, color: AppColors.muted),
            const SizedBox(width: 8),
            Text(tr(b.uploading ? 'Uploading…' : 'Attach image or PDF'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
          ]),
        ),
      );
    }
    final pdf = RegExp(r'\.pdf(\?|$)', caseSensitive: false).hasMatch(memo);
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
      child: Row(children: [
        GestureDetector(
          onTap: () => showSheet(context, (c) => Padding(padding: const EdgeInsets.all(12), child: MemoView(memo))),
          child: Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(8)),
            clipBehavior: Clip.antiAlias,
            child: pdf ? Icon(Lucide.fileText, color: AppColors.muted) : MemoThumb(memo),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(child: Text(tr('Attached'), style: TextStyle(fontSize: 12, color: AppColors.muted))),
        IconButton(
          tooltip: tr('Remove'),
          icon: const Icon(Lucide.x),
          onPressed: () {
            b.memo = null;
            refresh();
          },
        ),
      ]),
    );
  }
}

Widget _dateButton(BuildContext context, _Block b, VoidCallback refresh) => DateField(
      label: '',
      value: b.date,
      onChanged: (v) {
        b.date = v;
        refresh();
      },
    );

Future<void> _addNewCompany(BuildContext context) async {
  if (await supplierForm(context, needsReason: false)) await CompanyDirectory.instance.load(force: true);
}

/// Add Another Company Price / Edit Company Price (web record-form-dialog.tsx): one company, one or more invoices.
class _RecordForm extends StatefulWidget {
  final Map<String, dynamic> product;
  final Map<String, dynamic>? record;
  const _RecordForm(this.product, this.record);
  @override
  State<_RecordForm> createState() => _RecordFormState();
}

class _RecordFormState extends State<_RecordForm> {
  final request = uuidV4();
  late final invoices = [_Block(widget.record)];
  late String company = invoices.first.company;
  late final String start = _stamp;
  List<String> names = [];
  bool saving = false;

  bool get editing => widget.record != null;
  String get unit => editing ? unitOf(widget.record!['price_unit']) : unitOf(widget.product['sale_price_unit']);
  bool get uploading => invoices.any((b) => b.uploading);
  String get _stamp => '$company#${invoices.map((b) => b.stamp).join('#')}';

  @override
  void initState() {
    super.initState();
    start; // remember the untouched form
    pcCompanyNames().then((v) => safeSet(() => names = v), onError: (Object e, StackTrace st) => logError('pc names', e, st));
  }

  @override
  void dispose() {
    for (final b in invoices) {
      b.dispose();
    }
    super.dispose();
  }

  Future<void> _close() async {
    if (saving || uploading) return;
    if (_stamp != start && !await _leaveForm(context)) return;
    if (mounted) Navigator.pop(context, false);
  }

  Future<void> _save() async {
    if (company.trim().isEmpty) return toast('Company name is required', error: true);
    for (final (i, b) in invoices.indexed) {
      if (b.amount <= 0) return toast('${tr('Purchase price is required')}${invoices.length > 1 ? ' (${tr('Invoice')} ${i + 1})' : ''}', error: true);
    }
    setState(() => saving = true);
    try {
      await _saveProductPrices(request, '${widget.product['id']}', {}, [
        for (final b in invoices)
          b.old == null
              ? {...b.values(company, withInvoice: true), 'price_unit': unit}
              : {'id': b.old!['id'], ..._changed(b.old!, b.values(company, withInvoice: true))},
      ]);
      toast(editing ? 'Company price updated' : 'Company price added');
      if (mounted) Navigator.pop(context, true);
      return;
    } catch (e) {
      showActionError(e);
    }
    safeSet(() => saving = false);
  }

  @override
  Widget build(BuildContext context) {
    void refresh() => safeSet(() {});
    final pcs = pcsOf(widget.product);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Scaffold(
        appBar: SheetBar(title: Text(tr(editing ? 'Edit Company Price' : 'Add Another Company Price'))),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          FieldLabel('Company Name *'),
          CompanyField(
              fieldKey: const Key('pr-supplier'), value: company, onChanged: (v) => company = v, extra: names, onAddNew: () => _addNewCompany(context)),
          for (final (i, b) in invoices.indexed)
            Panel(
              key: ObjectKey(b),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (invoices.length > 1)
                  Row(children: [
                    Expanded(child: Text('${tr('Invoice')} ${i + 1}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700))),
                    if (b.old == null)
                      TextButton(
                          onPressed: () => setState(() => invoices.removeAt(i)), child: Text(tr('Remove'), style: const TextStyle(color: AppColors.danger))),
                  ]),
                Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      FieldLabel('Invoice No.'),
                      TextField(
                          key: Key('pr-invoice-$i'),
                          controller: b.invoice,
                          maxLength: 60,
                          decoration: const InputDecoration(hintText: '378071', counterText: '')),
                    ]),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                      child:
                          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [FieldLabel('Invoice Date *'), _dateButton(context, b, refresh)])),
                ]),
                FieldLabel('${tr('Purchase Price *')} / ${tr(unit == 'pc' ? 'piece' : 'carton')}'),
                TextField(
                  key: Key(i == 0 ? 'pr-price' : 'pr-price-$i'),
                  controller: b.price,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: _priceInput,
                  decoration: const InputDecoration(hintText: '0.00'),
                  onChanged: (_) => refresh(),
                ),
                _convHint(b.price.text, unit, pcs),
                FieldLabel('Memo (Image or PDF)'),
                _MemoField(b, refresh),
              ]),
            ),
          OutlinedButton.icon(
            key: const Key('pr-add-invoice'),
            onPressed: () => setState(() => invoices.add(_Block())),
            icon: const Icon(Lucide.plus, size: 18),
            label: Text(tr('Add another invoice for this company')),
          ),
          const SizedBox(height: 4),
          Text(tr('Each invoice is saved as its own price in the company history.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
        ]),
        bottomNavigationBar: FooterBar([
          OutlinedButton(onPressed: saving ? null : _close, child: Text(tr('Cancel'))),
          FilledButton(
              key: const Key('pr-save'), onPressed: saving || uploading ? null : _save, child: Text(tr(saving ? 'Saving…' : (editing ? 'Update' : 'Save')))),
        ]),
      ),
    );
  }
}
