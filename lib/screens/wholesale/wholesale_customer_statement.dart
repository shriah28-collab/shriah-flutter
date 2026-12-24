part of 'wholesale_screen.dart';

/// customer-statement-ledger.ts
List<Map<String, dynamic>> customerStatementLedger(double opening, List<Map<String, dynamic>> sales, List<Map<String, dynamic>> payments) {
  final items = <Map<String, dynamic>>[];
  for (final s in sales) {
    if (s['is_deleted'] == true || s['status'] == 'cancelled') continue;
    items.add({
      'key': 'sale:${s['id']}',
      'ts': '${s['created_at']}',
      'label': 'Sale #${s['invoice_number']}',
      'sub': 'Paid ${toNum(s['paid_amount']).toStringAsFixed(2)} · Due ${toNum(s['due_amount']).toStringAsFixed(2)}',
      'debit': toNum(s['total']),
      'credit': 0
    });
    if (toNum(s['paid_amount']) > 0) {
      items.add({
        'key': 'sale-payment:${s['id']}',
        'ts': '${s['created_at']}',
        'label': 'Sale payment',
        'sub': 'Via ${s['payment_method']}',
        'debit': 0,
        'credit': toNum(s['paid_amount'])
      });
    }
  }
  for (final s in sales) {
    // Goods that came back and lowered this bill.
    if (s['is_deleted'] == true || s['status'] == 'cancelled' || !(toNum(s['returned_amount']) > 0)) continue;
    items.add({
      'key': 'returned:${s['id']}',
      'ts': '${s['updated_at'] ?? s['created_at']}',
      'label': 'Sales Return',
      'sub': 'Sale #${s['invoice_number']}',
      'debit': 0,
      'credit': toNum(s['returned_amount'])
    });
  }
  for (final p in payments) {
    if (p['kind'] == 'sale_partial') continue;
    items.add({
      'key': 'payment:${p['id']}',
      'ts': '${p['created_at']}',
      'label': paymentMeaning(p['kind'], p['method']).label,
      'sub': p['notes'] ?? 'via ${p['method']}',
      'debit': 0,
      'credit': p['kind'] == 'payment_in' ? unallocatedPaymentAmount(p) : toNum(p['amount']),
    });
  }
  // stable sort by ts
  final idx = {for (var i = 0; i < items.length; i++) items[i]: i};
  items.sort((a, b) {
    final c = '${a['ts']}'.compareTo('${b['ts']}');
    return c != 0 ? c : idx[a]!.compareTo(idx[b]!);
  });
  var bal = (opening * 100).round();
  for (final it in items) {
    bal += (toNum(it['debit']) * 100).round() - (toNum(it['credit']) * 100).round();
    it['balance'] = bal / 100;
  }
  return items;
}

/// Statement pop-up (pos-customer-statement.tsx).
class CustomerStatement extends StatefulWidget {
  final Map<String, dynamic> customer;
  final SdPerms sd;
  const CustomerStatement({super.key, required this.customer, required this.sd});
  @override
  State<CustomerStatement> createState() => _CustomerStatementState();
}

class _CustomerStatementState extends State<CustomerStatement> {
  final _k = GlobalKey<AsyncBodyState>();
  late Map<String, dynamic> c = widget.customer;
  (PosBalance, List<Map<String, dynamic>>)? _last;

  Future<(PosBalance, List<Map<String, dynamic>>)> _load() async {
    final r = await Future.wait<dynamic>([fetchCustomerBalance('${c['id']}'), _fetchLedger(c)]);
    return _last = (r[0] as PosBalance, r[1] as List<Map<String, dynamic>>);
  }

