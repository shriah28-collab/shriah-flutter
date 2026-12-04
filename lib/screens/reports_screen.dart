// Port of src/routes/_app/reports.tsx (All / Shop / Transaction / Employee) + components/wholesale-report.tsx.
import 'package:flutter/material.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../core/calc.dart';
import '../core/export_kit.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/widgets.dart';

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
  ReportData(this.txns, this.shops, this.cashiers, this.parties, this.wh, this.shopEntries, this.categories, this.settings, this.employees, this.employeeEntries);
  String shopName(dynamic id) => id == null ? '—' : '${shops.where((s) => s['id'] == id).firstOrNull?['name'] ?? '—'}';
  String cashierName(dynamic id) => id == null ? '—' : '${cashiers.where((s) => s['id'] == id).firstOrNull?['name'] ?? '—'}';
}

Future<ReportData> loadReportData() async {
  final r = await Future.wait<dynamic>([
    db.from('transactions').select().eq('is_deleted', false).order('txn_date', ascending: false),
    db.from('shops').select().eq('is_deleted', false),
    db.from('cashiers').select().eq('is_deleted', false),
    db.from('parties').select().eq('is_deleted', false).order('name'),
    db.from('warehouse_ledger').select().eq('is_deleted', false).order('txn_date', ascending: false),
    fetchAllRows(() => db.from('shop_entries').select().eq('is_deleted', false).order('txn_date', ascending: false).order('id')),
    db.from('categories').select().eq('is_deleted', false),
    db.from('app_settings').select().eq('id', 1).maybeSingle(),
    db.from('employees').select().eq('is_deleted', false).order('name'),
    fetchAllRows(() => db.from('employee_entries').select().eq('is_deleted', false).order('txn_date', ascending: false).order('id')),
  ]);
  return ReportData(rows(r[0]), sortShops(rows(r[1])), rows(r[2]), rows(r[3]), rows(r[4]), rows(r[5]), rows(r[6]), r[7] as Map<String, dynamic>?, rows(r[8]), rows(r[9]));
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
    final openingStock = toNum(d.settings?['opening_stock_value']).toDouble(), openingDue = toNum(d.settings?['opening_due_receivable']).toDouble();
    final partyDue = d.parties.fold<double>(0, (s, p) => s + toNum(p['opening_due'])), partyAdv = d.parties.fold<double>(0, (s, p) => s + toNum(p['opening_advance']));
    double whP = 0, whS = 0, whDue = 0;
    for (final e in d.wh) {
      final amt = toNum(e['amount']).toDouble(), due = toNum(e['remaining_due']).toDouble();
      if (e['entry_type'] == 'warehouse_purchase') {
        whP += amt;
      } else if (e['entry_type'] == 'warehouse_sale') {
        whS += amt;
        if (e['payment_status'] == 'credit') {
          whDue += amt;
        } else if (e['payment_status'] == 'partial') {
          whDue += due;
        }
      } else if (e['entry_type'] == 'payment_received') {
        whDue -= amt;
      }
    }
    final dueRecv = (openingDue + partyDue + whDue - partyAdv).clamp(0, double.infinity).toDouble();
    final whValue = openingStock + dueRecv + whP - whS;
    final net = cashInHand + bankBalance + whValue - totalExpense;
    final summary = <(String, num)>[('Cash In Hand', cashInHand), ('Bank Balance', bankBalance), ('Warehouse Value', whValue), ('Total Expense', totalExpense), ('Due Receivable', dueRecv), ('Net Position', net)];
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
      ('Due Receivable', s('due_receivable')), ('Difference', s('difference')), ('Total Sale', total),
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
