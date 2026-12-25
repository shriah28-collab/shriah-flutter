part of 'reports_screen.dart';

class ShopReport extends StatefulWidget {
  final ReportData d;
  final String from, to;
  final bool Function(dynamic) inRange;
  const ShopReport({super.key, required this.d, required this.from, required this.to, required this.inRange});
  @override
  State<ShopReport> createState() => _ShopReportState();
}

class _ShopReportState extends State<ShopReport> {
  String type = 'sale', by = 'shop', layout = 'detailed';
  final shopIds = <String>{}, cashierIds = <String>{};
  bool asc = true;

  static const _types = [('sale', 'Sale'), ('purchase', 'Purchase'), ('expense', 'Expense'), ('withdraw', 'Withdraw'), ('all', 'All')];

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    final range = fmtRange(widget.from, widget.to);
    final erp = d.shops.where((s) => s['shop_type'] != 'simple_cash').map((s) => '${s['id']}').toSet();
    final one = shopIds.length == 1 ? d.shops.where((s) => '${s['id']}' == shopIds.first).firstOrNull : null;
    final simpleOne = one?['shop_type'] == 'simple_cash';
    bool cOk(dynamic c) => cashierIds.isEmpty || cashierIds.contains('$c');
    bool sOk(dynamic id) => shopIds.isNotEmpty ? shopIds.contains('$id') : erp.contains('$id');
    final list = d.shopEntries
        .where((e) => widget.inRange(e['txn_date']) && (type == 'all' || e['entry_type'] == type) && sOk(e['shop_id']) && cOk(e['cashier_id']))
        .toList();
    String ck(dynamic c) => c == null ? '~~unassigned' : d.cashierName(c).toLowerCase();
    list.sort((a, b) {
      final da = '${a['txn_date'] ?? ''}', db2 = '${b['txn_date'] ?? ''}';
      if (da != db2) return asc ? da.compareTo(db2) : db2.compareTo(da);
      final c = ck(a['cashier_id']).compareTo(ck(b['cashier_id']));
      return c != 0 ? c : '${a['id']}'.compareTo('${b['id']}');
    });
    // One shop chosen: its own numbers whatever type is chosen. Otherwise the listed lines, and purchase / expense / withdraw of the same shops.
    final scope = d.shopEntries.where((e) => widget.inRange(e['txn_date']) && sOk(e['shop_id']) && cOk(e['cashier_id'])).toList();
    final sales = (one != null ? scope : list).where((e) => e['entry_type'] == 'sale').toList();
    double s(String k) => sales.fold(0.0, (a, e) => a + toNum(e[k]));
    double x(String t, String k) => scope.where((e) => e['entry_type'] == t).fold(0.0, (a, e) => a + toNum(e[k]));
    final total = sales.fold<double>(0, (a, e) => a + entryAmount(e));
    final cash = s('cash_sale'), bank = s('bank_sale'), pos = s('pos_sale'), credit = s('credit_sale'), due = s('due_receivable'), diff = s('difference');
    final wd = x('withdraw', 'withdraw_amount'), pur = x('purchase', 'purchase_amount'), exp = x('expense', 'expense_amount');
    final posn = shopPositionsFromSums(d.shops, d.shopSums ?? const []);
    final cashPos = (shopIds.isNotEmpty ? shopIds : erp).fold<double>(0, (a, id) => a + (posn.byId[id] ?? 0));
    final names = [
      for (final sh in d.shops)
        if (shopIds.isNotEmpty ? shopIds.contains('${sh['id']}') : erp.contains('${sh['id']}')) '${sh['name']}'
    ];
    final title = names.isEmpty ? tr('All Shops') : names.join(' + ');
    final simple = [
      for (final sh in d.shops.where((s) => s['shop_type'] == 'simple_cash'))
        () {
          final es = d.shopEntries.where((e) => e['shop_id'] == sh['id'] && widget.inRange(e['txn_date']));
          final cin = es.where((e) => e['entry_type'] == 'sale').fold<double>(0, (a, e) => a + toNum(e['cash_sale']));
          final ex = es.where((e) => e['entry_type'] == 'expense').fold<double>(0, (a, e) => a + toNum(e['expense_amount']));
          return (id: '${sh['id']}', name: '${sh['name']}', cin: cin, exp: ex);
        }(),
    ];
    final buckets = {
      for (final t in ['sale', 'purchase', 'expense', 'withdraw']) t: list.where((e) => e['entry_type'] == t).fold<double>(0, (a, e) => a + entryAmount(e))
    };
    final full = one != null || type == 'sale';
    final lines = <(String, num, String?)>[
      if (simpleOne) ...[
        ('Cash In', cash, null),
        ('Expense', exp, null),
        ('Balance', cash - exp, null),
      ] else if (full) ...[
        ('Cash Sale', cash, null),
        ('Bank Sale', bank, null),
        ('Credit Sale', credit, null),
        ('Current Due Receivable', due, 'Received from previous due / baki'),
        ('Total Credit Due', credit - due, '(Credit Sale − Due Receivable)'),
        ('POS Sale', pos, null),
        ('Total Sale', total, null),
        ('Plus / Minus', diff, null),
        ('Purchase', pur, null),
        ('Expense', exp, null),
        ('Withdraw', wd, null),
        ('Expected Balance', bank - wd, '(Bank Sale - Withdraw)'),
      ] else ...[
        if (type == 'all') ('Total Sales', buckets['sale']!, null),
        if (type == 'all' || type == 'purchase') ('Total Purchases', buckets['purchase']!, null),
        if (type == 'all' || type == 'expense') ('Total Expenses', buckets['expense']!, null),
        if (type == 'all' || type == 'withdraw') ('Total Withdraws', buckets['withdraw']!, null),
        if (type == 'all') ('Net', buckets['sale']! - buckets['purchase']! - buckets['expense']! - buckets['withdraw']!, null),
      ],
    ];
    final showPos = full && !simpleOne;