  Future<void> _pdf() async {
    final d = _last;
    if (d == null) return;
    final (b, ledger) = d;
    try {
      await sharePdf(
          'statement-${'${c['name']}'.replaceAll(RegExp(r'[^\w-]+'), '_')}-${riyadhToday()}.pdf',
          [
            pdfHeader('Customer Statement', subtitle: '${c['name']}${c['phone'] != null ? ' · ${c['phone']}' : ''}', branch: 'Wholesale'),
            pdfTable([
              'Date',
              'Details',
              'Note',
              'Debit',
              'Credit',
              'Balance'
            ], [
              ['', 'Opening balance', '', '', '', xMoney(b.opening)],
              for (final e in ledger)
                [
                  fmtDate(e['ts']),
                  '${e['label']}',
                  '${e['sub'] ?? ''}',
                  toNum(e['debit']) > 0 ? xMoney(e['debit']) : '',
                  toNum(e['credit']) > 0 ? xMoney(e['credit']) : '',
                  xMoney(e['balance'])
                ],
            ], right: {
              3,
              4,
              5
            }, widths: {
              0: 1.2,
              1: 1.6,
              2: 2.2,
              3: 1.1,
              4: 1.1,
              5: 1.2
            }),
            pdfSummary([
              ['Opening', xMoney(b.opening)],
              ['Total sales', xMoney(b.totalSales)],
              ['Total paid', xMoney(b.totalPaid)],
              ['Current due', xMoney(b.currentDue)]
            ]),
          ],
          text: 'Statement · ${c['name']}');
    } catch (e) {
      toastError(e);
    }
  }

