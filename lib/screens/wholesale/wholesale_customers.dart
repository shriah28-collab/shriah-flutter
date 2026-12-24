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
                                        danger: true)) return;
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
                                        ok: 'Reverse allocation')) return;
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

// ---------------- Payment and Customer tabs ----------------
class PaymentsTab extends StatelessWidget {
  final SdPerms sd;
  final Future<void> Function([Map<String, dynamic>?]) onPaymentIn;
  const PaymentsTab({super.key, required this.sd, required this.onPaymentIn});
  @override
  Widget build(BuildContext context) => CustomersTab(
        sd: sd,
        top: Panel(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('Record customer payment'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                Text(tr('Apply a payment against open dues or as advance.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ]),
            ),
            const SizedBox(width: 10),
            FilledButton.icon(
                key: const Key('payments-payin'), onPressed: () => onPaymentIn(), icon: const Icon(Lucide.wallet, size: 16), label: Text(tr('Payment In'))),
          ]),
        ),
      );
}

class CustomersTab extends StatefulWidget {
  final SdPerms sd;
  final Widget? top;
  const CustomersTab({super.key, required this.sd, this.top});
  @override
  State<CustomersTab> createState() => _CustomersTabState();
}

class _CustomersTabState extends State<CustomersTab> {
  final _k = GlobalKey<AsyncBodyState>();
  String q = '';

  Future<(List<Map<String, dynamic>>, Map<String, double>)> _load() async {
    final r = await Future.wait<dynamic>([
      fetchAllRows(() => db
          .from('pos_customers')
          .select('id,name,phone,alias,opening_due,notes,is_active,created_at,tags')
          .eq('is_active', true)
          .eq('is_deleted', false)
          .order('name')
          .order('id')),
      posDueMap(),
    ]);
    return (rows(r[0]), r[1] as Map<String, double>);
  }

  Future<void> _add() async {
    if (!widget.sd.can('allow_customer_create')) return toast('You do not have permission to add customers', error: true);
    if (await addCustomerDialog(context) != null) _k.currentState?.reload();
  }

  Future<void> _pay([Map<String, dynamic>? c]) async {
    if (await paymentInDialog(context, widget.sd, customer: c)) _k.currentState?.reload();
  }

  Widget _header(List<Map<String, dynamic>> all, Map<String, double> due) {
    final owing = [
      for (final c in all)
        if ((due['${c['id']}'] ?? 0) > 0) due['${c['id']}']!
    ];
    final sum = owing.fold<double>(0, (a, b) => a + b);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (widget.top != null) widget.top!,
      Row(children: [
        Expanded(child: IconStat(Lucide.users, 'Customers', '${all.length}')),
        const SizedBox(width: 8),
        Expanded(child: IconStat(Lucide.circleAlert, 'With due', '${owing.length}', tone: owing.isEmpty ? null : _rose)),
        const SizedBox(width: 8),
        Expanded(child: IconStat(Lucide.wallet, 'Total due', sar(sum), tone: sum > 0 ? _rose : null)),
      ]),
      const SizedBox(height: 12),
      TextField(
          key: const Key('cust-filter'),
          decoration: InputDecoration(hintText: tr('Search by name, phone or alias…')),
          onChanged: (v) => setState(() => q = v.trim().toLowerCase())),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
            child:
                FilledButton.icon(key: const Key('cust-add'), onPressed: _add, icon: const Icon(Lucide.userPlus, size: 16), label: Text(tr('Add customer')))),
        const SizedBox(width: 8),
        Expanded(
            child:
                OutlinedButton.icon(key: const Key('cust-payin'), onPressed: _pay, icon: const Icon(Lucide.wallet, size: 16), label: Text(tr('Payment In')))),
      ]),
      const SizedBox(height: 10),
    ]);
  }

  @override
  Widget build(BuildContext context) => AsyncBody<(List<Map<String, dynamic>>, Map<String, double>)>(
        key: _k,
        load: _load,
        builder: (context, d, reload) {
          final (all, due) = d;
          final list = all.where((c) => q.isEmpty || '${c['name']} ${c['phone'] ?? ''} ${c['alias'] ?? ''}'.toLowerCase().contains(q)).toList();
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 90),
            itemCount: list.isEmpty ? 2 : list.length + 1,
            itemBuilder: (c, i) => i == 0
                ? _header(all, due)
                : list.isEmpty
                    ? Panel(
                        padding: const EdgeInsets.all(36),
                        onTap: _add,
                        child: Text('${tr('No customers match.')} ${tr('Add a new customer')}.',
                            textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: AppColors.muted)))
                    : _row(i - 1, list[i - 1], due['${list[i - 1]['id']}'] ?? 0),
          );
        },
      );

  Widget _row(int i, Map<String, dynamic> x, double due) {
    final tags = (x['tags'] as List? ?? []);
    return Panel(
      key: Key('cust-row-$i'),
      padding: const EdgeInsets.all(12),
      onTap: () async {
        await openCustomer(context, x, widget.sd);
        _k.currentState?.reload();
      },
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: .1), borderRadius: BorderRadius.circular(12)),
            child: Icon(Lucide.users, size: 19, color: AppColors.primary)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${x['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
            Text('${x['phone'] ?? '—'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 4, children: [
              TonePill('${tr('Due')} SAR ${due.toStringAsFixed(2)}', due > 0 ? _rose : _green),
              if (tags.contains('vip')) const TonePill('VIP', _amber),
              if (tags.contains('blocked')) TonePill(tr('Blocked'), _rose),
            ]),
          ]),
        ),
      ]),
    );
  }
}

/// Opens the customer pop-up, then whatever was chosen in it.
Future<void> openCustomer(BuildContext context, Map<String, dynamic> customer, SdPerms sd) async {
  final r = await pushSheet<(String, Map<String, dynamic>)>(context, (_) => _CustomerDetails('${customer['id']}', sd));
  if (r == null || !context.mounted) return;
  final (what, c) = r;
  switch (what) {
    case 'pay':
      await paymentInDialog(context, sd, customer: c);
    case 'statement':
      await pushSheet<void>(context, (_) => CustomerStatement(customer: c, sd: sd));
    case 'sale':
      await openPos(context, 'sale', initial: {'partyName': c['name'], 'partyMobile': c['phone'], 'customer': c});
  }
}

const _tags = [('vip', 'VIP', _amber), ('cash', 'Cash Customer', _green), ('credit', 'Credit Customer', Color(0xFF0369A1)), ('blocked', 'Blocked', _rose)];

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
        message: 'The customer will be moved to the recycle bin. Existing sales and payments remain unchanged.', ok: 'Delete', danger: true)) return;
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
