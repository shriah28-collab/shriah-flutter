part of 'wholesale_screen.dart';

class _CustomerDetails extends StatefulWidget {
  final String id;
  final SdPerms sd;
  const _CustomerDetails(this.id, this.sd);
  @override
  State<_CustomerDetails> createState() => _CustomerDetailsState();
}

class _CustomerDetailsState extends State<_CustomerDetails> {
  Map<String, dynamic>? c;
  PosBalance? bal;
  String? lastPaid;

  /// Has sales, payments or returns; null until counted.
  bool? history;
  Object? error;
  bool editing = false, saving = false;
  final name = TextEditingController(),
      phone = TextEditingController(),
      vat = TextEditingController(),
      address = TextEditingController(),
      notes = TextEditingController(),
      opening = TextEditingController(),
      limit = TextEditingController();
  Set<String> tags = {};

  bool get canOpening => AppSession.instance.access!.isAdmin || AppSession.instance.access!.isManager;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final x in [name, phone, vat, address, notes, opening, limit]) {
      x.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final id = widget.id;
    try {
      final r = await Future.wait<dynamic>([
        db.from('pos_customers').select().eq('id', id).single(),
        fetchCustomerBalance(id),
        db.from('pos_payments').select('id,created_at').eq('customer_id', id).order('created_at', ascending: false).limit(1),
        db.from('shop_sales').select('id').eq('customer_id', id).limit(1),
        db.from('sales_returns').select('id').eq('customer_id', id).limit(1),
      ]);
      final pay = rows(r[2]);
      safeSet(() {
        c = r[0] as Map<String, dynamic>;
        bal = r[1] as PosBalance;
        lastPaid = pay.isEmpty ? null : fmtDate(pay.first['created_at']);
        history = pay.isNotEmpty || rows(r[3]).isNotEmpty || rows(r[4]).isNotEmpty;
      });
    } catch (e) {
      safeSet(() => error = e);
    }
  }

  void _edit() {
    if (!widget.sd.can('allow_customer_edit')) return toast('You do not have permission to edit customers', error: true);
    final x = c!;
    setState(() {
      name.text = '${x['name'] ?? ''}';
      phone.text = '${x['phone'] ?? ''}';
      vat.text = '${x['vat_number'] ?? ''}';
      address.text = '${x['address'] ?? ''}';
      notes.text = '${x['notes'] ?? ''}';
      opening.text = '${x['opening_due'] ?? 0}';
      limit.text = '${x['credit_limit'] ?? 0}';
      tags = {for (final t in (x['tags'] as List? ?? [])) '$t'};
      editing = true;
    });
  }

  Future<void> _save() async {
    final x = c!;
    if (name.text.trim().isEmpty) return toast('Customer name required', error: true);
    final old = toNum(x['opening_due']).toDouble();
    final next = opening.text.trim().isEmpty ? 0.0 : parseNum(opening.text.trim());
    final lim = limit.text.trim().isEmpty ? 0.0 : parseNum(limit.text.trim());
    if (next == null || lim == null) return toast('Enter a valid number', error: true);
    if (next != old && !canOpening) return toast('Only admin or manager can change opening balance', error: true);
    setState(() => saving = true);
    String? t(TextEditingController e) => e.text.trim().isEmpty ? null : e.text.trim();
    try {
      final r = await db
          .from('pos_customers')
          .update({
            'name': name.text.trim(),
            'phone': t(phone),
            'vat_number': t(vat),
            'address': t(address),
            'notes': t(notes),
            'opening_due': next,
            'credit_limit': lim,
            'tags': tags.toList(),
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', x['id'])
          .select()
          .single();
      if (next != old) await _logOpening(x['id'], old, next, 'Updated from customer details');
      toast('Customer updated');
      safeSet(() {
        c = r;
        editing = false;
      });
      _load();
    } catch (e) {
      showActionError(e);
    }
    safeSet(() => saving = false);
  }

  Future<void> _delete() async {
    if (history == true) return toast('Customer has ledger history and cannot be deleted', error: true);
    if (!await confirm(context, 'Delete this customer?',
        message: 'The customer will be moved to the recycle bin. Existing sales and payments remain unchanged.', ok: 'Delete', danger: true)) {
      return;
    }
    try {
      await softDelete('pos_customers', widget.id);
      toast('Moved to recycle bin');
      if (mounted) Navigator.pop(context);
    } catch (e) {
      showActionError(e);
    }
  }

  Future<void> _share() async {
    try {
      final l = await _fetchLedger(c!);
      if (mounted) await shareStatementPicture(context, c!, bal!, l);
    } catch (e) {
      toastError(e);
    }
  }

  Widget _info(IconData i, dynamic v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Icon(i, size: 14, color: AppColors.muted),
          const SizedBox(width: 8),
          Expanded(child: Text('$v', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14)))
        ]),
      );

  Widget _kv(String l, dynamic v) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          decoration: BoxDecoration(color: AppColors.soft.withValues(alpha: .4), borderRadius: BorderRadius.circular(12)),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [SmallCaps(l), Text(sar(v), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))]),
        ),
      );

  Widget _mini(String l, double? v, {Color? color}) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(color: AppColors.background.withValues(alpha: .6), borderRadius: BorderRadius.circular(12)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SmallCaps(l),
            Text(v == null ? '…' : num2(v),
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: color))
          ]),
        ),
      );

  Widget _tile(String key, IconData i, String l, VoidCallback? f, {bool danger = false, bool on = false}) => Expanded(
        child: Material(
          color: on ? AppColors.primary.withValues(alpha: .05) : AppColors.card,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(
                  color: danger
                      ? _rose.withValues(alpha: .35)
                      : on
                          ? AppColors.primary.withValues(alpha: .5)
                          : AppColors.border)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: Key('cust-act-$key'),
            onTap: f,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
              child: Column(children: [
                Icon(i,
                    size: 17,
                    color: danger
                        ? _rose
                        : on
                            ? AppColors.primary
                            : null),
                const SizedBox(height: 4),
                Text(tr(l),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: danger
                            ? _rose
                            : on
                                ? AppColors.primary
                                : null)),
              ]),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final x = c;
    const gap = SizedBox(width: 8);
    const decimals = TextInputType.numberWithOptions(decimal: true);
    final due = bal?.currentDue ?? 0;
    final have = editing ? tags : {for (final t in (x?['tags'] as List? ?? [])) '$t'};
    return Scaffold(
      appBar: SheetBar(
        title: Row(children: [
          Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: .1), borderRadius: BorderRadius.circular(12)),
              child: Icon(Lucide.user, size: 16, color: AppColors.primary)),
          gap,
          Flexible(child: Text('${x?['name'] ?? tr('Customer')}', maxLines: 1, overflow: TextOverflow.ellipsis)),
        ]),
      ),
      bottomNavigationBar: Container(
        padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + MediaQuery.paddingOf(context).bottom),
        decoration: BoxDecoration(color: AppColors.soft.withValues(alpha: .25), border: Border(top: BorderSide(color: AppColors.border))),
        child: Row(children: [
          if (editing) ...[
            Expanded(
                child: OutlinedButton.icon(onPressed: () => setState(() => editing = false), icon: const Icon(Lucide.x, size: 16), label: Text(tr('Cancel')))),
            gap,
            Expanded(
                child: FilledButton.icon(
                    key: const Key('cust-save'),
                    onPressed: saving ? null : _save,
                    icon: const Icon(Lucide.save, size: 16),
                    label: Text(tr(saving ? 'Saving…' : 'Save changes')))),
          ] else
            Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(context), child: Text(tr('Close')))),
        ]),
      ),
      body: error != null
          ? ErrorView(error!)
          : x == null
              ? const Loading()
              : ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 20), children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [AppColors.primary.withValues(alpha: .15), AppColors.primary.withValues(alpha: .05)]),
                    ),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      SmallCaps('Current due', color: AppColors.primary),
                      Text(sar(due), style: TextStyle(fontSize: 28, height: 1.25, fontWeight: FontWeight.w700, color: due > 0 ? _rose : AppColors.success)),
                      const SizedBox(height: 8),
                      Row(children: [
                        _mini('Opening', toNum(x['opening_due']).toDouble()),
                        gap,
                        _mini('Total sales', bal?.totalSales),
                        gap,
                        _mini('Total paid', bal?.totalPaid, color: AppColors.success)
                      ]),
                      const SizedBox(height: 8),
                      Text('${tr('Last payment')}: ${lastPaid ?? '—'}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                    ]),
                  ),
                  const SizedBox(height: 12),
                  Row(children: [
                    _tile('pay', Lucide.wallet, 'Payment In', () => Navigator.pop(context, ('pay', x))),
                    gap,
                    _tile('statement', Lucide.fileText, 'Statement', () => Navigator.pop(context, ('statement', x))),
                    gap,
                    _tile('sale', Lucide.shoppingCart, 'New Sale', () => Navigator.pop(context, ('sale', x))),
                  ]),
                  const SizedBox(height: 8),
                  Row(children: [
                    _tile('share', Lucide.messageCircle, 'Share', _share),
                    gap,
                    _tile('edit', Lucide.pencil, editing ? 'Editing…' : 'Edit', _edit, on: editing),
                    gap,
                    _tile('delete', Lucide.trash2, history == null ? 'Checking…' : 'Delete', history == null ? null : _delete, danger: true),
                  ]),
                  BoxCard(title: 'Basic info', children: [
                    if (editing) ...[
                      Labeled(tr('Customer name *'), child: TextField(controller: name)),
                      Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Expanded(child: Labeled(tr('Mobile'), child: TextField(controller: phone, keyboardType: TextInputType.phone))),
                        gap,
                        Expanded(child: Labeled(tr('Tax/VAT number'), child: TextField(controller: vat))),
                      ]),
                      Labeled(tr('Address'), child: TextField(controller: address)),
                      Labeled(tr('Notes'), child: TextField(controller: notes, minLines: 2, maxLines: 4)),
                    ] else ...[
                      _info(Lucide.phone, x['phone'] ?? '—'),
                      _info(Lucide.hash, x['vat_number'] ?? tr('No VAT number')),
                      _info(Lucide.mapPin, x['address'] ?? '—'),
                      if ('${x['notes'] ?? ''}'.isNotEmpty)
                        Container(
                          margin: const EdgeInsets.only(top: 6),
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                          decoration: BoxDecoration(color: AppColors.soft.withValues(alpha: .4), borderRadius: BorderRadius.circular(12)),
                          child: Text('${x['notes']}', style: const TextStyle(fontSize: 12)),
                        ),
                    ],
                  ]),
                  BoxCard(title: 'Financial', children: [
                    if (editing) ...[
                      Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Expanded(child: Labeled(tr('Opening balance'), child: TextField(controller: opening, enabled: canOpening, keyboardType: decimals))),
                        gap,
                        Expanded(child: Labeled(tr('Credit limit'), child: TextField(controller: limit, keyboardType: decimals))),
                      ]),
                      const SizedBox(height: 4),
                      Text(tr(canOpening ? 'Receivable auto-recalculates' : 'Admin/manager only'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                    ] else
                      Row(children: [_kv('Opening balance', x['opening_due']), gap, _kv('Credit limit', x['credit_limit'])]),
                  ]),
                  BoxCard(title: 'Tags', children: [
                    if (!editing && have.isEmpty) Text(tr('No tags. Tap Edit to add.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      for (final (k, l, color) in _tags)
                        if (editing || have.contains(k))
                          GestureDetector(
                            onTap: editing ? () => setState(() => tags.contains(k) ? tags.remove(k) : tags.add(k)) : null,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                              decoration: BoxDecoration(
                                  color: have.contains(k) ? color.withValues(alpha: .15) : null,
                                  borderRadius: BorderRadius.circular(99),
                                  border: Border.all(color: have.contains(k) ? color.withValues(alpha: .3) : AppColors.border)),
                              child:
                                  Text(tr(l), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: have.contains(k) ? color : AppColors.muted)),
                            ),
                          ),
                    ]),
                  ]),
                  if (!editing && have.contains('blocked'))
                    Container(
                      margin: const EdgeInsets.only(top: 12),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                      decoration: BoxDecoration(
                          color: _rose.withValues(alpha: .07),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: _rose.withValues(alpha: .35))),
                      child: Row(children: [
                        const Icon(Lucide.shieldAlert, size: 14, color: _rose),
                        gap,
                        Expanded(child: Text(tr('This customer is marked as blocked.'), style: const TextStyle(fontSize: 12, color: _rose)))
                      ]),
                    ),
                ]),
    );
  }
}

