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
  final cats = <String>{}, types = <String>{}, shopIds = <String>{};

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    final list = d.txns.where((t) => widget.inRange(t['txn_date']) && (cats.isEmpty || cats.contains('${t['category']}')) && (types.isEmpty || types.contains('${t['type']}')) && (shopIds.isEmpty || shopIds.contains('${t['shop_id']}'))).toList();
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
    final summary = <(String, num)>[('Total Cash In', cin), ('Total Cash Out', cout), ('Net Balance', cin - cout)];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 6, children: [
        for (final t in txnLabels.entries) FilterChip(label: Text(tr(t.value), style: const TextStyle(fontSize: 12)), selected: types.contains(t.key), onSelected: (v) => setState(() => v ? types.add(t.key) : types.remove(t.key))),
      ]),
      if (allCats.isNotEmpty)
        Wrap(spacing: 6, children: [for (final c in allCats) FilterChip(label: Text(c, style: const TextStyle(fontSize: 12)), selected: cats.contains(c), onSelected: (v) => setState(() => v ? cats.add(c) : cats.remove(c)))]),
      Wrap(spacing: 6, children: [for (final s in d.shops) FilterChip(label: Text('${s['name']}', style: const TextStyle(fontSize: 12)), selected: shopIds.contains('${s['id']}'), onSelected: (v) => setState(() => v ? shopIds.add('${s['id']}') : shopIds.remove('${s['id']}')))]),
      Row(children: [
        Expanded(child: SegmentedButton<String>(segments: [ButtonSegment(value: 'category', label: Text(tr('By category'))), ButtonSegment(value: 'shop', label: Text(tr('By shop')))], selected: {mode}, onSelectionChanged: (s) => setState(() => mode = s.first))),
        IconButton(icon: const Icon(Icons.share), onPressed: () => shareSummary(context, 'Transactions Report', '${widget.from} → ${widget.to} · ${list.length} txns', summary, [for (final t in list) '${t['txn_date']} · ${txnLabels[t['type']] ?? t['type']} · ${t['category'] ?? '—'} · ${sar(t['amount'])}'])),
      ]),
      _grid([for (final s in summary) (s.$1, s.$2, null)]),
      SectionCard(title: mode == 'category' ? 'By category' : 'By shop', child: Column(children: [for (final x in groups) KV('${x.$1} (${x.$4})', '+${num2(x.$2)} / −${num2(x.$3)}')])),
      SectionCard(
        title: '${tr('Transactions')} (${list.length})',
        child: Column(children: [
          for (final t in list.take(300))
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text('${tr(txnLabels[t['type']] ?? '${t['type']}')} · ${t['category'] ?? '—'}'),
              subtitle: Text('${t['txn_date']} · ${d.shopName(t['shop_id'])}${t['notes'] != null ? ' · ${t['notes']}' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: Text(sar(t['amount']), style: TextStyle(fontWeight: FontWeight.w700, color: t['type'] == 'cash_in' ? AppColors.success : AppColors.danger)),
            ),
        ]),
      ),
    ]);
  }
}

class EmployeeReport extends StatefulWidget {
  final ReportData d;
  final String from, to;
  final bool Function(dynamic) inRange;
  const EmployeeReport({super.key, required this.d, required this.from, required this.to, required this.inRange});
  @override
  State<EmployeeReport> createState() => _EmployeeReportState();
}

