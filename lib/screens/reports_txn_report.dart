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
          '${fmtRange(widget.from, widget.to)} · ${list.length} txns',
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
          '${fmtRange(widget.from, widget.to)} · ${empRows.length} employees',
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
              date: fmtRange(widget.from, widget.to),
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
