// Port of src/routes/_app/reports.tsx (All / Shop / Transaction / Employee) + components/wholesale-report.tsx.
import 'package:flutter/material.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../core/calc.dart';
import '../core/export_kit.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/log.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../logic/money.dart';
import '../ui/widgets.dart';

part 'reports_txn_report.dart';

const txnLabels = {
  'cash_in': 'Cash In', 'cash_out': 'Cash Out', 'bank_withdraw': 'Bank Withdraw', 'purchase': 'Warehouse Purchase',
  'expense': 'Expense', 'supervisor_payment': 'Supervisor Payment', 'adjustment': 'Adjustment',
};

double entryAmount(Map e) {
  switch (e['entry_type']) {
    case 'sale':
      return (e['total_sale'] != null ? toNum(e['total_sale']) : toNum(e['cash_sale']) + toNum(e['bank_sale']) + toNum(e['credit_sale'])).toDouble();
    case 'purchase':
      return toNum(e['purchase_amount']).toDouble();
    case 'expense':
      return toNum(e['expense_amount']).toDouble();
    case 'withdraw':
      return toNum(e['withdraw_amount']).toDouble();
  }
  return 0;
}

void shareSummary(BuildContext context, String title, String meta, List<(String, num)> summary, [List<String> lines = const []]) {
  final b = StringBuffer('*$title*\n$meta\n\n');
  for (final s in summary) {
    b.writeln('${s.$1}: ${sar(s.$2)}');
  }
  if (lines.isNotEmpty) {
    b.writeln();
    for (final l in lines.take(80)) {
      b.writeln(l);
    }
  }
  final file = '${title.replaceAll(' ', '-').toLowerCase()}-${riyadhToday()}';
  showSheet(context, (c) => Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(
          leading: const Icon(Icons.picture_as_pdf_outlined),
          title: Text(tr('Export PDF')),
          onTap: () {
            Navigator.pop(c);
            sharePdf('$file.pdf', [
              pdfHeader(title, subtitle: meta),
              pdfSummary([for (final s in summary) [s.$1, xMoney(s.$2)]], title: 'Summary'),
              if (lines.isNotEmpty) ...[
                pw.SizedBox(height: 12),
                ptext('Details', size: 12, bold: true),
                pdfTable(['#', 'Detail'], [for (var i = 0; i < lines.length; i++) ['${i + 1}', lines[i]]], widths: {0: .4, 1: 8}),
              ],
            ], text: title).catchError((e) => toastError(e));
          },
        ),
        ListTile(
          leading: const Icon(Icons.table_chart_outlined),
          title: Text(tr('Excel')),
          onTap: () {
            Navigator.pop(c);
            shareExcel('$file.xlsx', {
              'Summary': [['Item', 'Amount (SAR)'], for (final s in summary) [s.$1, s.$2]],
              if (lines.isNotEmpty) 'Details': [['#', 'Detail'], for (var i = 0; i < lines.length; i++) [i + 1, lines[i]]],
            }).catchError((e) => toastError(e));
          },
        ),
        ListTile(leading: const Icon(Icons.text_snippet_outlined), title: Text(tr('Share as text')), onTap: () { Navigator.pop(c); Share.share(b.toString()); }),
      ]));
}

class ReportData {
  final List<Map<String, dynamic>> txns, shops, cashiers, parties, wh, shopEntries, categories, employees, employeeEntries;
  final Map<String, dynamic>? settings;
  /// Current wholesale balances (web audit phase 2: Master Summary shows current, not historical, warehouse value and due).
  final WholesaleFinancials wholesale;
  ReportData(this.txns, this.shops, this.cashiers, this.parties, this.wh, this.shopEntries, this.categories, this.settings, this.employees, this.employeeEntries, this.wholesale);
  String shopName(dynamic id) => id == null ? '—' : '${shops.where((s) => s['id'] == id).firstOrNull?['name'] ?? '—'}';
  String cashierName(dynamic id) => id == null ? '—' : '${cashiers.where((s) => s['id'] == id).firstOrNull?['name'] ?? '—'}';
}