class _EmployeeReportState extends State<EmployeeReport> {
  final shopIds = <String>{}, statuses = <String>{};

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    final fE = d.employeeEntries.where((e) => widget.inRange(e['txn_date'])).toList();
    final empRows = [
      for (final e in d.employees.where((e) => shopIds.isEmpty || shopIds.contains('${e['shop_id']}')))
        () {
          final es = fE.where((x) => x['employee_id'] == e['id']);
          final given = es.where((x) => x['entry_type'] == 'given').fold<double>(0, (s, x) => s + toNum(x['amount']));
          final received = es.where((x) => x['entry_type'] == 'received').fold<double>(0, (s, x) => s + toNum(x['amount']));
          return {...e, 'given': given, 'received': received, 'balance': given - received, 'count': es.length};
        }(),
    ].where((r) {
      if (statuses.isEmpty) return true;
      final b = toNum(r['balance']);
      return (statuses.contains('outstanding') && b > 0) || (statuses.contains('settled') && b.abs() < 0.01) || (statuses.contains('advance') && b < 0);
    }).toList();
    final given = empRows.fold<double>(0, (s, r) => s + toNum(r['given'])), received = empRows.fold<double>(0, (s, r) => s + toNum(r['received']));
    final outstanding = empRows.fold<double>(0, (s, r) => s + (toNum(r['balance']) > 0 ? toNum(r['balance']) : 0));
    final summary = <(String, num)>[('Total Given', given), ('Total Received', received), ('Total Outstanding', outstanding)];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 6, children: [for (final s in d.shops) FilterChip(label: Text('${s['name']}', style: const TextStyle(fontSize: 12)), selected: shopIds.contains('${s['id']}'), onSelected: (v) => setState(() => v ? shopIds.add('${s['id']}') : shopIds.remove('${s['id']}')))]),
      Wrap(spacing: 6, children: [
        for (final s in const [['outstanding', 'Outstanding'], ['settled', 'Settled'], ['advance', 'Advance']])
          FilterChip(label: Text(tr(s[1])), selected: statuses.contains(s[0]), onSelected: (v) => setState(() => v ? statuses.add(s[0]) : statuses.remove(s[0]))),
        IconButton(icon: const Icon(Icons.share), onPressed: () => shareSummary(context, 'Employee Report', '${widget.from} → ${widget.to} · ${empRows.length} employees', summary, [for (final r in empRows) '${r['name']} · Given ${num2(r['given'])} · Received ${num2(r['received'])} · Due ${num2(r['balance'])}'])),
      ]),
      _grid([for (final s in summary) (s.$1, s.$2, null)]),
      for (final r in empRows)
        ListTile(
          dense: true,
          title: Text('${r['name']}'),
          subtitle: Text('${r['shop_name'] ?? d.shopName(r['shop_id'])} · ${r['count']} ${tr('entries')} · ${tr('Given')} ${num2(r['given'])} · ${tr('Received')} ${num2(r['received'])}'),
          trailing: Text(sar(r['balance']), style: TextStyle(fontWeight: FontWeight.w700, color: toNum(r['balance']) > 0 ? AppColors.danger : AppColors.success)),
        ),
    ]);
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

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final t in const [['customers', 'Customer Sales'], ['suppliers', 'Supplier Purchase'], ['products', 'Product Sales'], ['stock', 'Stock Value'], ['profit', 'Profit'], ['payments', 'Payments'], ['dues', 'Credit / Due']])
            Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: Text(tr(t[1])), selected: sub == t[0], onSelected: (_) => setState(() => sub = t[0]))),
        ]),
      ),
      const SizedBox(height: 6),
      AsyncBody<Widget>(key: ValueKey(sub), load: _load, builder: (c, w, _) => w),
    ]);
  }

  Future<Widget> _load() async {
    final f = widget.from, t = widget.to;
    Widget list(List<(String, num)> summary, List<Widget> items, String title) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Align(alignment: Alignment.centerRight, child: IconButton(icon: const Icon(Icons.share), onPressed: () => shareSummary(context, title, '$f → $t', summary))),
          _grid([for (final s in summary) (s.$1, s.$2, null)]),
          ...items,
        ]);
    switch (sub) {
      case 'customers':
        final r = await Future.wait<dynamic>([
          fetchAllRows(() => db.from('pos_customers').select('id,name,phone,opening_due').eq('is_deleted', false).order('id')),
          fetchAllRows(() => db.from('shop_sales').select('id,customer_id,customer_name,txn_date,total,paid_amount,due_amount,payment_method,status').gte('txn_date', f).lte('txn_date', t).eq('is_deleted', false).order('id')),
          fetchAllRows(() => db.from('pos_payments').select('customer_id,amount,allocated_amount,kind,txn_date').gte('txn_date', f).lte('txn_date', t).order('id')),
        ]);
        final by = <String, Map<String, dynamic>>{};
        Map<String, dynamic> ensure(dynamic id, String name, [String phone = '']) =>
            by.putIfAbsent('${id ?? '__walkin__'}', () => {'name': id != null ? name : 'Walk-in', 'phone': phone, 'total': 0.0, 'paid': 0.0, 'due': 0.0, 'inv': 0});
        for (final c in rows(r[0])) {
          final x = ensure(c['id'], '${c['name']}', '${c['phone'] ?? ''}');
          x['due'] = x['due'] + toNum(c['opening_due']);
        }
        for (final s in rows(r[1])) {
          if (s['status'] == 'cancelled') continue;
          final x = ensure(s['customer_id'], '${s['customer_name'] ?? ''}');
          x['total'] += toNum(s['total']);
          x['paid'] += toNum(s['paid_amount']);
          x['due'] += toNum(s['due_amount']);
          x['inv'] += 1;
        }
        for (final p in rows(r[2])) {
          if (p['kind'] != 'payment_in') continue;
          final x = ensure(p['customer_id'], '');
          x['paid'] += unallocatedPaymentAmount(p);
          x['due'] -= unallocatedPaymentAmount(p);
        }
        final arr = by.values.where((x) => x['inv'] > 0 || x['due'] != 0).toList()..sort((a, b) => (b['total'] as double).compareTo(a['total'] as double));
        return list([
          ('Total Sales', arr.fold<double>(0, (s, x) => s + x['total'])),
          ('Total Paid', arr.fold<double>(0, (s, x) => s + x['paid'])),
          ('Total Due', arr.fold<double>(0, (s, x) => s + (x['due'] > 0 ? x['due'] : 0))),
        ], [for (final x in arr) ListTile(dense: true, title: Text('${x['name']}'), subtitle: Text('${x['inv']} ${tr('invoices')} · ${tr('Paid')} ${num2(x['paid'])}'), trailing: Text('${sar(x['total'])}\n${tr('Due')} ${num2(x['due'])}', textAlign: TextAlign.right))], 'Customer Sales');
      case 'suppliers':
        final p = rows(await fetchAllRows(() => db.from('shop_purchases').select('supplier_name,supplier_mobile,total,status,txn_date').gte('txn_date', f).lte('txn_date', t).eq('is_deleted', false).order('id')));
        final m = <String, Map<String, dynamic>>{};
        for (final x in p) {
          if (x['status'] == 'cancelled') continue;
          final r0 = m.putIfAbsent('${x['supplier_name'] ?? 'Unknown'}', () => {'total': 0.0, 'inv': 0});
          r0['total'] += toNum(x['total']);
          r0['inv'] += 1;
        }
        final arr = m.entries.toList()..sort((a, b) => (b.value['total'] as double).compareTo(a.value['total'] as double));
        return list([('Total Purchases', arr.fold<double>(0, (s, x) => s + x.value['total'])), ('Suppliers', arr.length)], [for (final x in arr) ListTile(dense: true, title: Text(x.key), subtitle: Text('${x.value['inv']} ${tr('invoices')}'), trailing: Text(sar(x.value['total'])))], 'Supplier Purchase');
      case 'products':
        final r = await Future.wait<dynamic>([
          fetchAllRows(() => db.from('shop_sales').select('items,status,txn_date').gte('txn_date', f).lte('txn_date', t).eq('is_deleted', false).order('id')),
          fetchAllRows(() => db.from('shop_products_safe').select('id,name,stock,purchase_price,price').eq('is_deleted', false).order('id')),
        ]);
        final m = <String, Map<String, dynamic>>{for (final p in rows(r[1])) '${p['id']}': {'name': p['name'], 'qty': 0.0, 'sale': 0.0, 'cost': 0.0, 'pp': toNum(p['purchase_price'])}};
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
        return list([('Sale Value', sale), ('Cost Value', cost), ('Profit', sale - cost)], [for (final x in arr) ListTile(dense: true, title: Text('${x['name']}'), subtitle: Text('${tr('Qty')} ${num2(x['qty'])} · ${tr('Profit')} ${num2(x['sale'] - x['cost'])}'), trailing: Text(sar(x['sale'])))], 'Product Sales');
      case 'stock':
        final p = rows(await fetchAllRows(() => db.from('shop_products_safe').select('name,stock,min_stock,purchase_price,price').eq('is_deleted', false).order('id')));
        final arr = [for (final x in p) {'name': x['name'], 'stock': toNum(x['stock']), 'min': toNum(x['min_stock']), 'pv': toNum(x['stock']) * toNum(x['purchase_price']), 'sv': toNum(x['stock']) * toNum(x['price'])}]
          ..sort((a, b) => (b['pv'] as num).compareTo(a['pv'] as num));
        final pv = arr.fold<num>(0, (s, x) => s + (x['pv'] as num)), sv = arr.fold<num>(0, (s, x) => s + (x['sv'] as num));
        return list([('Purchase Value', pv), ('Sale Value', sv), ('Est. Profit', sv - pv)], [for (final x in arr.take(300)) ListTile(dense: true, title: Text('${x['name']}'), subtitle: Text('${tr('Stock')} ${num2(x['stock'])}'), trailing: Text(sar(x['pv']), style: TextStyle(color: (x['stock'] as num) <= 0 ? AppColors.danger : null)))], 'Stock Value');
      case 'profit':
        final r = await Future.wait<dynamic>([
          fetchAllRows(() => db.from('shop_sales').select('items,status,txn_date').gte('txn_date', f).lte('txn_date', t).eq('is_deleted', false).order('id')),
          fetchAllRows(() => db.from('wholesale_expenses').select('amount').gte('expense_date', f).lte('expense_date', t).eq('is_deleted', false).order('id')),
        ]);
        final byDay = <String, List<double>>{};
        for (final s in rows(r[0])) {
          if (s['status'] == 'cancelled') continue;
          final d0 = byDay.putIfAbsent('${s['txn_date']}', () => [0, 0]);
          for (final it in (s['items'] as List? ?? [])) {
            final q = toNum(it['qty']).toDouble();
            d0[0] += q * toNum(it['price']);
            d0[1] += q * toNum(it['purchase_price']);
          }
        }
        final exp = rows(r[1]).fold<double>(0, (s, x) => s + toNum(x['amount']));
        final sale = byDay.values.fold<double>(0, (s, x) => s + x[0]), cost = byDay.values.fold<double>(0, (s, x) => s + x[1]);
        final days = byDay.entries.toList()..sort((a, b) => b.key.compareTo(a.key));
        return list([('Total Sale', sale), ('Total Cost', cost), ('Gross Profit', sale - cost), ('Wholesale Expense', exp), ('Net Profit', sale - cost - exp)],
            [for (final x in days) KV(x.key, '${tr('Sale')} ${num2(x.value[0])} · ${tr('Profit')} ${num2(x.value[0] - x.value[1])}')], 'Wholesale Profit');
      case 'payments':
        final r = await Future.wait<dynamic>([
          fetchAllRows(() => db.from('pos_payments').select('id,customer_id,amount,allocated_amount,kind,method,txn_date,notes,customer:pos_customers(name)').gte('txn_date', f).lte('txn_date', t).order('id')),
          fetchAllRows(() => db.from('shop_sales').select('due_amount,status').gte('txn_date', f).lte('txn_date', t).eq('is_deleted', false).order('id')),
        ]);
        double pin = 0, pout = 0;
        for (final p in rows(r[0])) {
          p['kind'] == 'payment_in' ? pin += toNum(p['amount']) : pout += toNum(p['amount']);
        }
        final dueAdded = rows(r[1]).where((s) => s['status'] != 'cancelled').fold<double>(0, (s, x) => s + toNum(x['due_amount']));
        final pays = rows(r[0])..sort((a, b) => '${b['txn_date']}'.compareTo('${a['txn_date']}'));
        return list([('Payment In', pin), ('Payment Out', pout), ('New Dues', dueAdded)],
            [for (final p in pays) ListTile(dense: true, title: Text('${(p['customer'] as Map?)?['name'] ?? '—'}'), subtitle: Text('${p['txn_date']} · ${p['kind']} · ${p['method'] ?? ''}'), trailing: Text(sar(p['amount'])))], 'Payments');
      default:
        final r = await Future.wait<dynamic>([
          fetchAllRows(() => db.from('pos_customers').select('id,name,phone,opening_due').eq('is_deleted', false).order('id')),
          fetchAllRows(() => db.from('shop_sales').select('customer_id,due_amount,txn_date,status').eq('is_deleted', false).order('id')),
          fetchAllRows(() => db.from('pos_payments').select('customer_id,amount,allocated_amount,kind').order('id')),
        ]);
        final m = <String, Map<String, dynamic>>{for (final c in rows(r[0])) '${c['id']}': {'name': c['name'], 'phone': c['phone'], 'due': toNum(c['opening_due']).toDouble(), 'oldest': ''}};
        for (final s in rows(r[1])) {
          if (s['customer_id'] == null || s['status'] == 'cancelled') continue;
          final x = m['${s['customer_id']}'];
          if (x == null) continue;
          final d0 = toNum(s['due_amount']);
          if (d0 > 0) {
            x['due'] += d0;
            if ('${x['oldest']}'.isEmpty || '${s['txn_date']}'.compareTo('${x['oldest']}') < 0) x['oldest'] = '${s['txn_date']}';
          }
        }
        for (final p in rows(r[2])) {
          if (p['kind'] != 'payment_in') continue;
          final x = m['${p['customer_id']}'];
          if (x != null) x['due'] -= unallocatedPaymentAmount(p);
        }
        final arr = m.values.where((x) => x['due'] > 0.01).map((x) {
          final days = '${x['oldest']}'.isEmpty ? 0 : DateTime.now().difference(DateTime.parse('${x['oldest']}')).inDays;
          return {...x, 'days': days};
        }).toList()
          ..sort((a, b) => (b['due'] as double).compareTo(a['due'] as double));
        return list([('Total Due', arr.fold<double>(0, (s, x) => s + x['due'])), ('Overdue 30d+', arr.where((x) => x['days'] > 30).fold<double>(0, (s, x) => s + x['due']))],
            [for (final x in arr) ListTile(dense: true, title: Text('${x['name']}'), subtitle: Text('${x['phone'] ?? ''} · ${x['days']} ${tr('days')}'), trailing: Text(sar(x['due']), style: const TextStyle(color: AppColors.danger, fontWeight: FontWeight.w700)))], 'Credit / Due');
    }
  }
}
