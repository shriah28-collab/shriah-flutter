part of 'shop_management_screen.dart';

class _ShopForm extends StatefulWidget {
  final Map<String, dynamic>? shop;
  final List<Map<String, dynamic>> all;
  const _ShopForm({required this.shop, required this.all});
  @override
  State<_ShopForm> createState() => _ShopFormState();
}

class _ShopFormState extends State<_ShopForm> {
  late final Map<String, dynamic> e = widget.shop ?? const {'country': 'Saudi Arabia'};
  late final ctl = <String, TextEditingController>{
    for (final k in [
      'name',
      for (final s in _sections)
        for (final f in s.$5) f.$1
    ])
      k: TextEditingController(text: '${e[k] ?? ''}'),
    'opening_cash': TextEditingController(text: '${e['opening_cash'] ?? 0}'),
    'opening_credit': TextEditingController(text: '${e['opening_credit'] ?? 0}'),
  };
  late String status = '${e['status'] ?? 'active'}', type = '${e['shop_type'] ?? 'full_erp'}';
  late final String _start = _snapshot();
  String? open = 'identity';
  Map<String, String> _errors = {};
  PickedFile? logo;
  bool busy = false;

  String v(String k) => ctl[k]!.text.trim();
  String _snapshot() => [for (final c in ctl.values) c.text, status, type].join('\u0001');
  bool get dirty => logo != null || _snapshot() != _start;

