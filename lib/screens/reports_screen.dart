// Port of src/routes/_app/reports.tsx (All / Shop / Transaction / Employee) + components/wholesale-report.tsx.
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../ui/lucide.dart';
import '../core/calc.dart';
import '../core/export_kit.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../logic/money.dart';
import '../ui/attachments.dart';
import '../ui/share_card.dart';
import '../ui/widgets.dart';
import '../ui/load_state.dart';
import '../logic/shop_totals.dart';
import '../logic/payments.dart';
import '../logic/profit.dart';
import '../ui/kept_pages.dart';
import 'wholesale/invoice.dart';

part 'reports_txn_report.dart';
part 'reports_widgets.dart';
part 'reports_shop_report.dart';
part 'reports_txn_report_wholesale_report.dart';

const txnLabels = {
  'cash_in': 'Cash In',
  'cash_out': 'Cash Out',
  'bank_withdraw': 'Bank Withdraw',
  'purchase': 'Warehouse Purchase',
  'expense': 'Expense',
  'supervisor_payment': 'Supervisor Payment',
  'adjustment': 'Adjustment',
};

double entryAmount(Map e) {
  switch (e['entry_type']) {
    case 'sale':
      return shopSale(e);
    case 'purchase':
      return toNum(e['purchase_amount']).toDouble();
    case 'expense':
      return toNum(e['expense_amount']).toDouble();
    case 'withdraw':
      return toNum(e['withdraw_amount']).toDouble();
  }
  return 0;
}

class ReportData {
  final List<Map<String, dynamic>> txns, shops, cashiers, parties, wh, shopEntries, categories, employees, employeeEntries;
  final Map<String, dynamic>? settings;

  /// Current wholesale balances (web audit phase 2: Master Summary shows current, not historical, warehouse value and due).
  final WholesaleFinancials? wholesale;
  final List<Map<String, dynamic>>? shopSums;

  /// Parts that could not be read. A report that needs one of them is not shown with a wrong total.
  final List<String> failed;
  ReportData(this.txns, this.shops, this.cashiers, this.parties, this.wh, this.shopEntries, this.categories, this.settings, this.employees,
      this.employeeEntries, this.wholesale, this.shopSums, this.failed);
  String shopName(dynamic id) => id == null ? '—' : '${shops.where((s) => s['id'] == id).firstOrNull?['name'] ?? '—'}';
  String cashierName(dynamic id) => id == null ? '—' : '${cashiers.where((s) => s['id'] == id).firstOrNull?['name'] ?? '—'}';
}

