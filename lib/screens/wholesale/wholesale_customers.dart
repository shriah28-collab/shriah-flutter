part of 'wholesale_screen.dart';

const _rose = AppColors.danger, _green = AppColors.success, _amber = AppColors.warning;

// ---------------- Payment In (pos-payment-in-dialog.tsx) ----------------
Future<bool> paymentInDialog(BuildContext context, SdPerms sd, {Map<String, dynamic>? customer}) async {
  if (!sd.can('allow_due_collection')) {
    toast('You do not have permission to collect dues', error: true);
    return false;
  }
  final host = Navigator.of(context, rootNavigator: true).context;
  final r = await showDialog<(Map<String, dynamic>, Map<String, dynamic>, double, bool)>(context: context, builder: (_) => _PaymentIn(customer));
  if (r == null) return false;
  final (payment, who, before, share) = r;
  if (share && host.mounted) await sharePaymentReceipt(host, payment, who, before);
  return true;
}

class _PaymentIn extends StatefulWidget {
  final Map<String, dynamic>? customer;
  const _PaymentIn(this.customer);
  @override
  State<_PaymentIn> createState() => _PaymentInState();
}

class _PaymentInState extends State<_PaymentIn> {
  late Map<String, dynamic>? c = widget.customer;
  PosBalance? bal;
  final amount = TextEditingController(), notes = TextEditingController();
  String method = 'cash';
  bool saving = false;

  @override
  void initState() {
    super.initState();
    _balance();
  }

  @override
  void dispose() {
    amount.dispose();
    notes.dispose();
    super.dispose();
  }

  Future<void> _balance() async {
    final id = c?['id'];
    if (id == null) return;
    try {
      final b = await fetchCustomerBalance('$id');
      if (id == c?['id']) safeSet(() => bal = b);
    } catch (e) {
      toastError(e);
    }
  }

  Future<void> _pick() async {
    final x = await pickCustomer(context);
    if (x == null) return;
    safeSet(() {
      c = x;
      bal = null;
    });
    _balance();
  }

  Future<void> _save(bool share) async {
    final a = parseNum(amount.text) ?? 0;
    if (c == null) return toast('Pick a customer', error: true);
    if (a <= 0) return toast('Enter amount', error: true);
    setState(() => saving = true);
    try {
      final before = bal ?? await fetchCustomerBalance('${c!['id']}');
      final row = await Books.payments.addGet(
          {'customer_id': c!['id'], 'amount': a, 'method': method, 'notes': notes.text.trim().isEmpty ? null : notes.text.trim(), 'kind': 'payment_in'});
      toast('Payment recorded');
      if (mounted) Navigator.pop(context, (row, c!, before.currentDue, share));
    } catch (e) {
      showActionError(e);
      safeSet(() => saving = false);
    }
  }