Future<ReportData> loadReportData() async {
  // Each query answers on its own: while offline, a table with no copy on the phone
  // contributes "no data" instead of failing the whole page.
  dynamic part(dynamic Function() fn) =>
      fn().then<dynamic>(
        (v) => v,
        onError: (Object e, StackTrace st) {
          logError('reports:load', e, st);
          return null;
        },
      );
  final r = await Future.wait<dynamic>([
    part(() => fetchAllRows(() => db.from('transactions').select().eq('is_deleted', false).order('txn_date', ascending: false).order('id'))),
    part(() => db.from('shops').select().eq('is_deleted', false)),
    part(() => db.from('cashiers').select().eq('is_deleted', false)),
    part(() => db.from('parties').select().eq('is_deleted', false).order('name')),
    part(() => fetchAllRows(() => db.from('warehouse_ledger').select().eq('is_deleted', false).order('txn_date', ascending: false).order('id'))),
    part(() => fetchAllRows(() => db.from('shop_entries').select().eq('is_deleted', false).order('txn_date', ascending: false).order('id'))),
    part(() => db.from('categories').select().eq('is_deleted', false)),
    part(() => db.from('app_settings').select().eq('id', 1).maybeSingle()),
    part(() => db.from('employees').select().eq('is_deleted', false).order('name')),
    part(() => fetchAllRows(() => db.from('employee_entries').select().eq('is_deleted', false).order('txn_date', ascending: false).order('id'))),
    part(() => fetchWholesaleFinancials()),
  ]);
  return ReportData(rows(r[0]), sortShops(rows(r[1])), rows(r[2]), rows(r[3]), rows(r[4]), rows(r[5]), rows(r[6]), r[7] as Map<String, dynamic>?, rows(r[8]), rows(r[9]), (r[10] as WholesaleFinancials?) ?? WholesaleFinancials(0, 0, 0, 0, 0, 0, 0, 0, 0));
}

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});
  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  String tab = 'all';
  late String from, to;
  String? gTab, gFrom, gTo;
  int gen = 0;
  Future<ReportData>? data;

  @override
  void initState() {
    super.initState();
    final wd = DateTime.parse(WorkingDate.instance.date);
    from = ymd(wd.subtract(const Duration(days: 30)));
    to = ymd(wd);
  }

  void _generate({bool force = false}) {
    setState(() {
      if (force || data == null) data = loadReportData();
      gTab = tab;
      gFrom = from;
      gTo = to;
      gen++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final changed = gTab != null && '$gTab|$gFrom|$gTo' != '$tab|$from|$to';
    return ListView(padding: const EdgeInsets.fromLTRB(14, 8, 14, 24), children: [
      IconTabCard(
        items: const [('all', 'All', Icons.grid_view_outlined), ('shop', 'Shop', Icons.storefront_outlined), ('transaction', 'Transaction', Icons.swap_horiz), ('employee', 'Employee', Icons.people_outline)],
        value: tab == 'wholesale' ? '' : tab,
        onChanged: (v) => setState(() => tab = v),
      ),
      const SizedBox(height: 10),
      Align(
        alignment: Alignment.centerLeft,
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: () => setState(() => tab = 'wholesale'),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: tab == 'wholesale' ? AppColors.primary.withValues(alpha: .12) : AppColors.soft.withValues(alpha: .5),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: tab == 'wholesale' ? AppColors.primary.withValues(alpha: .5) : AppColors.border),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.storefront_outlined, size: 13, color: tab == 'wholesale' ? AppColors.primary : AppColors.muted),
              const SizedBox(width: 5),
              Text(tr('WholeSale Report'), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: tab == 'wholesale' ? AppColors.primary : AppColors.foreground)),
            ]),
          ),
        ),
      ),
      Panel(
        child: Column(children: [
          Row(children: [
            Expanded(child: DateField(label: 'From', value: from, onChanged: (v) => setState(() => from = v))),
            const SizedBox(width: 8),
            Expanded(child: DateField(label: 'To', value: to, onChanged: (v) => setState(() => to = v))),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            for (final n in const [7, 30]) ...[
              if (n == 30) const SizedBox(width: 8),
              Expanded(
                child: SizedBox(
                  height: 34,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 34), padding: EdgeInsets.zero, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                    onPressed: () {
                      final wd = DateTime.parse(WorkingDate.instance.date);
                      setState(() {
                        from = ymd(wd.subtract(Duration(days: n)));
                        to = ymd(wd);
                      });
                    },
                    child: Text('${n}d', style: const TextStyle(fontSize: 12.5)),
                  ),
                ),
              ),
            ],
          ]),
        ]),
      ),
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr(changed ? 'Filters changed — tap Generate' : 'Pick a date range and tap Generate Report.'), style: TextStyle(fontSize: 12.5, color: changed ? AppColors.warning : AppColors.foreground)),
          const SizedBox(height: 8),
          Row(children: [
            SizedBox(
              width: 150,
              child: GradientButton(gTab == null ? 'Generate Report' : (changed ? 'Generate' : 'Re-generate'), key: const Key('rep-generate'), height: 36, onPressed: () => _generate()),
            ),
            if (gTab != null) ...[const SizedBox(width: 8), TextButton(onPressed: () => _generate(force: true), child: Text(tr('Refresh')))],
          ]),
        ]),
      ),
      if (gTab == null)
        Panel(
          padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
          child: Column(children: [
            Icon(Icons.description_outlined, size: 30, color: AppColors.muted),
            const SizedBox(height: 8),
            Text(tr('No report generated yet'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
            const SizedBox(height: 4),
            Text(tr('Reports stay paused for speed. Choose your tab and date range, then tap Generate Report.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: AppColors.muted)),
          ]),
        )
      else if (gTab == 'wholesale')
        WholesaleReport(key: ValueKey('ws$gen'), from: gFrom!, to: gTo!)
      else
        FutureBuilder<ReportData>(
          future: data,
          builder: (c, s) {
            if (s.hasError) return ErrorView(friendlyError(s.error!), onRetry: () => _generate(force: true));
            if (!s.hasData) return const Padding(padding: EdgeInsets.all(30), child: Loading());
            final d = s.data!;
            bool inRange(dynamic x) => '$x'.compareTo(gFrom!) >= 0 && '$x'.compareTo(gTo!) <= 0;
            return switch (gTab) {
              'shop' => ShopReport(key: ValueKey('s$gen'), d: d, from: gFrom!, to: gTo!, inRange: inRange),
              'transaction' => TxnReport(key: ValueKey('t$gen'), d: d, from: gFrom!, to: gTo!, inRange: inRange),
              'employee' => EmployeeReport(key: ValueKey('e$gen'), d: d, from: gFrom!, to: gTo!, inRange: inRange),
              _ => AllReport(d: d, from: gFrom!, to: gTo!, inRange: inRange),
            };
          },
        ),
    ]);
  }
}

