part of 'reports_screen.dart';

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
            fmtRange(f, t),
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
        return _WsData('Supplier Purchase', fmtRange(f, t), [('Total Purchases', arr.fold<double>(0, (s, x) => s + x.value['total']))],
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
        return _WsData('Product Sales', fmtRange(f, t), [('Sale Value', sale), ('Cost Value', cost), ('Profit', sale - cost)],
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
        return _WsData('Wholesale Profit', fmtRange(f, t), [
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
        return _WsData('Payments', fmtRange(f, t), [('Payment In', pin), ('Payment Out', pout), ('New Dues', dueAdded)],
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
        return _WsData('Activity', fmtRange(f, t), const [],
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