  Future<void> _editOpening() async {
    final old = toNum(c['opening_due']).toDouble();
    final value = TextEditingController(text: '${c['opening_due'] ?? 0}'), note = TextEditingController();
    final go = await showDialog<bool>(
      context: context,
      builder: (d) => SheetDialog(
        title: Text(tr('Edit opening balance')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Labeled(tr('Opening balance (SAR)'), child: TextField(controller: value, keyboardType: const TextInputType.numberWithOptions(decimal: true))),
            Labeled(tr('Note (optional)'),
                child: TextField(controller: note, minLines: 2, maxLines: 4, decoration: InputDecoration(hintText: tr('Reason for adjustment')))),
            Container(
              margin: const EdgeInsets.only(top: 12),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
              decoration: BoxDecoration(color: AppColors.soft.withValues(alpha: .4), borderRadius: BorderRadius.circular(12)),
              child: Text(tr('Ledger entries stay unchanged. Current due will recalculate as: opening + sales due − payments in.'),
                  style: TextStyle(fontSize: 12, color: AppColors.muted)),
            ),
          ]),
        ),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(d, false), child: Text(tr('Cancel'))),
          FilledButton(
            onPressed: () {
              final n = parseNum(value.text.trim());
              if (n == null || n < 0) return toast('Enter a valid opening balance', error: true);
              Navigator.pop(d, true);
            },
            child: Text(tr('Save')),
          ),
        ],
      ),
    );
    if (go != true || !mounted) return;
    final next = double.parse(value.text.trim());
    if (next == old) return;
    if (!await confirm(context, 'Update opening balance?',
        message:
            'Change from SAR ${old.toStringAsFixed(2)} to SAR ${next.toStringAsFixed(2)}. ${tr('Ledger history stays intact; only the base balance changes.')}',
        ok: 'Update',
        tone: ConfirmTone.warning)) {
      return;
    }
    try {
      await db.from('pos_customers').update({'opening_due': next}).eq('id', c['id']).select('id').single();
      await _logOpening(c['id'], old, next, note.text.trim().isEmpty ? null : note.text.trim());
      toast('Opening balance updated');
      safeSet(() => c = {...c, 'opening_due': next});
      _k.currentState?.reload();
    } catch (e) {
      showActionError(e);
    }
  }

  Widget _stat(String l, double v, {Color? color, bool strong = false}) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
          decoration: BoxDecoration(
              color: strong ? AppColors.primary.withValues(alpha: .05) : AppColors.card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border)),
          child: Column(children: [
            SmallCaps(l),
            const SizedBox(height: 2),
            Text(num2(v), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: color))
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final line = BoxDecoration(border: Border(top: BorderSide(color: AppColors.border)));
    final a = AppSession.instance.access!;
    return Scaffold(
      appBar: SheetBar(
        title: Row(children: [
          Icon(Lucide.fileText, size: 17, color: AppColors.primary),
          const SizedBox(width: 8),
          Flexible(child: Text('${c['name']} ${tr('statement')}', maxLines: 1, overflow: TextOverflow.ellipsis))
        ]),
        actions: [
          IconButton(
              tooltip: tr('Statement PDF'),
              visualDensity: VisualDensity.compact,
              icon: Icon(Lucide.download, size: 17, color: AppColors.muted),
              onPressed: _pdf)
        ],
      ),
      bottomNavigationBar: Container(
        padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + MediaQuery.paddingOf(context).bottom),
        decoration: BoxDecoration(color: AppColors.soft.withValues(alpha: .25), border: Border(top: BorderSide(color: AppColors.border))),
        child: Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              key: const Key('stmt-payin'),
              onPressed: () async {
                if (await paymentInDialog(context, widget.sd, customer: c)) _k.currentState?.reload();
              },
              icon: const Icon(Lucide.wallet, size: 16),
              label: Text(tr('Payment In')),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton.icon(
              style: solidButton(_green),
              onPressed: () {
                final d = _last;
                if (d != null) shareStatementPicture(context, c, d.$1, d.$2);
              },
              icon: const Icon(Lucide.messageCircle, size: 16),
              label: FitText(tr('Share statement')),
            ),
          ),
        ]),
      ),
      body: AsyncBody<(PosBalance, List<Map<String, dynamic>>)>(
        key: _k,
        load: _load,
        builder: (context, d, reload) {
          final (b, ledger) = d;
          final newest = ledger.reversed.toList();
          return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 20), children: [
            Row(children: [
              _stat('Opening', b.opening),
              const SizedBox(width: 8),
              _stat('Total paid', b.totalPaid, color: _green),
              const SizedBox(width: 8),
              _stat('Current due', b.currentDue, color: b.currentDue > 0 ? _rose : _green, strong: true),
            ]),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () async {
                await showCustomerAdvances(context, c);
                reload();
              },
              icon: const Icon(Lucide.wallet, size: 16),
              label: Text(tr('Customer advances')),
            ),
            BoxCard(padding: EdgeInsets.zero, children: [
              const Padding(padding: EdgeInsets.fromLTRB(12, 9, 12, 8), child: Row(children: [Expanded(child: SmallCaps('Activity')), SmallCaps('Balance')])),
              Container(
                padding: const EdgeInsets.fromLTRB(12, 4, 6, 4),
                decoration: line,
                constraints: const BoxConstraints(minHeight: 40),
                child: Row(children: [
                  Expanded(child: Text(tr('Opening balance'), style: TextStyle(fontSize: 14, color: AppColors.muted))),
                  Text(sar(b.opening), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                  if (a.isAdmin || a.isManager)
                    IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: tr('Edit opening balance'),
                        icon: const Icon(Lucide.pencil, size: 14),
                        onPressed: _editOpening)
                  else
                    const SizedBox(width: 6),
                ]),
              ),
              if (ledger.isEmpty)
                Container(
                    padding: const EdgeInsets.all(24),
                    decoration: line,
                    child: Text(tr('No activity yet'), textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: AppColors.muted))),
              MoreRows(
                  count: newest.length,
                  row: (i) {
                    final e = newest[i];
                    return InkWell(
                      onTap: '${e['key']}'.startsWith('sale:')
                          ? () async {
                              if (await showSaleDetail(context, '${e['key']}'.substring(5))) reload();
                            }
                          : null,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: line,
                        child: Row(children: [
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('${e['label']}',
                                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                              Text('${fmtDate(e['ts'])} · ${e['sub']}',
                                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                            ]),
                          ),
                          const SizedBox(width: 8),
                          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                            if (toNum(e['debit']) > 0)
                              Text('+${num2(e['debit'])}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _rose)),
                            if (toNum(e['credit']) > 0)
                              Text('-${num2(e['credit'])}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _green)),
                            Text('${tr('Bal')} ${num2(e['balance'])}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                          ]),
                        ]),
                      ),
                    );
                  }),
            ]),
          ]);
        },
      ),
    );
  }
}
