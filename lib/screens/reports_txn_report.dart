part of 'reports_screen.dart';

class TxnReport extends StatefulWidget {
  final ReportData d;
  final String from, to;
  final bool Function(dynamic) inRange;
  const TxnReport({super.key, required this.d, required this.from, required this.to, required this.inRange});
  @override
  State<TxnReport> createState() => _TxnReportState();
}

class _TxnReportState extends State<TxnReport> {
  String mode = 'category';
  final cats = <String>{}, types = <String>{}, shopIds = <String>{}, sources = <String>{};
  final sub = TextEditingController();

  @override
  void dispose() {
    sub.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.d, q = sub.text.trim().toLowerCase();
    final list = d.txns
        .where((t) =>
            widget.inRange(t['txn_date']) &&
            (cats.isEmpty || cats.contains('${t['category']}')) &&
            (types.isEmpty || types.contains('${t['type']}')) &&
            (shopIds.isEmpty || shopIds.contains('${t['shop_id']}')) &&
            (sources.isEmpty || sources.contains(or(t['source'], 'manual'))) &&
            (q.isEmpty || or(t['subcategory'], '').toLowerCase().contains(q)))
        .toList();
    double cin = 0, cout = 0;
    final g = <String, (String, double, double, int)>{};
    for (final t in list) {
      final a = toNum(t['amount']).toDouble();
      t['type'] == 'cash_in' ? cin += a : cout += a;
      final key = mode == 'category' ? '${t['category'] ?? 'Uncategorized'}' : '${t['shop_id'] ?? 'no-shop'}';
      final label = mode == 'category' ? '${t['category'] ?? 'Uncategorized'}' : d.shopName(t['shop_id']);
      final cur = g[key] ?? (label, 0.0, 0.0, 0);
      g[key] = (label, cur.$2 + (t['type'] == 'cash_in' ? a : 0), cur.$3 + (t['type'] == 'cash_in' ? 0 : a), cur.$4 + 1);
    }
    final groups = g.values.toList()..sort((a, b) => (b.$2 + b.$3).compareTo(a.$2 + a.$3));
    final allCats = d.txns.map((t) => '${t['category'] ?? ''}').where((c) => c.isNotEmpty).toSet().toList()..sort();
    void re() => setState(() {});
    String type(Map t) => tr(txnLabels[t['type']] ?? '${t['type']}');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      repTabs(const [('category', 'Category Wise'), ('shop', 'Shop Wise')], mode, (v) => setState(() => mode = v)),
      BoxCard(children: [
        MultiPick('Category', [for (final c in allCats) (c, c)], cats, re),
        const Align(alignment: Alignment.centerLeft, child: SmallCaps('Sub-category')),
        const SizedBox(height: 4),
        TextField(controller: sub, decoration: InputDecoration(hintText: tr('Any')), onChanged: (_) => re()),
        const SizedBox(height: 10),
        MultiPick('Shop', [for (final s in d.shops) ('${s['id']}', '${s['name']}')], shopIds, re, hint: 'All shops'),
        MultiPick('Type', [for (final t in txnLabels.entries) (t.key, tr(t.value))], types, re),
        MultiPick('Source', [('manual', tr('Manual')), ('warehouse', tr('Warehouse')), ('shop', tr('Shop'))], sources, re),
      ]),
      const SizedBox(height: 4),
      ExportBar(RepExport(
          'Transactions Report',
          '${widget.from} → ${widget.to} · ${list.length} txns',
          [('Total Cash In', cin), ('Total Cash Out', cout), ('Net Balance', cin - cout)],
          const ['Date', 'Type', 'Category', 'Sub-category', 'Shop', 'Source', 'Notes', 'Amount'],
          [
            for (final t in list)
              [
                '${t['txn_date']}',
                txnLabels[t['type']] ?? '${t['type']}',
                or(t['category'], '—'),
                or(t['subcategory'], ''),
                d.shopName(t['shop_id']),
                or(t['source'], 'manual'),
                or(t['notes'], ''),
                toNum(t['amount'])
              ],
          ],
          rightFrom: 7)),
      RepStats([
        stat('Cash In', cin, AppColors.success),
        stat('Cash Out', cout, AppColors.danger),
        stat('Net', cin - cout, cin - cout < 0 ? AppColors.danger : AppColors.success)
      ], per: 3),
      RepTable(
        title: mode == 'category' ? 'By Category' : 'By Shop',
        headers: [mode == 'category' ? 'Category' : 'Shop', 'Txns', 'In', 'Out', 'Net'],
        rows: [
          for (final x in groups)
            (cells: [x.$1, '${x.$4}', sar(x.$2), sar(x.$3), sar(x.$2 - x.$3)], colors: const [null, null, AppColors.success, AppColors.danger], onTap: null)
        ],
      ),
      RepTable(
        title: 'Transactions',
        headers: const ['Date', 'Type', 'Category', 'Shop', 'Amount'],
        rightFrom: 4,
        empty: 'No transactions.',
        rows: [
          for (final t in list)
            (
              cells: [
                '${t['txn_date']}',
                type(t),
                '${or(t['category'], '—')}${or(t['subcategory'], '').isEmpty ? '' : ' · ${t['subcategory']}'}',
                d.shopName(t['shop_id']),
                sar(t['amount'])
              ],
              colors: [null, t['type'] == 'cash_in' ? AppColors.success : AppColors.danger],
              onTap: () => showRecordSheet(
                  context,
                  txnLabels[t['type']] ?? '${t['type']}',
                  [
                    ('Date', fmtDate(t['txn_date'])),
                    ('Amount', sar(t['amount'])),
                    ('Category', or(t['category'], '')),
                    ('Sub-category', or(t['subcategory'], '')),
                    ('Shop', d.shopName(t['shop_id'])),
                    ('Source', or(t['source'], 'manual')),
                    ('Notes', or(t['notes'], '')),
                  ],
                  attachment: t['attachment_url']?.toString()),
            ),
        ],
      ),
    ]);
  }
}