  Widget _who() {
    final x = c;
    if (x == null) {
      return DottedBox(
        child: InkWell(
          key: const Key('payin-customer'),
          borderRadius: BorderRadius.circular(16),
          onTap: _pick,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
            child: Row(children: [
              Icon(Lucide.search, size: 16, color: AppColors.muted),
              const SizedBox(width: 8),
              Expanded(child: Text(tr('Pick a customer…'), style: TextStyle(fontSize: 14, color: AppColors.muted)))
            ]),
          ),
        ),
      );
    }
    final due = bal?.currentDue;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
          color: _green.withValues(alpha: .08), borderRadius: BorderRadius.circular(16), border: Border.all(color: _green.withValues(alpha: .45))),
      child: Row(children: [
        Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(color: _green.withValues(alpha: .14), borderRadius: BorderRadius.circular(12)),
            child: const Icon(Lucide.circleCheck, size: 17, color: _green)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${x['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(height: 3),
            Wrap(spacing: 6, runSpacing: 3, crossAxisAlignment: WrapCrossAlignment.center, children: [
              if ('${x['phone'] ?? ''}'.isNotEmpty) Text('${x['phone']}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
              if (due != null) TonePill('${tr('Due')}: ${sar(due)}', due > 0 ? _rose : _green),
            ]),
          ]),
        ),
        TextButton(
            onPressed: _pick,
            style: TextButton.styleFrom(minimumSize: const Size(0, 32), padding: const EdgeInsets.symmetric(horizontal: 10)),
            child: Text(tr('Change'), style: const TextStyle(fontSize: 12))),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final due = bal?.currentDue ?? 0, a = parseNum(amount.text) ?? 0, left = due - a;
    return SheetDialog(
      icon: const Icon(Lucide.wallet, size: 18, color: _green),
      title: Text(tr('Payment In')),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _who(),
          if (c != null && bal != null)
            Container(
              margin: const EdgeInsets.only(top: 12),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                  color: AppColors.soft.withValues(alpha: .4), borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
              child: Column(children: [
                _pair('Current due', sar(due)),
                if (amount.text.isNotEmpty) ...[
                  Divider(height: 9, color: AppColors.border),
                  _pair('After this payment', sar(left), color: left > 0 ? _rose : _green)
                ],
              ]),
            ),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(
              child: Labeled(
                tr('Amount *'),
                child: TextField(
                  key: const Key('payin-amount'),
                  controller: amount,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: numInput,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  decoration: const InputDecoration(hintText: '0.00', contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 11)),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
                child: Labeled(tr('Method'),
                    child: SelectBox(
                        value: method,
                        options: const [('cash', 'Cash'), ('pos', 'POS'), ('bank', 'Bank transfer'), ('other', 'Other')],
                        onChanged: (v) => setState(() => method = v)))),
          ]),
          const SizedBox(height: 12),
          TextField(controller: notes, minLines: 2, maxLines: 4, decoration: InputDecoration(hintText: tr('Notes (optional)'))),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: c == null
                ? null
                : () async {
                    await showCustomerAdvances(context, c!);
                    _balance();
                  },
            icon: const Icon(Lucide.wallet, size: 16),
            label: Text(tr('Customer advances')),
          ),
          if (c != null && bal != null && left < 0)
            Container(
              margin: const EdgeInsets.only(top: 12),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                  color: _amber.withValues(alpha: .08), borderRadius: BorderRadius.circular(12), border: Border.all(color: _amber.withValues(alpha: .35))),
              child: Row(children: [
                const Icon(Lucide.circleAlert, size: 14, color: _amber),
                const SizedBox(width: 6),
                Expanded(
                    child: Text(tr('Payment exceeds current due — customer will have credit balance.'), style: const TextStyle(fontSize: 12, color: _amber)))
              ]),
            ),
        ]),
      ),
      actions: [
        OutlinedButton.icon(onPressed: saving ? null : () => _save(true), icon: const Icon(Lucide.messageCircle, size: 16), label: Text(tr('Save & Share'))),
        FilledButton(key: const Key('payin-save'), onPressed: saving ? null : () => _save(false), child: Text(tr(saving ? 'Saving…' : 'Save payment'))),
      ],
    );
  }
}

Widget _pair(String l, String v, {Color? color}) => Row(children: [
      Expanded(child: Text(tr(l), style: TextStyle(fontSize: 12, color: AppColors.muted))),
      Text(v, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: color)),
    ]);

// ---------------- Customer advances (customer-advances-dialog.tsx) ----------------
Future<void> showCustomerAdvances(BuildContext context, Map<String, dynamic> customer) => pushSheet<void>(context, (_) => _Advances(customer));

class _Advances extends StatefulWidget {
  final Map<String, dynamic> customer;
  const _Advances(this.customer);
  @override
  State<_Advances> createState() => _AdvancesState();
}

class _AdvancesState extends State<_Advances> {
  List<Map<String, dynamic>>? payments;
  List<Map<String, dynamic>> sales = [], allocations = [];
  Object? error;
  bool busy = false;
  String? receipt, invoice, editing;