    void drill(String label, String kind, double Function(Map) amount) {
      final es = scope.where((e) => e['entry_type'] == kind && amount(e) != 0).toList()..sort((a, b) => '${b['txn_date']}'.compareTo('${a['txn_date']}'));
      showSheet<void>(
        context,
        (c) => ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 0, 16, 20), children: [
          SheetTitle('${tr(label)} · $title'),
          Text('$range · ${sar(es.fold<double>(0, (a, e) => a + amount(e)))}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
          RepTable(
              headers: const ['Date', 'Shop', 'Cashier', 'Amount'],
              rightFrom: 3,
              rows: [
                for (final e in es)
                  (cells: ['${e['txn_date']}', d.shopName(e['shop_id']), d.cashierName(e['cashier_id']), sar(amount(e))], colors: null, onTap: () => _open(e))
              ]),
        ]),
      );
    }

    VoidCallback? tap(String label, String kind, String k) => one == null ? null : () => drill(label, kind, (e) => toNum(e[k]).toDouble());
    final groups = <String, List<double>>{}, groupName = <String, String>{};
    if (type == 'sale') {
      for (final e in list) {
        final k = by == 'shop' ? '${e['shop_id']}' : '${e['cashier_id'] ?? 'unassigned'}';
        groupName[k] = by == 'shop'
            ? d.shopName(e['shop_id'])
            : e['cashier_id'] == null
                ? tr('Unassigned')
                : d.cashierName(e['cashier_id']);
        final g = groups.putIfAbsent(k, () => List.filled(6, 0));
        for (final (i, v)
            in [toNum(e['pos_sale']), entryAmount(e), toNum(e['cash_sale']), toNum(e['bank_sale']), toNum(e['credit_sale']), toNum(e['difference'])].indexed) {
          g[i] += v;
        }
      }
    }
    final gk = groups.keys.toList()
      ..sort((a, b) {
        final r = by == 'shop' ? shopRank(groupName[a]).compareTo(shopRank(groupName[b])) : 0;
        return r != 0 ? r : groups[b]![1].compareTo(groups[a]![1]);
      });
    Color? sign(num v) => v < 0
        ? AppColors.danger
        : v > 0
            ? AppColors.success
            : null;
    const saleHeads = ['Date', 'Shop', 'Cashier', 'POS', 'Cash', 'Bank', 'Credit', 'Total', '+/−'];
    const otherHeads = ['Date', 'Type', 'Shop', 'Cashier', 'Notes', 'Amount'];
    final summary = <(String, num)>[for (final l in lines) (l.$1, l.$2), if (showPos) ('Cash Position', cashPos)];

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (!simpleOne) repTabs(const [('shop', 'Shop Wise'), ('cashier', 'Cashier Wise')], by, (v) => setState(() => by = v)),
      BoxCard(children: [
        const Align(alignment: Alignment.centerLeft, child: SmallCaps('Transaction Type')),
        const SizedBox(height: 4),
        SelectBox(value: type, options: _types, onChanged: (v) => setState(() => type = v)),
        const SizedBox(height: 10),
        MultiPick('Shop', [for (final sh in d.shops) ('${sh['id']}', '${sh['name']}${sh['shop_type'] == 'simple_cash' ? ' · Simple' : ''}')], shopIds,
            () => setState(() {}),
            hint: 'All shops'),
        if (!simpleOne)
          MultiPick(
              'Cashier',
              [for (final c in d.cashiers.where((c) => shopIds.isEmpty || shopIds.contains('${c['shop_id']}'))) ('${c['id']}', '${c['name']}')],
              cashierIds,
              () => setState(() {}),
              hint: 'All cashiers'),
        const Align(alignment: Alignment.centerLeft, child: SmallCaps('Sort Order')),
        const SizedBox(height: 4),
        SelectBox(
            value: asc ? 'asc' : 'desc',
            options: const [('asc', 'Oldest First (Ascending Date)'), ('desc', 'Newest First (Descending Date)')],
            onChanged: (v) => setState(() => asc = v == 'asc')),
      ]),
      const SizedBox(height: 6),
      repTabs(const [('summary', 'Summary Report'), ('detailed', 'Detailed Report')], layout, (v) => setState(() => layout = v)),
      ExportBar(RepExport(
        'Shop Report',
        '$title · $range',
        summary,
        layout == 'summary'
            ? const []
            : type == 'sale'
                ? saleHeads
                : otherHeads,
        layout == 'summary'
            ? const []
            : [
                for (final e in list)
                  type == 'sale'
                      ? [
                          '${e['txn_date']}',
                          d.shopName(e['shop_id']),
                          d.cashierName(e['cashier_id']),
                          toNum(e['pos_sale']),
                          toNum(e['cash_sale']),
                          toNum(e['bank_sale']),
                          toNum(e['credit_sale']),
                          entryAmount(e),
                          toNum(e['difference'])
                        ]
                      : [
                          '${e['txn_date']}',
                          '${e['entry_type']}',
                          d.shopName(e['shop_id']),
                          d.cashierName(e['cashier_id']),
                          or(e['notes'], ''),
                          entryAmount(e)
                        ],
              ],
        rightFrom: type == 'sale' ? 3 : 5,
      )),
      if (layout == 'summary') SummaryStatement(scope: title, range: range, lines: lines, cashPosition: showPos ? cashPos : null),
      if (layout == 'detailed' && simpleOne)
        RepStats([
          stat('Cash In', cash, AppColors.success, tap('Cash In', 'sale', 'cash_sale')),
          stat('Expense', exp, AppColors.danger, tap('Expense', 'expense', 'expense_amount')),
          stat('Balance', cash - exp, cash - exp < 0 ? AppColors.danger : AppColors.success),
        ]),
      if (layout == 'detailed' && !simpleOne) ...[
        RepStats([
          stat('Cash Sale', cash, AppColors.success, tap('Cash Sale', 'sale', 'cash_sale')),
          stat('Bank Sale', bank, AppColors.primary, tap('Bank Sale', 'sale', 'bank_sale')),
          stat('POS Sale', pos, null, tap('POS Sale', 'sale', 'pos_sale')),
          stat('Credit Sale', credit, AppColors.warning, tap('Credit Sale', 'sale', 'credit_sale')),
          stat('Total Sale', total, AppColors.success),
          stat('Plus / Minus', diff, diff < 0 ? AppColors.danger : AppColors.success),
          stat('Purchase', pur, AppColors.warning, tap('Purchase', 'purchase', 'purchase_amount')),
          stat('Expense', exp, AppColors.danger, tap('Expense', 'expense', 'expense_amount')),
          stat('Withdraw', wd, AppColors.primary, tap('Withdraw', 'withdraw', 'withdraw_amount')),
          stat('Expected Bank', bank - wd, bank - wd < 0 ? AppColors.danger : AppColors.primary),
        ]),
        CashPositionCard(cashPos),
      ],
      if (one == null && simple.isNotEmpty)
        RepTable(
          title: 'Simple Shops',
          headers: const ['Shop', 'Cash In', 'Expense', 'Balance'],
          rows: [
            for (final x in simple)
              (
                cells: [x.name, sar(x.cin), sar(x.exp), sar(x.cin - x.exp)],
                colors: [null, AppColors.success, AppColors.danger, x.cin - x.exp < 0 ? AppColors.danger : AppColors.success],
                onTap: () => setState(() => shopIds
                  ..clear()
                  ..add(x.id))
              ),
          ],
        ),
      if (!simpleOne && type == 'sale')
        RepTable(
          title: by == 'shop' ? 'By Shop' : 'By Cashier',
          headers: [by == 'shop' ? 'Shop' : 'Cashier', 'POS', 'Total', 'Cash', 'Bank', 'Credit', '+/−'],
          rightFrom: 1,
          rows: [
            for (final k in gk)
              (
                cells: [groupName[k]!, for (final v in groups[k]!) sar(v)],
                colors: [null, null, null, AppColors.success, AppColors.primary, null, sign(groups[k]![5])],
                onTap: null
              )
          ],
        ),
      if (layout == 'detailed' && type == 'sale')
        RepTable(
          title: 'Entries',
          headers: saleHeads,
          rightFrom: 3,
          empty: 'No entries.',
          rows: [
            for (final e in list)
              (
                cells: [
                  '${e['txn_date']}',
                  d.shopName(e['shop_id']),
                  d.cashierName(e['cashier_id']),
                  sar(e['pos_sale']),
                  sar(e['cash_sale']),
                  sar(e['bank_sale']),
                  sar(e['credit_sale']),
                  sar(entryAmount(e)),
                  sar(e['difference'])
                ],
                colors: [null, null, null, null, AppColors.success, AppColors.primary, null, null, sign(toNum(e['difference']))],
                onTap: () => _open(e),
              ),
          ],
        ),
      if (layout == 'detailed' && type != 'sale')
        RepTable(
          title: '${tr('Entries')} · ${tr(_types.firstWhere((t) => t.$1 == type).$2)}',
          headers: otherHeads,
          rightFrom: 5,
          empty: 'No entries.',
          rows: [
            for (final e in list)
              (
                cells: [
                  '${e['txn_date']}',
                  tr(_types.where((t) => t.$1 == e['entry_type']).firstOrNull?.$2 ?? '${e['entry_type']}'),
                  d.shopName(e['shop_id']),
                  d.cashierName(e['cashier_id']),
                  or(e['notes'], '—'),
                  sar(entryAmount(e))
                ],
                colors: [
                  null,
                  e['entry_type'] == 'sale'
                      ? AppColors.success
                      : e['entry_type'] == 'expense'
                          ? AppColors.danger
                          : e['entry_type'] == 'purchase'
                              ? AppColors.warning
                              : AppColors.primary
                ],
                onTap: () => _open(e),
              ),
          ],
        ),
    ]);
  }

  void _open(Map e) {
    final d = widget.d, sale = e['entry_type'] == 'sale';
    showRecordSheet(
        context,
        _types.where((t) => t.$1 == e['entry_type']).firstOrNull?.$2 ?? 'Entry',
        [
          ('Date', fmtDate(e['txn_date'])),
          ('Shop', d.shopName(e['shop_id'])),
          ('Cashier', d.cashierName(e['cashier_id'])),
          if (sale) ...[
            ('POS Sale', sar(e['pos_sale'])),
            ('Cash Sale', sar(e['cash_sale'])),
            ('Bank Sale', sar(e['bank_sale'])),
            ('Credit Sale', sar(e['credit_sale'])),
            ('Current Due Receivable', sar(e['due_receivable'])),
            ('Total Sale', sar(entryAmount(e))),
            ('Plus / Minus', sar(e['difference'])),
          ] else
            ('Amount', sar(entryAmount(e))),
          ('Notes', or(e['notes'], '')),
        ],
        attachment: e['attachment_url']?.toString());
  }
}