class EmployeeReport extends StatefulWidget {
  final ReportData d;
  final String from, to;
  final bool Function(dynamic) inRange;
  final void Function(String from, String to) onRange;
  const EmployeeReport({super.key, required this.d, required this.from, required this.to, required this.inRange, required this.onRange});
  @override
  State<EmployeeReport> createState() => _EmployeeReportState();
}

class _EmployeeReportState extends State<EmployeeReport> {
  final shopIds = <String>{}, statuses = <String>{}, empIds = <String>{};

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    final fE = d.employeeEntries.where((e) => widget.inRange(e['txn_date'])).toList();
    final empRows = [
      for (final e in d.employees.where((e) => (shopIds.isEmpty || shopIds.contains('${e['shop_id']}')) && (empIds.isEmpty || empIds.contains('${e['id']}'))))
        () {
          final es = fE.where((x) => x['employee_id'] == e['id']);
          final given = es.where((x) => x['entry_type'] == 'given').fold<double>(0, (s, x) => s + toNum(x['amount']));
          final received = es.where((x) => x['entry_type'] == 'received').fold<double>(0, (s, x) => s + toNum(x['amount']));
          return {...e, 'given': given, 'received': received, 'balance': given - received, 'entries': es.toList()};
        }(),
    ].where((r) {
      if (statuses.isEmpty) return true;
      final b = toNum(r['balance']);
      return (statuses.contains('outstanding') && b > 0) || (statuses.contains('settled') && b.abs() < 0.01) || (statuses.contains('advance') && b < 0);
    }).toList();
    final given = empRows.fold<double>(0, (s, r) => s + toNum(r['given'])), received = empRows.fold<double>(0, (s, r) => s + toNum(r['received']));
    final outstanding = empRows.fold<double>(0, (s, r) => s + (toNum(r['balance']) > 0 ? toNum(r['balance']) : 0));
    void re() => setState(() {});
    final t = riyadhToday();
    String back(int n) => ymd(DateTime.parse(t).subtract(Duration(days: n)));
    final periods = {'today': (t, t), 'yesterday': (back(1), back(1)), 'weekly': (back(7), t), 'monthly': (back(30), t)};
    final period = periods.entries.where((p) => p.value == (widget.from, widget.to)).firstOrNull?.key ?? 'custom';
    String shop(Map r) => or(r['shop_name'], d.shopName(r['shop_id']));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      repTabs(const [('today', 'Today'), ('yesterday', 'Yesterday'), ('weekly', 'Weekly'), ('monthly', 'Monthly'), ('custom', 'Custom')], period, (v) {
        final p = periods[v];
        if (p != null) widget.onRange(p.$1, p.$2);
      }),
      BoxCard(children: [
        MultiPick('Employee', [for (final e in d.employees) ('${e['id']}', '${e['name']}')], empIds, re, hint: 'All employees'),
        MultiPick('Shop', [for (final s in d.shops) ('${s['id']}', '${s['name']}')], shopIds, re, hint: 'All shops'),
        MultiPick(
            'Status',
            [
              for (final s in const [('outstanding', 'Outstanding'), ('settled', 'Settled'), ('advance', 'Advance')]) (s.$1, tr(s.$2))
            ],
            statuses,
            re),
      ]),
      const SizedBox(height: 4),
      ExportBar(RepExport(
          'Employee Report',
          '${widget.from} → ${widget.to} · ${empRows.length} employees',
          [('Total Given', given), ('Total Received', received), ('Total Outstanding', outstanding)],
          const ['Employee', 'Shop', 'Entries', 'Given', 'Received', 'Balance'],
          [
            for (final r in empRows) ['${r['name']}', shop(r), (r['entries'] as List).length, r['given'], r['received'], r['balance']],
          ],
          rightFrom: 2)),
      RepStats([
        stat('Total Given', given, AppColors.danger),
        stat('Total Received', received, AppColors.success),
        stat('Total Outstanding', outstanding, AppColors.warning),
        countStat('Employees', empRows.length)
      ]),
      RepCard(
        title: 'Employees',
        child: Column(children: [
          if (empRows.isEmpty)
            Padding(
                padding: const EdgeInsets.all(24), child: Text(tr('No employees match the filters.'), style: TextStyle(fontSize: 13, color: AppColors.muted))),
          for (final r in empRows)
            InkWell(
              onTap: () => _detail(r, shop(r)),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border.withValues(alpha: .6)))),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${r['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                      Text('${shop(r)} · ${(r['entries'] as List).length} ${tr('entries')}',
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                    ]),
                  ),
                  const SizedBox(width: 10),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text(sar(toNum(r['balance']).abs()),
                        style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: toNum(r['balance']) > 0
                                ? AppColors.danger
                                : toNum(r['balance']) < 0
                                    ? AppColors.success
                                    : AppColors.muted)),
                    SmallCaps(toNum(r['balance']) > 0
                        ? 'Outstanding'
                        : toNum(r['balance']) < 0
                            ? 'Advance'
                            : 'Settled'),
                  ]),
                ]),
              ),
            ),
        ]),
      ),
    ]);
  }

  void _detail(Map<String, dynamic> r, String shop) {
    final es = (r['entries'] as List).cast<Map<String, dynamic>>();
    final bal = toNum(r['balance']);
    showSheet<void>(
      context,
      (c) => ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), children: [
        SheetTitle('${r['name']}'),
        Text(shop, style: TextStyle(fontSize: 12, color: AppColors.muted)),
        MoneyStrip([
          ('Given', toNum(r['given']), AppColors.danger),
          ('Received', toNum(r['received']), AppColors.success),
          ('Outstanding', bal > 0 ? bal : 0, AppColors.warning)
        ]),
        const SizedBox(height: 8),
        Align(alignment: Alignment.centerLeft, child: SmallCaps('${tr('Transaction History')} (${es.length})')),
        if (es.isEmpty)
          Padding(
              padding: const EdgeInsets.all(16),
              child: Text(tr('No entries in range.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: AppColors.muted))),
        for (final e in es)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 9),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border.withValues(alpha: .6)))),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${tr(e['entry_type'] == 'given' ? 'Given' : 'Received')}  ·  ${fmtDate(e['txn_date'])}',
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                  if (or(e['notes'], '').isNotEmpty)
                    Text('${e['notes']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                ]),
              ),
              const SizedBox(width: 10),
              Text(sar(e['amount']),
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: e['entry_type'] == 'given' ? AppColors.danger : AppColors.success)),
            ]),
          ),
        const SizedBox(height: 14),
        FilledButton.icon(
          style: solidButton(AppColors.success),
          onPressed: () => shareCardImage(
            context,
            ShareCardData(
              subtitle: '${r['name']}',
              subtitleSecondary: shop,
              amount: sar(bal > 0 ? bal : 0),
              amountLabel: 'Outstanding',
              date: '${widget.from} → ${widget.to}',
              badge: bal > 0
                  ? 'OUTSTANDING'
                  : bal < 0
                      ? 'ADVANCE'
                      : 'SETTLED',
              rows: [ShareRow('Total Given', sar(r['given'])), ShareRow('Total Received', sar(r['received'])), ShareRow('Entries', '${es.length}')],
              footerNote: 'Employee Report By ShRiAh Group',
              caption: '${r['name']} — Employee Report',
            ),
          ),
          icon: const Icon(Lucide.share2, size: 16),
          label: Text(tr('Share')),
        ),
      ]),
    );
  }
}

