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
          '$from → $to',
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
    final range = '${widget.from} → ${widget.to}';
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