Future<ReportData> loadReportData() async {
  // Each read answers on its own; the ones that fail are named on the page.
  final p = LoadParts();
  Future<List<Map<String, dynamic>>?> list(String name, dynamic Function() read) => p.get(name, () async => rows(await read()));
  final r = await Future.wait<dynamic>([
    list('Transactions',
        () => fetchAllRows(() => db.from('transactions').select().eq('is_deleted', false).order('txn_date', ascending: false).order('id'), complete: true)),
    list('Shops', () => db.from('shops').select().eq('is_deleted', false)),
    list('Cashiers', () => db.from('cashiers').select().eq('is_deleted', false)),
    list('Suppliers', () => db.from('parties').select().eq('is_deleted', false).order('name')),
    list('Warehouse',
        () => fetchAllRows(() => db.from('warehouse_ledger').select().eq('is_deleted', false).order('txn_date', ascending: false).order('id'), complete: true)),
    list('Shop entries',
        () => fetchAllRows(() => db.from('shop_entries').select().eq('is_deleted', false).order('txn_date', ascending: false).order('id'), complete: true)),
    list('Categories', () => db.from('categories').select().eq('is_deleted', false)),
    p.get('Settings', () => db.from('app_settings').select().eq('id', 1).maybeSingle()),
    list('Employees', () => db.from('employees').select().eq('is_deleted', false).order('name')),
    list('Employee entries',
        () => fetchAllRows(() => db.from('employee_entries').select().eq('is_deleted', false).order('txn_date', ascending: false).order('id'), complete: true)),
    p.get('Wholesale', fetchWholesaleFinancials),
    p.get('Shop cash', fetchShopSums),
  ]);
  return ReportData(rows(r[0]), sortShops(rows(r[1])), rows(r[2]), rows(r[3]), rows(r[4]), rows(r[5]), rows(r[6]), r[7] as Map<String, dynamic>?, rows(r[8]),
      rows(r[9]), r[10] as WholesaleFinancials?, r[11] as List<Map<String, dynamic>>?, p.failed);
}

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});
  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> with ReloadOnShow {
  /// The open report is made again from today's numbers; its choices stay.
  @override
  void onShown() {
    if (data == null) return;
    final d = loadReportData();
    d.then((_) => mounted ? setState(() => data = d) : null, onError: (Object e) => toastError(e));
  }

  String tab = 'all';
  late String from, to;
  String? gTab, gFrom, gTo;
  DateTime? lastGen;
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
      lastGen = DateTime.now();
    });
  }

  @override
  Widget build(BuildContext context) {
    final changed = gTab != null && '$gTab|$gFrom|$gTo' != '$tab|$from|$to';
    return ListView(padding: const EdgeInsets.fromLTRB(14, 8, 14, 24), children: [
      IconTabCard(
        items: const [
          ('all', 'All', Lucide.layoutGrid),
          ('shop', 'Shop', Lucide.store),
          ('transaction', 'Transaction', Lucide.arrowLeftRight),
          ('employee', 'Employee', Lucide.users)
        ],
        value: tab == 'wholesale' ? '' : tab,
        onChanged: (v) => setState(() => tab = v),
      ),
      const SizedBox(height: 10),
      Align(
        alignment: Alignment.centerLeft,
        child: InkWell(
          borderRadius: BorderRadius.circular(99),
          onTap: () => setState(() => tab = 'wholesale'),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: tab == 'wholesale' ? AppColors.primary.withValues(alpha: .12) : AppColors.soft.withValues(alpha: .5),
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: tab == 'wholesale' ? AppColors.primary.withValues(alpha: .5) : AppColors.border),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Lucide.store, size: 13, color: tab == 'wholesale' ? AppColors.primary : AppColors.muted),
              const SizedBox(width: 5),
              Text(tr('WholeSale Report'),
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: tab == 'wholesale' ? AppColors.primary : AppColors.foreground)),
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
                    style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 34), padding: EdgeInsets.zero, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                    onPressed: () {
                      final wd = DateTime.parse(WorkingDate.instance.date);
                      setState(() {
                        from = ymd(wd.subtract(Duration(days: n)));
                        to = ymd(wd);
                      });
                    },
                    child: Text('${n}d', style: const TextStyle(fontSize: 13)),
                  ),
                ),
              ),
            ],
          ]),
        ]),
      ),
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (gTab == null)
            Text(tr('Pick a date range and tap Generate Report.'), style: TextStyle(fontSize: 12, color: AppColors.muted))
          else
            Text.rich(
              TextSpan(style: TextStyle(fontSize: 12, color: AppColors.muted), children: [
                TextSpan(text: '${tr('Last generated')}: '),
                TextSpan(text: DateFormat('MMM d, HH:mm').format(lastGen!), style: TextStyle(fontWeight: FontWeight.w600, color: AppColors.foreground)),
                if (changed) TextSpan(text: '  · ${tr('filters changed')}', style: const TextStyle(color: AppColors.warning)),
              ]),
            ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
                key: const Key('rep-generate'),
                onPressed: () => _generate(force: gTab != null && !changed),
                child: FitText(tr(gTab == null || changed ? 'Generate Report' : 'Refresh Report'))),
          ),
        ]),
      ),
      if (gTab == null)
        Panel(
          padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
          child: Column(children: [
            Icon(Lucide.fileText, size: 30, color: AppColors.muted),
            const SizedBox(height: 8),
            Text(tr('No report generated yet'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
            const SizedBox(height: 4),
            Text(tr('Reports stay paused for speed. Choose your tab and date range, then tap Generate Report.'),
                textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: AppColors.muted)),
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
            const needs = {
              'all': ['Transactions', 'Shops', 'Shop entries', 'Warehouse', 'Wholesale'],
              'shop': ['Shops', 'Shop entries', 'Shop cash'],
              'transaction': ['Transactions'],
              'employee': ['Employees', 'Employee entries'],
            };
            final missing = d.failed.where((f) => (needs[gTab] ?? needs['all']!).contains(f)).toList();
            if (missing.isNotEmpty) return MissingParts(missing, () async => _generate(force: true));
            bool inRange(dynamic x) => '$x'.compareTo(gFrom!) >= 0 && '$x'.compareTo(gTo!) <= 0;
            return switch (gTab) {
              'shop' => ShopReport(key: ValueKey('s$gen'), d: d, from: gFrom!, to: gTo!, inRange: inRange),
              'transaction' => TxnReport(key: ValueKey('t$gen'), d: d, from: gFrom!, to: gTo!, inRange: inRange),
              'employee' => EmployeeReport(
                  key: ValueKey('e$gen'),
                  d: d,
                  from: gFrom!,
                  to: gTo!,
                  inRange: inRange,
                  onRange: (f, t) {
                    from = f;
                    to = t;
                    _generate();
                  },
                ),
              _ => AllReport(d: d, from: gFrom!, to: gTo!, inRange: inRange),
            };
          },
        ),
    ]);
  }
}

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
    final dueRecv = d.wholesale!.receivable;
    final whValue = d.wholesale!.warehouseValue;
    final net = cashInHand + bankBalance + whValue - totalExpense;
    final summary = <(String, num)>[
      ('Cash In Hand', cashInHand),
      ('Bank Balance', bankBalance),
      ('Current Warehouse Value', whValue),
      ('Total Expense', totalExpense),
      ('Current Due Receivable', dueRecv),
      ('Net Position', net)
    ];
    final recent = <Map<String, dynamic>>[
      for (final t in d.txns.where((t) => inRange(t['txn_date'])))
        {
          'date': t['txn_date'],
          'kind': 'Transaction',
          'label': '${txnLabels[t['type']] ?? t['type']} · ${d.shopName(t['shop_id'])}',
          'amount': toNum(t['amount']),
          'sign': t['type'] == 'cash_in' ? 1 : -1
        },
      for (final e in d.shopEntries.where((e) => inRange(e['txn_date'])))
        {
          'date': e['txn_date'],
          'kind': 'Shop',
          'label': '${e['entry_type']} · ${d.shopName(e['shop_id'])}',
          'amount': entryAmount(e),
          'sign': e['entry_type'] == 'purchase' || e['entry_type'] == 'expense' ? -1 : 1,
        },
      for (final e in d.wh.where((e) => inRange(e['txn_date'])))
        {
          'date': e['txn_date'],
          'kind': 'Warehouse',
          'label': '${e['entry_type']} · ${e['party_name'] ?? ''}',
          'amount': toNum(e['amount']),
          'sign': e['entry_type'] == 'warehouse_purchase' || e['entry_type'] == 'supplier_payment' ? -1 : 1
        },
    ]..sort((a, b) => '${b['date']}'.compareTo('${a['date']}'));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ExportBar(RepExport(
          'Master Summary',
          fmtRange(from, to),
          summary,
          const ['Date', 'Kind', 'Detail', 'Amount'],
          [
            for (final r in recent) ['${r['date']}', '${r['kind']}', '${r['label']}', (r['sign'] as int) * toNum(r['amount'])]
          ],
          rightFrom: 3)),
      RepStats([
        stat('Cash In Hand', cashInHand, AppColors.success),
        stat('Bank Balance', bankBalance, AppColors.primary),
        stat('Current Warehouse Value', whValue),
        stat('Total Expense', totalExpense, AppColors.danger),
        stat('Current Due Receivable', dueRecv, AppColors.warning),
        stat('Net Position', net, net < 0 ? AppColors.danger : AppColors.success),
      ]),
      RepCard(
        title: 'Recent activity',
        child: Column(children: [
          if (recent.isEmpty)
            Padding(padding: const EdgeInsets.all(24), child: Text(tr('No activity in range.'), style: TextStyle(fontSize: 13, color: AppColors.muted))),
          for (final r in recent.take(25))
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border.withValues(alpha: .6)))),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${r['label']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                    Text('${r['date']} · ${tr('${r['kind']}')}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  ]),
                ),
                const SizedBox(width: 10),
                Text('${r['sign'] > 0 ? '+' : '−'}${sar(r['amount'])}',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: r['sign'] > 0 ? AppColors.success : AppColors.danger)),
              ]),
            ),
        ]),
      ),
    ]);
  }
}