// ---------------- Wholesale report ----------------
class WholesaleReport extends StatefulWidget {
  final String from, to;
  const WholesaleReport({super.key, required this.from, required this.to});
  @override
  State<WholesaleReport> createState() => _WholesaleReportState();
}

class _WholesaleReportState extends State<WholesaleReport> {
  String sub = 'customers';

  static const _subs = [
    ('customers', 'Customer Sales', Lucide.users),
    ('suppliers', 'Supplier Purchase', Lucide.truck),
    ('products', 'Product Sales', Lucide.package),
    ('stock', 'Stock Value', Lucide.boxes),
    ('profit', 'Profit', Lucide.trendingUp),
    ('payments', 'Payments', Lucide.wallet),
    ('dues', 'Credit / Due', Lucide.circleAlert),
    ('activity', 'Activity', Lucide.activity),
  ];

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SizedBox(height: 4),
        Wrap(spacing: 7, runSpacing: 7, children: [
          for (final t in _subs)
            ChoicePill(
                avatar: Icon(t.$3, size: 14, color: sub == t.$1 ? AppColors.primary : AppColors.muted),
                label: Text(tr(t.$2)),
                selected: sub == t.$1,
                onSelected: (_) => setState(() => sub = t.$1)),
        ]),
        const SizedBox(height: 6),
        AsyncBody<_WsData>(key: ValueKey(sub), load: _load, builder: (c, w, _) => _WsView(w, key: ValueKey('v$sub'))),
      ]);

  Future<_WsData> _load() async {
    final f = widget.from, t = widget.to;
    switch (sub) {
      case 'customers':
        final r = await Future.wait<dynamic>([
          fetchAllRows(() => db.from('pos_customers').select('id,name,phone,opening_due').eq('is_deleted', false).order('id')),
          fetchAllRows(() => db
              .from('shop_sales')
              .select('id,customer_id,customer_name,txn_date,total,paid_amount,due_amount,payment_method,status')
              .gte('txn_date', f)
              .lte('txn_date', t)
              .eq('is_deleted', false)
              .order('id')),
          fetchAllRows(() => db.from('pos_payments').select('customer_id,amount,kind,method,txn_date').gte('txn_date', f).lte('txn_date', t).order('id')),
          db.rpc('customer_balances'),
        ]);
        // Due is what the customer owes today (the same number as his own page); sales and payments are of this period.
        final by = <String, Map<String, dynamic>>{
          for (final c in rows(r[0])) '${c['id']}': {'name': '${c['name']}', 'phone': '${c['phone'] ?? ''}', 'total': 0.0, 'paid': 0.0, 'due': 0.0, 'inv': 0},
        };
        Map<String, dynamic> ensure(dynamic id, String name) => by.putIfAbsent(
            '${id ?? '__walkin__'}', () => {'name': id != null ? name : 'Walk-in', 'phone': '', 'total': 0.0, 'paid': 0.0, 'due': 0.0, 'inv': 0});
        for (final b in rows(r[3])) {
          by['${b['customer_id']}']?['due'] = toNum(b['current_due']).toDouble();
        }
        for (final s in rows(r[1])) {
          if (s['status'] == 'cancelled') continue;
          final x = ensure(s['customer_id'], '${s['customer_name'] ?? ''}');
          x['total'] = sumSar([x['total'], s['total']]);
          if (s['customer_id'] == null) x['due'] = sumSar([x['due'], s['due_amount']]);
          x['inv'] += 1;
        }
        for (final p in rows(r[2])) {
          if (paymentMeaning(p['kind'], p['method']).flow != PayFlow.moneyIn) continue;
          final x = ensure(p['customer_id'], '');
          x['paid'] = sumSar([x['paid'], p['amount']]);
        }
        final arr = by.values.where((x) => x['inv'] > 0 || x['due'] != 0 || x['paid'] != 0).toList()
          ..sort((a, b) => (b['total'] as double).compareTo(a['total'] as double));
        return _WsData(
            'Customer Sales',
            '$f → $t',
            [
              ('Total Sales', sumSar(arr.map((x) => x['total']))),
              ('Received', sumSar(arr.map((x) => x['paid']))),
              ('Due now (all time)', sumSar(arr.map((x) => x['due']).where((d) => d > 0))),
            ],
            count: ('Customers', arr.length),
            headers: const ['Customer', 'Phone', 'Invoices', 'Total Sales', 'Received', 'Due now'],
            tones: [AppColors.primary, AppColors.success, AppColors.warning],
            hint: 'Search customer / phone…',
            filters: const [('all', 'All'), ('paid', 'Paid'), ('unpaid', 'Unpaid'), ('high', 'High Due')],
            rows: [
              for (final x in arr) ['${x['name']}', or(x['phone'], '—'), x['inv'], x['total'], x['paid'], x['due'] > 0 ? x['due'] : 0],
            ],
            keep: (r, v) =>
                v == 'all' ||
                (v == 'paid'
                    ? toNum(r[5]) <= .01
                    : v == 'unpaid'
                        ? toNum(r[5]) > .01
                        : toNum(r[5]) > 1000));
      case 'suppliers':
        final p = rows(await fetchAllRows(() => db
            .from('shop_purchases')
            .select('supplier_name,supplier_mobile,total,status,txn_date')
            .gte('txn_date', f)
            .lte('txn_date', t)
            .eq('is_deleted', false)
            .order('id')));
        final m = <String, Map<String, dynamic>>{};
        for (final x in p) {
          if (x['status'] == 'cancelled') continue;
          final r0 = m.putIfAbsent('${x['supplier_name'] ?? 'Unknown'}', () => {'total': 0.0, 'inv': 0});
          r0['total'] += toNum(x['total']);
          r0['inv'] += 1;
        }
        final arr = m.entries.toList()..sort((a, b) => (b.value['total'] as double).compareTo(a.value['total'] as double));
        return _WsData('Supplier Purchase', '$f → $t', [('Total Purchases', arr.fold<double>(0, (s, x) => s + x.value['total']))],
            count: ('Suppliers', arr.length),
            headers: const ['Supplier', 'Invoices', 'Total'],
            tones: [AppColors.primary],
            hint: 'Search supplier…',
            rows: [
              for (final x in arr) [x.key, x.value['inv'], x.value['total']]
            ]);
      case 'products':
        final r = await Future.wait<dynamic>([
          fetchAllRows(() => db.from('shop_sales').select('items,status,txn_date').gte('txn_date', f).lte('txn_date', t).eq('is_deleted', false).order('id')),
          fetchAllRows(() => db.from('shop_products_safe').select('id,name,stock,purchase_price,price').eq('is_deleted', false).order('id')),
        ]);
        final m = <String, Map<String, dynamic>>{
          for (final p in rows(r[1])) '${p['id']}': {'name': p['name'], 'qty': 0.0, 'sale': 0.0, 'cost': 0.0, 'pp': toNum(p['purchase_price'])}
        };
        for (final s in rows(r[0])) {
          if (s['status'] == 'cancelled') continue;
          for (final it in (s['items'] as List? ?? [])) {
            final x = m['${it['product_id'] ?? it['id']}'];
            if (x == null) continue;
            final q = toNum(it['qty']), pr = toNum(it['price']), pp = toNum(it['purchase_price'] ?? x['pp']);
            x['qty'] += q;
            x['sale'] += q * pr;
            x['cost'] += q * pp;
          }
        }
        final arr = m.values.where((x) => x['qty'] > 0).toList()..sort((a, b) => (b['sale'] as double).compareTo(a['sale'] as double));
        final sale = arr.fold<double>(0, (s, x) => s + x['sale']), cost = arr.fold<double>(0, (s, x) => s + x['cost']);
        return _WsData('Product Sales', '$f → $t', [('Sale Value', sale), ('Cost Value', cost), ('Profit', sale - cost)],
            headers: const ['Product', 'Qty', 'Sale', 'Cost', 'Profit'],
            tones: [AppColors.primary, AppColors.warning, AppColors.success],
            hint: 'Search product…',
            rows: [
              for (final x in arr) ['${x['name']}', x['qty'], x['sale'], x['cost'], x['sale'] - x['cost']],
            ]);
      case 'stock':
        final p = rows(
            await fetchAllRows(() => db.from('shop_products_safe').select('name,stock,min_stock,purchase_price,price').eq('is_deleted', false).order('id')));
        final arr = [
          for (final x in p)
            {
              'name': x['name'],
              'stock': toNum(x['stock']),
              'min': toNum(x['min_stock']),
              'pv': stockValue(x['stock'], x['purchase_price']),
              'sv': stockValue(x['stock'], x['price'])
            }
        ]..sort((a, b) => (b['pv'] as num).compareTo(a['pv'] as num));
        final pv = arr.fold<num>(0, (s, x) => s + (x['pv'] as num)), sv = arr.fold<num>(0, (s, x) => s + (x['sv'] as num));
        return _WsData('Stock Value', tr('Now'), [('Purchase Value', pv), ('Sale Value', sv), ('Est. Profit', sv - pv)],
            headers: const ['Product', 'Stock', 'Purchase Value', 'Sale Value'],
            tones: [AppColors.warning, AppColors.primary, AppColors.success],
            hint: 'Search product…',
            filters: const [('all', 'All'), ('low', 'Low Stock'), ('out', 'Out of Stock')],
            rows: [
              for (final x in arr) ['${x['name']}', x['stock'], x['pv'], x['sv'], x['min']],
            ],
            keep: (r, v) => v == 'all' || (v == 'out' ? toNum(r[1]) <= 0 : toNum(r[1]) > 0 && toNum(r[1]) <= toNum(r[4])));
      case 'profit':
        final d = await fetchProfit(f, t);
        final sum = sumProfit(d.days, d.expenses);
        final days = [...d.days]..sort((a, b) => '${b['day']}'.compareTo('${a['day']}'));
        return _WsData('Wholesale Profit', '$f → $t', [
          ('Total Sale', sum.revenue),
          ('Total Cost', sum.cost),
          ('Gross Profit', sum.gross),
          if (sum.expense != null) ('Wholesale Expense', sum.expense!),
          if (sum.net != null) ('Net Profit', sum.net!),
        ], headers: const [
          'Date',
          'Sale',
          'Cost',
          'Profit'
        ], tones: [
          AppColors.primary,
          AppColors.warning,
          sum.gross < 0 ? AppColors.danger : AppColors.success,
          AppColors.danger,
          (sum.net ?? 0) < 0 ? AppColors.danger : AppColors.success
        ], rows: [
          for (final x in days) ['${x['day']}', toNum(x['revenue']), toNum(x['cost']), diffSar(x['revenue'], x['cost'])],
        ]);
      case 'payments':
        final r = await Future.wait<dynamic>([
          fetchAllRows(() => db
              .from('pos_payments')
              .select('id,customer_id,amount,allocated_amount,kind,method,txn_date,notes,customer:pos_customers(name)')
              .gte('txn_date', f)
              .lte('txn_date', t)
              .order('id')),
          fetchAllRows(() => db.from('shop_sales').select('due_amount,status').gte('txn_date', f).lte('txn_date', t).eq('is_deleted', false).order('id')),
        ]);
        final pin = moneyIn(rows(r[0])), pout = moneyOut(rows(r[0]));
        final dueAdded = rows(r[1]).where((s) => s['status'] != 'cancelled').fold<double>(0, (s, x) => s + toNum(x['due_amount']));
        final pays = rows(r[0])..sort((a, b) => '${b['txn_date']}'.compareTo('${a['txn_date']}'));
        return _WsData('Payments', '$f → $t', [('Payment In', pin), ('Payment Out', pout), ('New Dues', dueAdded)],
            headers: const ['Date', 'Customer', 'Type', 'Method', 'Amount'],
            rightFrom: 4,
            tones: [AppColors.success, AppColors.danger, AppColors.warning],
            rows: [
              for (final p in pays)
                [
                  '${p['txn_date']}',
                  or((p['customer'] as Map?)?['name'], '—'),
                  tr(paymentMeaning(p['kind'], p['method']).label),
                  or(p['method'], '—'),
                  toNum(p['amount'])
                ],
            ]);
      case 'activity':
        final r = await Future.wait<dynamic>([
          fetchAllRows(() => db
              .from('shop_sales')
              .select('id,invoice_number,customer_name,total,is_deleted,txn_date,edit_count')
              .gte('txn_date', f)
              .lte('txn_date', t)
              .order('id')),
          fetchAllRows(() =>
              db.from('shop_purchases').select('id,invoice_number,supplier_name,total,is_deleted,txn_date').gte('txn_date', f).lte('txn_date', t).order('id')),
          fetchAllRows(() => db.from('pos_payments').select('id,amount,kind,method,txn_date').gte('txn_date', f).lte('txn_date', t).order('id')),
        ]);
        final sales = rows(r[0]), buys = rows(r[1]);
        final out = <List<dynamic>>[
          for (final x in sales)
            [
              '${x['txn_date']}',
              x['is_deleted'] == true
                  ? 'Sale Deleted'
                  : toNum(x['edit_count']) > 0
                      ? 'Sale Edited'
                      : 'Sale',
              '#${x['invoice_number'] ?? ''}',
              or(x['customer_name'], ''),
              toNum(x['total'])
            ],
          for (final x in buys)
            [
              '${x['txn_date']}',
              x['is_deleted'] == true ? 'Purchase Deleted' : 'Purchase',
              '#${x['invoice_number'] ?? ''}',
              or(x['supplier_name'], ''),
              toNum(x['total'])
            ],
          for (final x in rows(r[2])) ['${x['txn_date']}', paymentMeaning(x['kind'], x['method']).label, '', '', toNum(x['amount'])],
        ]..sort((a, b) => '${b[0]}'.compareTo('${a[0]}'));
        bool gone(Map x) => x['is_deleted'] == true;
        return _WsData('Activity', '$f → $t', const [],
            counts: [
              ('Sales', sales.where((x) => !gone(x)).length),
              ('Purchases', buys.where((x) => !gone(x)).length),
              ('Deleted', sales.where(gone).length + buys.where(gone).length)
            ],
            headers: const ['Date', 'Action', 'Ref', 'Detail', 'Amount'],
            rightFrom: 4,
            rows: out);
      default:
        final r = await Future.wait<dynamic>([
          fetchAllRows(() => db.from('pos_customers').select('id,name,phone,opening_due').eq('is_deleted', false).order('id')),
          fetchAllRows(() => db.from('shop_sales').select('customer_id,due_amount,txn_date,status').eq('is_deleted', false).order('id'), complete: true),
          db.rpc('customer_balances'),
        ]);
        final m = <String, Map<String, dynamic>>{
          for (final c in rows(r[0])) '${c['id']}': {'name': c['name'], 'phone': c['phone'], 'due': 0.0, 'oldest': ''}
        };
        for (final s in rows(r[1])) {
          if (s['customer_id'] == null || s['status'] == 'cancelled') continue;
          final x = m['${s['customer_id']}'];
          if (x == null) continue;
          final d0 = toNum(s['due_amount']);
          if (d0 > 0 && ('${x['oldest']}'.isEmpty || '${s['txn_date']}'.compareTo('${x['oldest']}') < 0)) x['oldest'] = '${s['txn_date']}';
        }
        for (final b in rows(r[2])) {
          m['${b['customer_id']}']?['due'] = toNum(b['current_due']).toDouble();
        }
        final arr = m.values.where((x) => x['due'] > 0.01).map((x) {
          final days = '${x['oldest']}'.isEmpty ? 0 : DateTime.parse(riyadhToday()).difference(DateTime.parse('${x['oldest']}')).inDays;
          return {...x, 'days': days};
        }).toList()
          ..sort((a, b) => a['days'] == b['days']
              ? (b['due'] as double).compareTo(a['due'] as double)
              : (b['days'] as int).compareTo(a['days'] as int)); // the oldest due first
        return _WsData(
            'Credit / Due',
            tr('Now'),
            [
              ('Total Due', arr.fold<double>(0, (s, x) => s + x['due'])),
              ('Overdue 30d+', arr.where((x) => x['days'] > 30).fold<double>(0, (s, x) => s + x['due']))
            ],
            count: ('Customers', arr.length),
            headers: const ['Customer', 'Phone', 'Days', 'Due'],
            rightFrom: 2,
            tones: [AppColors.warning, AppColors.danger],
            hint: 'Search customer / phone…',
            filters: const [('all', 'All'), ('30', '30+ days'), ('60', '60+ days'), ('90', '90+ days')],
            rows: [
              for (final x in arr) ['${x['name']}', or(x['phone'], '—'), x['days'], x['due']],
            ],
            keep: (r, v) => v == 'all' || toNum(r[2]) > int.parse(v),
            tap: (r) => remindDue('${r[0]}', '${r[1]}', toNum(r[3]).toDouble()));
    }
  }
}