Widget _grid(List<(String, num, Color?)> items) => GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      childAspectRatio: 1.9,
      children: [for (final i in items) StatTile(i.$1, i.$2, color: i.$3)],
    );

class AllReport extends StatelessWidget {
  final ReportData d;
  final String from, to;
  final bool Function(dynamic) inRange;
  const AllReport({super.key, required this.d, required this.from, required this.to, required this.inRange});

  @override
  Widget build(BuildContext context) {
    double sumType(String t) => d.txns.where((x) => x['type'] == t).fold(0.0, (s, x) => s + toNum(x['amount']));
    final opening = d.shops.fold<double>(0, (s, x) => s + toNum(x['opening_cash']));
    final cashIn = sumType('cash_in'), cashOut = sumType('cash_out'), bankWithdraw = sumType('bank_withdraw'), purchases = sumType('purchase');
    final expenses = sumType('expense') + sumType('supervisor_payment'), adjustments = sumType('adjustment');
    final cashInHand = opening + cashIn + bankWithdraw - cashOut - purchases - expenses + adjustments;
    final bankBalance = -bankWithdraw;
    final totalExpense = cashOut + purchases + expenses;
    // Current balances, not historical stock at the selected end date (same as web reports.tsx).
    final dueRecv = d.wholesale.receivable.toDouble();
    final whValue = d.wholesale.warehouseValue.toDouble();
    final net = cashInHand + bankBalance + whValue - totalExpense;
    final summary = <(String, num)>[('Cash In Hand', cashInHand), ('Bank Balance', bankBalance), ('Current Warehouse Value', whValue), ('Total Expense', totalExpense), ('Current Due Receivable', dueRecv), ('Net Position', net)];
    final recent = <Map<String, dynamic>>[
      for (final t in d.txns.where((t) => inRange(t['txn_date'])))
        {'date': t['txn_date'], 'kind': 'Transaction', 'label': '${txnLabels[t['type']] ?? t['type']} · ${d.shopName(t['shop_id'])}', 'amount': toNum(t['amount']), 'sign': t['type'] == 'cash_in' ? 1 : -1},
      for (final e in d.shopEntries.where((e) => inRange(e['txn_date'])))
        {
          'date': e['txn_date'], 'kind': 'Shop', 'label': '${e['entry_type']} · ${d.shopName(e['shop_id'])}',
          'amount': e['entry_type'] == 'sale' ? toNum(e['cash_sale']) + toNum(e['bank_sale']) : toNum(e['purchase_amount']) + toNum(e['withdraw_amount']),
          'sign': e['entry_type'] == 'purchase' ? -1 : 1,
        },
      for (final e in d.wh.where((e) => inRange(e['txn_date'])))
        {'date': e['txn_date'], 'kind': 'Warehouse', 'label': '${e['entry_type']} · ${e['party_name'] ?? ''}', 'amount': toNum(e['amount']), 'sign': e['entry_type'] == 'warehouse_purchase' || e['entry_type'] == 'supplier_payment' ? -1 : 1},
    ]..sort((a, b) => '${b['date']}'.compareTo('${a['date']}'));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Align(alignment: Alignment.centerRight, child: IconButton(icon: const Icon(Icons.share), onPressed: () => shareSummary(context, 'Master Summary', '$from → $to', summary))),
      _grid([for (final s in summary) (s.$1, s.$2, s.$1 == 'Total Expense' ? AppColors.danger : null)]),
      SectionCard(
        title: 'Recent activity',
        child: Column(children: [
          if (recent.isEmpty) Text(tr('No activity in range.')),
          for (final r in recent.take(25))
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text('${r['label']}'),
              subtitle: Text('${r['date']} · ${tr('${r['kind']}')}'),
              trailing: Text('${r['sign'] > 0 ? '+' : '−'}${sar(r['amount'])}', style: TextStyle(fontWeight: FontWeight.w700, color: r['sign'] > 0 ? AppColors.success : AppColors.danger)),
            ),
        ]),
      ),
    ]);
  }
}