  /// One id per allocation, so a repeated tap or retry cannot book it twice.
  String? request;
  final amount = TextEditingController(), note = TextEditingController(), editAmount = TextEditingController(), editNote = TextEditingController();
  String editDate = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [amount, note, editAmount, editNote]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final id = widget.customer['id'];
    try {
      final r = await Future.wait<dynamic>([
        db.from('pos_payments').select().eq('customer_id', id).eq('kind', 'payment_in').order('created_at', ascending: false),
        db
            .from('shop_sales')
            .select('id,invoice_number,total,paid_amount,due_amount')
            .eq('customer_id', id)
            .eq('is_deleted', false)
            .neq('status', 'cancelled')
            .order('created_at'),
        db.from('pos_payment_allocations').select().eq('customer_id', id).order('created_at', ascending: false),
      ]);
      safeSet(() {
        payments = rows(r[0])
            .where((p) => p['sale_id'] == null && p['wh_expense_id'] == null && const ['cash', 'bank', 'pos', 'card', 'other'].contains(p['method']))
            .toList();
        sales = rows(r[1]);
        allocations = rows(r[2]);
        error = null;
      });
    } catch (e) {
      safeSet(() => error = e);
    }
  }

  Future<void> _run(Future<void> Function() job, String done) async {
    setState(() => busy = true);
    try {
      await job();
      await _load();
      toast(done);
    } catch (e) {
      showActionError(e);
    }
    safeSet(() => busy = false);
  }

  Future<void> _allocate() => _run(() async {
        final a = parseNum(amount.text) ?? 0;
        if (a <= 0) throw Exception(tr('Enter amount'));
        if (note.text.trim().isEmpty) throw Exception(tr('Write a reason'));
        request ??= uuidV4();
        await db.rpc('pos_allocate_advance', params: {'_payment': receipt, '_sale': invoice, '_amount': a, '_request': request, '_note': note.text.trim()});
        request = null;
        receipt = invoice = null;
        amount.clear();
        note.clear();
      }, 'Advance allocated; customer balance unchanged');

  static String _short(dynamic id) => '$id'.substring(0, 8).toUpperCase();

  @override
  Widget build(BuildContext context) {
    final list = payments;
    final muted = TextStyle(fontSize: 12, color: AppColors.muted);
    final free = {for (final p in list ?? const <Map<String, dynamic>>[]) '${p['id']}': unallocatedPaymentAmount(p)};
    final line = BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border)));
    return Scaffold(
      appBar: SheetBar(
          title: Row(children: [
        const Icon(Lucide.wallet, size: 18, color: _green),
        const SizedBox(width: 8),
        Flexible(child: Text('${widget.customer['name']} · ${tr('Advances')}', maxLines: 1, overflow: TextOverflow.ellipsis))
      ])),
      body: error != null
          ? ErrorView(error!, onRetry: _load)
          : list == null
              ? const Loading()
              : ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 28), children: [
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: line,
                    child: Row(children: [
                      Expanded(child: Text(tr('Available advance'), style: const TextStyle(fontSize: 14))),
                      Text(sar(free.values.fold<num>(0, (a, b) => a + b)), style: const TextStyle(fontWeight: FontWeight.w700))
                    ]),
                  ),
                  Labeled(
                    tr('Receipt'),
                    child: SelectBox(
                      value: receipt,
                      hint: 'Select receipt',
                      options: [
                        for (final p in list)
                          if (free['${p['id']}']! > 0) ('${p['id']}', '${_short(p['id'])} · ${sar(free['${p['id']}'])}')
                      ],
                      onChanged: (v) => setState(() {
                        receipt = v;
                        request = null;
                      }),
                    ),
                  ),
                  Labeled(
                    tr('Invoice'),
                    child: SelectBox(
                      value: invoice,
                      hint: 'Select invoice',
                      options: [
                        for (final s in sales)
                          if (toNum(s['due_amount']) > 0) ('${s['id']}', '#${s['invoice_number']} · ${tr('Due')} ${sar(s['due_amount'])}')
                      ],
                      onChanged: (v) => setState(() {
                        invoice = v;
                        request = null;
                      }),
                    ),
                  ),
                  Labeled(tr('Allocation amount'),
                      child: TextField(
                          controller: amount,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: numInput,
                          onChanged: (_) => request = null)),
                  Labeled(tr('Reason'), child: TextField(controller: note, maxLength: 500, decoration: const InputDecoration(counterText: ''))),
                  const SizedBox(height: 14),
                  FilledButton(onPressed: busy || receipt == null || invoice == null ? null : _allocate, child: Text(tr('Allocate advance'))),
                  const SizedBox(height: 22),
                  Text(tr('Payment receipts'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                  if (list.isEmpty)
                    Padding(padding: const EdgeInsets.symmetric(vertical: 14), child: Text(tr('No unallocated customer payment receipts.'), style: muted)),
                  for (final p in list)
                    Container(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      decoration: line,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Row(children: [
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('${_short(p['id'])} · ${fmtDate(p['txn_date'])} · ${p['method']}',
                                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                              Text(
                                  '${tr('Received')} ${num2(p['amount'])} · ${tr('Allocated')} ${num2(p['allocated_amount'])} · ${tr('Available')} ${num2(free['${p['id']}'])}',
                                  style: muted),
                            ]),
                          ),
                          IconButton(
                            tooltip: tr('Edit'),
                            icon: const Icon(Lucide.pencil, size: 16),
                            onPressed: busy
                                ? null
                                : () => setState(() {
                                      editing = '${p['id']}';
                                      editAmount.text = '${p['amount']}';
                                      editNote.text = '${p['notes'] ?? ''}';
                                      editDate = '${p['txn_date'] ?? riyadhToday()}'.substring(0, 10);
                                    }),
                          ),
                          IconButton(
                            tooltip: tr('Delete'),
                            icon: Icon(Lucide.trash2, size: 16, color: toNum(p['allocated_amount']) > 0 ? null : AppColors.danger),
                            onPressed: busy || toNum(p['allocated_amount']) > 0
                                ? null
                                : () async {
                                    if (!await confirm(context, 'Delete payment receipt?',
                                        message: 'Remove this customer payment and recalculate the customer balance. Allocation history remains retained.',
                                        ok: 'Delete',
                                        danger: true)) {
                                      return;
                                    }
                                    await _run(() async {
                                      await Books.payments.remove(p['id']);
                                    }, 'Receipt deleted');
                                  },
                          ),
                        ]),
                        if (editing == '${p['id']}') ...[
                          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                            Expanded(
                                child: Labeled(tr('Receipt amount'),
                                    child: TextField(controller: editAmount, keyboardType: const TextInputType.numberWithOptions(decimal: true)))),
                            const SizedBox(width: 8),
                            Expanded(
                                child:
                                    Labeled(tr('Payment date'), child: DateField(label: '', value: editDate, onChanged: (v) => setState(() => editDate = v)))),
                          ]),
                          Labeled(tr('Receipt note'), child: TextField(controller: editNote)),
                          const SizedBox(height: 10),
                          Row(children: [
                            Expanded(child: OutlinedButton(onPressed: busy ? null : () => setState(() => editing = null), child: Text(tr('Cancel')))),
                            const SizedBox(width: 8),
                            Expanded(
                              child: FilledButton(
                                onPressed: busy
                                    ? null
                                    : () => _run(() async {
                                          final a = parseNum(editAmount.text) ?? 0;
                                          if (a <= 0) throw Exception(tr('Enter a positive receipt amount'));
                                          if (a < toNum(p['allocated_amount'])) throw Exception(tr('The amount cannot be less than what is already allocated'));
                                          await Books.payments.change(p['id'], {'amount': a, 'txn_date': editDate, 'notes': editNote.text.trim()});
                                          editing = null;
                                        }, 'Receipt updated'),
                                child: Text(tr('Save receipt')),
                              ),
                            ),
                          ]),
                        ],
                      ]),
                    ),
                  const SizedBox(height: 22),
                  Text(tr('Allocation history'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                  if (allocations.isEmpty)
                    Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(tr('No advance allocations recorded.'), style: muted)),
                  for (final a in allocations)
                    Container(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      decoration: line,
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(
                                '${tr('Invoice')} #${sales.where((s) => s['id'] == a['sale_id']).firstOrNull?['invoice_number'] ?? _short(a['sale_id'])} · ${sar(a['amount'])}',
                                style: const TextStyle(fontSize: 14)),
                            Text('${a['note'] ?? ''} · ${fmtDateTime(a['created_at'])}', style: muted),
                            if (a['reversed_at'] != null) Text('${a['reversal_note'] ?? ''}', style: muted),
                          ]),
                        ),
                        const SizedBox(width: 8),
                        if (a['reversed_at'] != null)
                          TonePill(tr('Reversed'), AppColors.muted, filled: true)
                        else
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 34), padding: const EdgeInsets.symmetric(horizontal: 10)),
                            onPressed: busy
                                ? null
                                : () async {
                                    if (!await confirm(context, 'Reverse advance allocation?',
                                        message: 'Restore ${sar(a['amount'])} to this receipt and the invoice due. Customer net balance stays unchanged.',
                                        ok: 'Reverse allocation')) {
                                      return;
                                    }
                                    await _run(
                                        () async => await db
                                            .rpc('pos_reverse_advance', params: {'_allocation': a['id'], '_note': 'Reversed by customer advance manager'}),
                                        'Allocation reversed');
                                  },
                            icon: const Icon(Lucide.undo2, size: 13),
                            label: Text(tr('Reverse'), style: const TextStyle(fontSize: 12)),
                          ),
                      ]),
                    ),
                ]),
    );
  }
}