  @override
  void initState() {
    super.initState();
    _start; // remember the untouched form
    for (final c in ctl.values) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final c in ctl.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _close() async {
    if (busy) return;
    if (dirty &&
        !await confirm(context, 'Discard unsaved changes?',
            message: 'You have unsaved changes in this shop form. Closing now will lose them.', ok: 'Discard changes')) {
      return;
    }
    if (mounted) Navigator.pop(context, false);
  }

  Future<void> _save() async {
    if (busy) return;
    final err = <String, String>{
      if (v('name').isEmpty) 'name': 'Shop Display Name is required.',
      if (v('email').isNotEmpty && !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(v('email'))) 'email': 'Enter a valid email address.',
      if (v('website').isNotEmpty && !RegExp(r'^[^\s]+\.[^\s]{2,}$').hasMatch(v('website'))) 'website': 'Enter a valid website address.',
      if (v('vat_number').isNotEmpty && !RegExp(r'^\d{15}$').hasMatch(v('vat_number'))) 'vat_number': 'Saudi VAT numbers are 15 digits.',
      if (v('cr_number').isNotEmpty && !RegExp(r'^\d{10}$').hasMatch(v('cr_number'))) 'cr_number': 'CR numbers are 10 digits.',
    };
    if (err.isNotEmpty) {
      setState(() {
        _errors = err;
        open = _errorSection[err.keys.first];
      });
      return toast('Please fix the highlighted fields.', error: true);
    }
    setState(() {
      _errors = {};
      busy = true;
    });
    final shop = widget.shop;
    final payload = <String, dynamic>{
      for (final k in ctl.keys) k: v(k).isEmpty ? null : v(k),
      'name': v('name'),
      'status': status,
      'shop_type': type,
      'opening_cash': needNum(v('opening_cash'), tr('Opening cash')),
      'opening_credit': needNum(v('opening_credit'), tr('Opening credit')),
    };
    try {
      final String id;
      if (shop != null) {
        id = '${shop['id']}';
        await mustChange(db.from('shops').update(payload).eq('id', id));
      } else {
        id = '${(await db.from('shops').insert({...payload, 'created_by': AppSession.instance.user!.id}).select('id').single())['id']}';
      }
      final l = logo;
      if (l != null) {
        final path = '$id/logo-${DateTime.now().millisecondsSinceEpoch}.${l.ext}';
        await db.storage.from('shop-logos').uploadBinary(path, l.bytes, fileOptions: FileOptions(contentType: l.contentType, upsert: true));
        await mustChange(db.from('shops').update({'logo_url': path}).eq('id', id));
      }
      toast(shop != null ? 'Shop updated' : 'Shop created');
      if (mounted) Navigator.pop(context, true);
    } catch (x) {
      toastError(x);
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _input(String k, String label, String hint, {int lines = 1, bool money = false}) {
    final rtl = k.endsWith('_ar');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FormLabel(label),
      if (k == 'reg_expiry')
        DateField(future: true, label: '', value: ctl[k]!.text, onChanged: (d) => ctl[k]!.text = d)
      else
        TextField(
          key: Key(money ? 'shop-${k.replaceAll('_', '-')}' : 'shop-$k'),
          controller: ctl[k],
          minLines: lines,
          maxLines: lines == 1 ? 1 : 4,
          textDirection: rtl ? TextDirection.rtl : null,
          keyboardType: money
              ? const TextInputType.numberWithOptions(decimal: true)
              : _numeric.contains(k)
                  ? TextInputType.number
                  : _phones.contains(k)
                      ? TextInputType.phone
                      : k == 'email'
                          ? TextInputType.emailAddress
                          : null,
          decoration: InputDecoration(
              hintText: hint.isEmpty ? null : tr(hint),
              hintTextDirection: rtl ? TextDirection.rtl : null,
              errorText: _errors[k] == null ? null : tr(_errors[k]!)),
        ),
    ]);
  }

  /// Two or three choices next to each other (Shop Type, Shop Status).
  Widget _choice(List<(String, String, Color?)> items, String value, ValueChanged<String> onChanged) => Row(children: [
        for (final (i, x) in items.indexed) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: GestureDetector(
              key: Key('shop-pick-${x.$1}'),
              onTap: () => setState(() => onChanged(x.$1)),
              child: Container(
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: value == x.$1 ? (x.$3 ?? AppColors.primary.withValues(alpha: .1)) : AppColors.card,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: value == x.$1 ? (x.$3 ?? AppColors.primary) : AppColors.border),
                ),
                child: Text(tr(x.$2),
                    style: TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w500, color: value == x.$1 ? (x.$3 == null ? AppColors.primary : Colors.white) : AppColors.muted)),
              ),
            ),
          ),
        ],
      ]);

  Widget _logoBox() {
    final l = logo;
    return GestureDetector(
      onTap: () async {
        final f = await pickAttachment(context, allowPdf: false);
        if (f == null || !mounted) return;
        if (f.bytes.length > 5 * 1024 * 1024) return toast('Logo must be 5 MB or smaller.', error: true);
        setState(() => logo = f);
      },
      child: Container(
        width: 64,
        height: 64,
        clipBehavior: Clip.antiAlias,
        alignment: Alignment.center,
        decoration:
            BoxDecoration(color: AppColors.soft.withValues(alpha: .5), borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
        child: l != null
            ? Image.memory(l.bytes, width: 64, height: 64, fit: BoxFit.cover)
            : _has(e['logo_url'])
                ? _Logo(e, size: 62)
                : Icon(Lucide.imagePlus, size: 20, color: AppColors.muted),
      ),
    );
  }

  Widget _section((String, String, String, IconData, List<_F>) s) {
    final isOpen = open == s.$1;
    final errs = _errors.keys.where((k) => _errorSection[k] == s.$1).length;
    final fields = <Widget>[
      if (s.$1 == 'identity')
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _logoBox(),
          const SizedBox(width: 12),
          Expanded(child: _input('name', 'Shop Display Name *', 'e.g. Azzouz')),
          if (_has(e['shop_code'])) ...[
            const SizedBox(width: 10),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              FormLabel('Shop Code'),
              Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                  decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(8)),
                  child: Text('${e['shop_code']}', style: const TextStyle(fontFamily: 'monospace', fontSize: 12))),
            ]),
          ],
        ]),
      if (s.$1 == 'branding')
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(color: AppColors.soft.withValues(alpha: .5), borderRadius: BorderRadius.circular(12)),
          child: Text(
            tr('These are optional invoice display overrides. When left empty, invoices fall back to the Shop Identity and Address information. The same Shop Logo is used for branding and invoices — no separate upload needed.'),
            style: TextStyle(fontSize: 12, color: AppColors.muted),
          ),
        ),
      for (final f in s.$5) _input(f.$1, f.$2, f.$3, lines: f.$4),
      if (s.$1 == 'identity') ...[
        _input('opening_cash', 'Opening Cash (SAR)', '0', money: true),
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _input('opening_credit', 'Opening Credit / Baki (SAR)', '0', money: true),
          const SizedBox(height: 4),
          Text(tr('Total customer baki before this shop started using the app. Credit Sale adds to it, Due Receivable reduces it. Not counted as sale.'),
              style: TextStyle(fontSize: 12, color: AppColors.muted)),
        ]),
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          FormLabel('Shop Type'),
          _choice(const [('full_erp', 'Full ERP', null), ('simple_cash', 'Simple Cash', null)], type, (x) => type = x),
        ]),
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          FormLabel('Shop Status'),
          _choice([('active', 'Active', AppColors.primary), ('inactive', 'Inactive', AppColors.warning)], status, (x) => status = x),
        ]),
      ],
      if (s.$1 == 'additional' && widget.shop != null)
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: AppColors.soft.withValues(alpha: .4), borderRadius: BorderRadius.circular(12)),
          child: Column(children: [
            KV('Created', fmtDateTime(e['created_at'])),
            KV('Last Updated', fmtDateTime(e['updated_at'])),
            KV('Shop Code', '${e['shop_code'] ?? '—'}')
          ]),
        ),
    ];
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
            color: errs > 0
                ? AppColors.danger.withValues(alpha: .6)
                : isOpen
                    ? AppColors.primary.withValues(alpha: .4)
                    : AppColors.border.withValues(alpha: .8)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
          key: Key('shop-sec-${s.$1}'),
          onTap: () => setState(() => open = isOpen ? null : s.$1),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(color: isOpen ? AppColors.primary.withValues(alpha: .14) : AppColors.soft, borderRadius: BorderRadius.circular(12)),
                child: Icon(s.$4, size: 16, color: isOpen ? AppColors.primary : AppColors.muted),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Flexible(
                        child: Text(tr(s.$2), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
                    if (errs > 0)
                      Container(
                        margin: const EdgeInsets.only(left: 6),
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(color: AppColors.danger, borderRadius: BorderRadius.circular(99)),
                        child: Text('$errs', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white)),
                      ),
                  ]),
                  Text(tr(s.$3), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                ]),
              ),
              Icon(isOpen ? Lucide.chevronUp : Lucide.chevronDown, size: 16, color: AppColors.muted),
            ]),
          ),
        ),
        if (isOpen)
          Container(
            padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: AppColors.border.withValues(alpha: .6)))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final (i, f) in fields.indexed) Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 12), child: f),
            ]),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dup = findDuplicateShops(widget.all, v, widget.shop?['id']);
    return PopScope(
      canPop: !dirty && !busy,
      onPopInvokedWithResult: (done, _) {
        if (!done) _close();
      },
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        PopupTitle(widget.shop == null ? 'Add New Shop' : 'Edit Shop', icon: Lucide.building2, trailing: RoundClose(onTap: _close)),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final s in _sections) _section(s),
              if (dup.isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                      color: AppColors.warning.withValues(alpha: .1),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.warning.withValues(alpha: .4))),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      const Icon(Lucide.triangleAlert, size: 14, color: AppColors.warning),
                      const SizedBox(width: 6),
                      Text(tr('Possible duplicate shop'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.warning)),
                    ]),
                    for (final d in dup)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text('${d.$1['name']} (${d.$1['shop_code'] ?? '—'}) — ${d.$2.map(tr).join(', ')}',
                            style: const TextStyle(fontSize: 12, color: AppColors.warning)),
                      ),
                    const SizedBox(height: 6),
                    Text(tr('Review before saving. Shops are never merged automatically.'), style: const TextStyle(fontSize: 12, color: AppColors.warning)),
                  ]),
                ),
            ]),
          ),
        ),
        Container(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + MediaQuery.paddingOf(context).bottom),
          decoration: BoxDecoration(border: Border(top: BorderSide(color: AppColors.border.withValues(alpha: .6)))),
          child: Row(children: [
            TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: AppColors.foreground),
                onPressed: _close,
                icon: const Icon(Lucide.x, size: 16),
                label: Text(tr('Cancel'))),
            const SizedBox(width: 8),
            Expanded(
                child: FilledButton(
                    key: const Key('shop-save'),
                    onPressed: busy ? null : _save,
                    child: Text(tr(busy
                        ? 'Saving…'
                        : widget.shop == null
                            ? 'Save Shop'
                            : 'Update Shop')))),
          ]),
        ),
      ]),
    );
  }
}