class ShopReport extends StatefulWidget {
  final ReportData d;
  final String from, to;
  final bool Function(dynamic) inRange;
  const ShopReport({super.key, required this.d, required this.from, required this.to, required this.inRange});
  @override
  State<ShopReport> createState() => _ShopReportState();
}

class _ShopReportState extends State<ShopReport> {
  String type = 'sale';
  final shopIds = <String>{}, cashierIds = <String>{};
  bool asc = true;

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    final erp = d.shops.where((s) => s['shop_type'] != 'simple_cash').map((s) => '${s['id']}').toSet();
    bool cOk(dynamic c) => cashierIds.isEmpty || cashierIds.contains('$c');
    final rowsL = d.shopEntries.where((e) => widget.inRange(e['txn_date']) && (type == 'all' || e['entry_type'] == type) && (shopIds.isNotEmpty ? shopIds.contains('${e['shop_id']}') : erp.contains('${e['shop_id']}')) && cOk(e['cashier_id'])).toList();
    String ck(dynamic c) => c == null ? '~~unassigned' : d.cashierName(c).toLowerCase();
    rowsL.sort((a, b) {
      final da = '${a['txn_date'] ?? ''}', db2 = '${b['txn_date'] ?? ''}';
      if (da != db2) return asc ? da.compareTo(db2) : db2.compareTo(da);
      final c = ck(a['cashier_id']).compareTo(ck(b['cashier_id']));
      return c != 0 ? c : '${a['id']}'.compareTo('${b['id']}');
    });
    double s(String k) => rowsL.where((e) => e['entry_type'] == 'sale').fold(0.0, (a, e) => a + toNum(e[k]));
    final total = rowsL.where((e) => e['entry_type'] == 'sale').fold<double>(0, (a, e) => a + entryAmount(e));
    final scope = d.shopEntries.where((e) => widget.inRange(e['txn_date']) && (shopIds.isNotEmpty ? shopIds.contains('${e['shop_id']}') : erp.contains('${e['shop_id']}')) && cOk(e['cashier_id']));
    double x(String t, String k) => scope.where((e) => e['entry_type'] == t).fold(0.0, (a, e) => a + toNum(e[k]));
    final pos = computeShopPositions(d.shops, d.shopEntries);
    final cashPos = (shopIds.isNotEmpty ? shopIds : erp).fold<double>(0, (a, id) => a + (pos.byId[id] ?? 0));
    final simple = d.shops.where((s) => s['shop_type'] == 'simple_cash').map((s) {
      final es = d.shopEntries.where((e) => e['shop_id'] == s['id'] && widget.inRange(e['txn_date']));
      final cin = es.where((e) => e['entry_type'] == 'sale').fold<double>(0, (a, e) => a + toNum(e['cash_sale']));
      final ex = es.where((e) => e['entry_type'] == 'expense').fold<double>(0, (a, e) => a + toNum(e['expense_amount']));
      return (s['name'], cin, ex);
    }).toList();
    final cashierOpts = d.cashiers.where((c) => shopIds.isEmpty || shopIds.contains('${c['shop_id']}')).toList();
    final summary = <(String, num)>[
      ('Cash Sale', s('cash_sale')), ('Bank Sale', s('bank_sale')), ('POS Sale', s('pos_sale')), ('Credit Sale', s('credit_sale')),
      ('Current Due Receivable', s('due_receivable')), ('Difference', s('difference')), ('Total Sale', total),
      ('Withdraw', x('withdraw', 'withdraw_amount')), ('Purchase', x('purchase', 'purchase_amount')), ('Expense', x('expense', 'expense_amount')), ('Cash Position', cashPos),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 6, children: [
        for (final t in const [['sale', 'Sale'], ['purchase', 'Purchase'], ['expense', 'Expense'], ['withdraw', 'Withdraw'], ['all', 'All']])
          ChoiceChip(label: Text(tr(t[1])), selected: type == t[0], onSelected: (_) => setState(() => type = t[0])),
      ]),
      Wrap(spacing: 6, children: [
        for (final sh in d.shops.where((s) => s['shop_type'] != 'simple_cash'))
          FilterChip(label: Text('${sh['name']}'), selected: shopIds.contains('${sh['id']}'), onSelected: (v) => setState(() => v ? shopIds.add('${sh['id']}') : shopIds.remove('${sh['id']}'))),
      ]),
      if (cashierOpts.isNotEmpty)
        Wrap(spacing: 6, children: [
          for (final c in cashierOpts)
            FilterChip(label: Text('${c['name']}', style: const TextStyle(fontSize: 12)), selected: cashierIds.contains('${c['id']}'), onSelected: (v) => setState(() => v ? cashierIds.add('${c['id']}') : cashierIds.remove('${c['id']}'))),
        ]),
      Row(children: [
        Expanded(child: Text(shopIds.isEmpty ? tr('All Shops') : shopIds.map((i) => d.shopName(i)).join(' + '), style: const TextStyle(fontWeight: FontWeight.w700))),
        IconButton(icon: Icon(asc ? Icons.arrow_upward : Icons.arrow_downward), onPressed: () => setState(() => asc = !asc)),
        IconButton(
          icon: const Icon(Icons.share),
          onPressed: () => shareSummary(context, 'Shop Report', '${widget.from} → ${widget.to}', summary,
              [for (final e in rowsL) '${e['txn_date']} · ${d.shopName(e['shop_id'])} · ${d.cashierName(e['cashier_id'])} · ${e['entry_type']} · ${sar(entryAmount(e))}']),
        ),
      ]),
      _grid([for (final x in summary) (x.$1, x.$2, x.$1 == 'Difference' && x.$2 < 0 ? AppColors.danger : null)]),
      if (shopIds.isEmpty && simple.isNotEmpty)
        SectionCard(
          title: 'Simple Cash shops',
          child: Column(children: [for (final s0 in simple) KV('${s0.$1}', '${tr('In')} ${num2(s0.$2)} · ${tr('Exp')} ${num2(s0.$3)} · ${sar(s0.$2 - s0.$3)}')]),
        ),
      SectionCard(
        title: '${tr('Entries')} (${rowsL.length})',
        child: Column(children: [
          if (rowsL.isEmpty) Text(tr('No entries in range.')),
          for (final e in rowsL.take(300))
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text('${e['txn_date']} · ${d.shopName(e['shop_id'])} · ${d.cashierName(e['cashier_id'])}'),
              subtitle: e['entry_type'] == 'sale'
                  ? Text('Cash ${num2(e['cash_sale'])} · Bank ${num2(e['bank_sale'])} · POS ${num2(e['pos_sale'])} · Credit ${num2(e['credit_sale'])} · Diff ${num2(e['difference'])}', style: const TextStyle(fontSize: 11))
                  : Text(tr('${e['entry_type']}')),
              trailing: Text(sar(entryAmount(e)), style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
        ]),
      ),
    ]);
  }
}