/// The balance is already saved when this runs, so a failed note is told apart from a failed save.
Future<void> _logOpening(dynamic customer, double old, double next, String? note) async {
  try {
    await db.from('pos_customer_opening_edits').insert({'customer_id': customer, 'old_value': old, 'new_value': next, 'note': note});
  } catch (e, st) {
    logError('opening balance history', e, st);
    toast('Opening balance saved, but its change history could not be saved.', error: true);
  }
}

Future<List<Map<String, dynamic>>> _fetchLedger(Map<String, dynamic> c) async {
  final id = c['id'];
  final r = await Future.wait<dynamic>([
    fetchAllRows(
        () => db
            .from('shop_sales')
            .select('id,invoice_number,total,paid_amount,due_amount,txn_date,created_at,status,payment_method')
            .eq('customer_id', id)
            .eq('is_deleted', false)
            .order('created_at')
            .order('id'),
        complete: true),
    fetchAllRows(
        () => db
            .from('pos_payments')
            .select('id,amount,allocated_amount,method,txn_date,created_at,kind,notes,sale_id')
            .eq('customer_id', id)
            .order('created_at')
            .order('id'),
        complete: true),
  ]);
  return customerStatementLedger(toNum(c['opening_due']).toDouble(), rows(r[0]), rows(r[1]));
}