/// Numbers and table of one wholesale report.
class _WsData {
  final String title, meta;
  final List<(String, num)> summary, counts;
  final List<Color> tones;
  final List<String> headers;
  final List<List<dynamic>> rows;
  final int? rightFrom;
  final String? hint;
  final List<(String, String)> filters;
  final bool Function(List<dynamic> row, String filter)? keep;
  final void Function(List<dynamic> row)? tap;
  _WsData(this.title, this.meta, this.summary,
      {(String, num)? count,
      List<(String, num)>? counts,
      this.tones = const [],
      required this.headers,
      required this.rows,
      this.rightFrom,
      this.hint,
      this.filters = const [],
      this.keep,
      this.tap})
      : counts = counts ?? [if (count != null) count];
}

class _WsView extends StatefulWidget {
  final _WsData d;
  const _WsView(this.d, {super.key});
  @override
  State<_WsView> createState() => _WsViewState();
}

class _WsViewState extends State<_WsView> {
  String q = '', filter = 'all';

  @override
  Widget build(BuildContext context) {
    final d = widget.d, needle = q.trim().toLowerCase();
    final list = d.rows.where((r) => (needle.isEmpty || '${r[0]} ${r[1]}'.toLowerCase().contains(needle)) && (d.keep?.call(r, filter) ?? true)).toList();
    // Whole numbers (quantities, days, invoices) stay as they are, money gets SAR.
    bool plain(String h) => const {'Invoices', 'Qty', 'Stock', 'Days'}.contains(h);
    final right = d.rightFrom ?? (d.headers.length - 4 < 1 ? 1 : d.headers.length - 4);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ExportBar(RepExport('${d.title} Report', d.meta, [...d.summary, ...d.counts], d.headers, [for (final r in list) r.take(d.headers.length).toList()],
          rightFrom: right)),
      RepStats([
        for (final (i, s) in d.summary.indexed) stat(s.$1, s.$2, i < d.tones.length ? d.tones[i] : null),
        for (final c in d.counts) countStat(c.$1, c.$2, c.$1 == 'Deleted' ? AppColors.danger : null),
      ], per: d.summary.isEmpty ? 3 : 2),
      if (d.hint != null)
        BoxCard(children: [
          TextField(
              decoration: InputDecoration(prefixIcon: const Icon(Lucide.search, size: 16), hintText: tr(d.hint!)), onChanged: (v) => setState(() => q = v)),
          if (d.filters.isNotEmpty) ...[const SizedBox(height: 4), repTabs(d.filters, filter, (v) => setState(() => filter = v))],
        ]),
      RepTable(
        headers: d.headers,
        rightFrom: right,
        empty: 'No data',
        rows: [
          for (final r in list)
            (
              cells: [for (var i = 0; i < d.headers.length; i++) r[i] is num ? (plain(d.headers[i]) ? num2(r[i]) : sar(r[i])) : '${r[i]}'],
              colors: null,
              onTap: d.tap == null ? null : () => d.tap!(r)
            )
        ],
      ),
    ]);
  }
}

/// Opens WhatsApp with a polite reminder of the due; the user reads and sends it himself.
Future<void> remindDue(String name, String phone, double due) async {
  final to = normalizeMobile(phone);
  if (to.isEmpty) return toast('This customer has no mobile number', error: true);
  final text = '${tr('Dear')} $name,\n${tr('Your balance with us is')} ${sar(due)}. ${tr('Please pay when you can. Thank you.')}\nShRiAh Group';
  await launchUrl(Uri.parse('https://wa.me/$to?text=${Uri.encodeComponent(text)}'), mode: LaunchMode.externalApplication);
}
