part of 'sales_return_screen.dart';

class _SalesReturnWizardState extends State<SalesReturnWizard> {
  Map<String, dynamic>? customer, sale;
  List<Map<String, dynamic>> sales = [];
  List<_Line> lines = [];
  PosBalance? balance;
  String refundType = 'due_reduction';
  final notes = TextEditingController();
  bool busy = false;
  double returnedBefore = 0;
  String requestId = uuidV4(); // one return, one number: sending it twice is still one return

  /// Loads for a tap: one at a time, and a failure is said instead of nothing happening.
  Future<void> _run(Future<void> Function() work) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await work();
    } catch (e) {
      toastError(e);
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _pickCustomer() => _run(() async {
        final c = await pickCustomer(context, allowAdd: false);
        if (c == null || !mounted) return;
        setState(() {
          customer = c;
          balance = null;
          sales = [];
          sale = null;
          lines = [];
        });
        final r = rows(await db
            .from('shop_sales')
            .select('id,invoice_number,created_at,subtotal,discount,total,paid_amount,due_amount,status,items')
            .eq('customer_id', c['id'])
            .eq('is_deleted', false)
            .not('status', 'in', '(fully_returned,cancelled)')
            .order('created_at', ascending: false)
            .limit(200));
        final b = await fetchCustomerBalance('${c['id']}');
        if (mounted) {
          setState(() {
            sales = r;
            balance = b;
          });
        }
      });

  Future<void> _pickSale(Map<String, dynamic> s) => _run(() async {
        final ret = <String, double>{};
        final before = rows(await db.from('sales_returns').select('return_value').eq('sale_id', s['id']));
        for (final x in rows(await db.from('sale_returned_qty_v').select('item_key,returned_qty').eq('sale_id', s['id']))) {
          ret['${x['item_key']}'] = toNum(x['returned_qty']).toDouble();
        }
        if (!mounted) return;
        setState(() {
          sale = s;
          returnedBefore = sumSar(before.map((x) => x['return_value']));
          requestId = uuidV4();
          lines = [
            for (final it in (s['items'] as List? ?? []))
              _Line('${it['product_id'] ?? it['name']}', it['product_id']?.toString(), '${it['name']}', toNum(it['qty']).toDouble(),
                  ret['${it['product_id'] ?? it['name']}'] ?? 0, toNum(it['free_qty']).toDouble(), toNum(it['price']).toDouble()),
          ];
        });
      });

  double get gross => sumSar(lines.map((l) => l.value));
  double get value => gross <= 0 && totalQty <= 0
      ? 0
      : returnNet(
          gross: gross,
          subtotal: toNum(sale?['subtotal']),
          total: toNum(sale?['total']),
          returnedBefore: returnedBefore,
          lastPieces: lines.every((l) => l.qty + l.already >= l.sold));
  double get totalQty => lines.fold(0, (s, l) => s + l.qty);
  bool get canSubmit => totalQty > 0 && lines.every((l) => l.qty == 0 || (l.qty > 0 && l.qty <= l.sold - l.already && l.reason.isNotEmpty));

  Future<void> _submit() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final items = [
        for (final l in lines.where((l) => l.qty > 0)) {'product_id': l.productId, 'name': l.name, 'qty': l.qty, 'price': l.price, 'reason': l.reason},
      ];
      final tally = <String, double>{};
      for (final l in items) {
        tally['${l['reason']}'] = (tally['${l['reason']}'] ?? 0) + toNum(l['qty']);
      }
      final header = (tally.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
      await db.rpc('process_sales_return', params: {
        '_sale_id': sale!['id'],
        '_items': items,
        '_refund_type': refundType,
        '_notes': notes.text.trim().isEmpty ? null : notes.text.trim(),
        '_reason': header,
        '_request': requestId
      });
      toast('Sales return recorded');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      showActionError(e);
    }
    if (mounted) setState(() => busy = false);
  }

  int step = 1;

  Widget _who() {
    final c = customer;
    if (c == null) {
      return DottedBox(
        child: InkWell(
          key: const Key('sr-customer'),
          onTap: _pickCustomer,
          child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
              child: Row(children: [
                Icon(Lucide.search, size: 16, color: AppColors.muted),
                const SizedBox(width: 8),
                Expanded(child: Text(tr('Pick a customer…'), style: TextStyle(fontSize: 14, color: AppColors.muted)))
              ])),
        ),
      );
    }
    final due = balance?.currentDue ?? 0;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
          color: _green.withValues(alpha: .08), borderRadius: BorderRadius.circular(16), border: Border.all(color: _green.withValues(alpha: .45))),
      child: Row(children: [
        const Icon(Lucide.circleCheck, size: 18, color: _green),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${c['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(height: 3),
            if (balance != null) TonePill('${tr('Due')}: ${sar(due)}', due > 0 ? _red : _green),
          ]),
        ),
        TextButton(onPressed: _pickCustomer, child: Text(tr('Change'))),
      ]),
    );
  }

  List<Widget> _stepOne() =>
      [Text(tr('Select the customer who is returning items.'), style: TextStyle(fontSize: 12, color: AppColors.muted)), const SizedBox(height: 12), _who()];

  List<Widget> _stepTwo() => [
        Text('${tr('Pick the invoice being returned for')} ${customer!['name']}.', style: TextStyle(fontSize: 12, color: AppColors.muted)),
        const SizedBox(height: 6),
        if (sales.isEmpty)
          Padding(
              padding: const EdgeInsets.all(24),
              child:
                  Text(tr('No returnable invoices for this customer.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: AppColors.muted))),
        for (final s in sales)
          Panel(
            margin: const EdgeInsets.symmetric(vertical: 3),
            padding: const EdgeInsets.all(12),
            borderColor: sale?['id'] == s['id'] ? AppColors.primary : null,
            onTap: () async {
              try {
                await _pickSale(s);
                safeSet(() => step = 3);
              } catch (e) {
                toastError(e);
              }
            },
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('INV-${s['invoice_number']}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                  Text('${fmtDateTime(s['created_at'])} · ${(s['items'] as List? ?? []).length} ${tr('items')}',
                      style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  if (s['status'] == 'partially_returned')
                    Padding(padding: const EdgeInsets.only(top: 4), child: TonePill(tr('Partial Return'), _amber, filled: true)),
                ]),
              ),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(sar(s['total']), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                if (toNum(s['due_amount']) > 0) Text('${tr('Due')} ${sar(s['due_amount'])}', style: const TextStyle(fontSize: 12, color: _red)),
              ]),
            ]),
          ),
      ];

  Widget _lineBox(int i, _Line l) {
    final max = l.sold - l.already;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: i == 0 ? null : BoxDecoration(border: Border(top: BorderSide(color: AppColors.border))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(l.name, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
        const SizedBox(height: 2),
        Text('${tr('Sold')} ${num2(l.sold)} · ${tr('Returned')} ${num2(l.already)} · ${tr('Available')} ${num2(max)} · ${sar(l.price)}',
            style: TextStyle(fontSize: 12, color: AppColors.muted)),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            flex: 10,
            child: Labeled(
              tr('Return Qty'),
              child: TextFormField(
                key: ValueKey('sr-qty-${l.key}-$i'),
                enabled: max > 0,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: numInput,
                decoration: InputDecoration(
                    hintText: '0',
                    enabledBorder: l.qty > max ? OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _red)) : null),
                onChanged: (v) => setState(() => l.qty = parseNum(v) ?? 0),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 14,
            child: Labeled(tr('Reason'),
                child: IgnorePointer(
                    ignoring: l.qty == 0,
                    child: Opacity(
                        opacity: l.qty == 0 ? .5 : 1,
                        child: SelectBox(
                            value: l.reason,
                            hint: 'Reason',
                            options: [for (final r in returnReasons) (r, r)],
                            onChanged: (v) => setState(() => l.reason = v))))),
          ),
        ]),
        if (l.qty > max)
          Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('${tr('You can return at most')} ${num2(max)}', style: const TextStyle(fontSize: 12, color: _red)))
        else if (l.qty > 0)
          Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('${tr('Line')}: ${sar(l.value)}', textAlign: TextAlign.right, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
      ]),
    );
  }

  Widget _option(String k, IconData i, Color c, String title, String sub) {
    final on = refundType == k;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => refundType = k),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
              color: on ? AppColors.primary.withValues(alpha: .1) : AppColors.card,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: on ? AppColors.primary : AppColors.border)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(i, size: 16, color: c),
            const SizedBox(height: 4),
            Text(tr(title), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            Text(tr(sub), style: TextStyle(fontSize: 12, color: AppColors.muted))
          ]),
        ),
      ),
    );
  }

  List<Widget> _stepThree() {
    final oldBal = balance?.currentDue ?? 0;
    final p = returnPreview(oldBalance: oldBal, value: value, saleDue: sale?['due_amount'], cash: refundType == 'cash');
    return [
      Panel(
        margin: EdgeInsets.zero,
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Align(alignment: AlignmentDirectional.centerStart, child: const SmallCaps('Returning')),
          Text('${customer!['name']} · INV-${sale!['invoice_number']}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
          Text('${tr('Current balance')}: ${sar(oldBal)}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
        ]),
      ),
      BoxCard(padding: EdgeInsets.zero, children: [for (final (i, l) in lines.indexed) _lineBox(i, l)]),
      const SizedBox(height: 14),
      Align(alignment: AlignmentDirectional.centerStart, child: const SmallCaps('Settlement')),
      const SizedBox(height: 6),
      IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _option('due_reduction', Lucide.wallet, AppColors.primary, 'Adjust Customer Due', 'Reduce outstanding balance'),
          const SizedBox(width: 8),
          _option('cash', Lucide.coins, _green, 'Cash Refund', 'Pay customer immediately'),
        ]),
      ),
      Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: AppColors.primary.withValues(alpha: .04),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.primary.withValues(alpha: .3))),
        child: Column(children: [
          if (gross - value > .004) KV('Discount share', '− ${sar(diffSar(gross, value))}'),
          KV('Return Value', sar(value), bold: true),
          KV('Old Balance', sar(oldBal)),
          KV('New Balance', sar(p.newBalance), bold: true, color: p.newBalance < 0 ? _red : null),
          if (p.cashOut > 0)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                  color: _green.withValues(alpha: .08), borderRadius: BorderRadius.circular(12), border: Border.all(color: _green.withValues(alpha: .4))),
              child: KV('Cash out to customer', sar(p.cashOut), bold: true, color: _green),
            ),
        ]),
      ),
      const SizedBox(height: 12),
      TextField(controller: notes, minLines: 2, maxLines: 4, decoration: InputDecoration(hintText: tr('Notes (optional)'))),
    ];
  }

  @override
  void dispose() {
    notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: SheetBar(
            title: Row(children: [
          const Icon(Lucide.undo2, size: 16, color: _red),
          const SizedBox(width: 8),
          Flexible(child: Text(tr('New Sales Return'), maxLines: 1, overflow: TextOverflow.ellipsis)),
          const Spacer(),
          TonePill('${tr('Step')} $step ${tr('of')} 3', AppColors.muted)
        ])),
        body: ListView(
            key: ValueKey(step),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
            children: step == 1
                ? _stepOne()
                : step == 2
                    ? _stepTwo()
                    : _stepThree()),
        bottomNavigationBar: Container(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + MediaQuery.paddingOf(context).bottom),
          decoration: BoxDecoration(color: AppColors.soft.withValues(alpha: .25), border: Border(top: BorderSide(color: AppColors.border))),
          child: Row(children: [
            if (step == 1)
              OutlinedButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel')))
            else
              OutlinedButton.icon(onPressed: busy ? null : () => setState(() => step--), icon: const Icon(Lucide.arrowLeft, size: 16), label: Text(tr('Back'))),
            const SizedBox(width: 8),
            Expanded(
              child: step == 3
                  ? FilledButton.icon(
                      key: const Key('sr-submit'),
                      onPressed: canSubmit && !busy ? _submit : null,
                      icon: const Icon(Lucide.check, size: 16),
                      label: Text(tr('Confirm Return')))
                  : FilledButton(
                      key: const Key('sr-next'),
                      onPressed: (step == 1 ? customer == null || balance == null : sale == null) ? null : () => setState(() => step++),
                      child: Text(tr(step == 1 ? 'Next' : 'Continue'))),
            ),
          ]),
        ),
      );
}
