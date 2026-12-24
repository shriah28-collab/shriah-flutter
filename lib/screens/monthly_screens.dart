// Ports of src/routes/_app/monthly-snapshot.tsx and monthly-closing.tsx
import 'package:flutter/material.dart';
import 'package:pdf/widgets.dart' as pw;

import '../ui/lucide.dart';
import '../core/calc.dart';
import '../core/export_kit.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/rules.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/widgets.dart';
import '../core/log.dart';
import '../core/num_input.dart';
import '../logic/shop_totals.dart';
import '../logic/money.dart';
import '../data/books.dart';

const _mn = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
String monthLabelIso(String iso) {
  final y = int.parse(iso.substring(0, 4)), m = int.parse(iso.substring(5, 7));
  return '${_mn[m - 1]} $y';
}

String _first(DateTime d) => ymd(DateTime(d.year, d.month, 1));
String _last(DateTime d) => ymd(DateTime(d.year, d.month + 1, 0));

Widget monthPicker(String iso, void Function(String) onChange) => Row(children: [
      IconButton(
          tooltip: tr('Previous'),
          icon: const Icon(Lucide.chevronLeft),
          onPressed: () {
            final d = DateTime.parse(iso);
            onChange(_first(DateTime(d.year, d.month - 1, 1)));
          }),
      Expanded(child: Center(child: Text(monthLabelIso(iso), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)))),
      IconButton(
          tooltip: tr('Next'),
          icon: const Icon(Lucide.chevronRight),
          onPressed: () {
            final d = DateTime.parse(iso);
            onChange(_first(DateTime(d.year, d.month + 1, 1)));
          }),
    ]);

// ---------------- Monthly Snapshot ----------------
Future<Map<String, dynamic>> computeMonthSnapshot(String monthIso) async {
  final opening = await fetchCompanyOpening();
  final d = DateTime.parse(monthIso);
  final from = _first(d), to = _last(d);
  final r = await Future.wait<dynamic>([
    db.from('shops').select().eq('is_deleted', false),
    fetchAllRows(() => db.from('shop_entries').select().eq('is_deleted', false).gte('txn_date', from).lte('txn_date', to).order('id')),
    // Stock value and customer receivable as they were at the end of the selected month.
    db.rpc('wholesale_value_asof', params: {'_to': to}),
    fetchAllRows(() => db.from('employee_entries').select('entry_type,amount,txn_date').eq('is_deleted', false).lte('txn_date', to).order('id'),
        complete: true),
    db.from('parties').select('party_type,opening_payable').eq('is_deleted', false),
  ]);
  final shops = sortShops(rows(r[0])), entries = rows(r[1]);
  final summaries = [
    for (final s in shops)
      () {
        final mine = entries.where((e) => e['shop_id'] == s['id']).toList(), sale = shopSaleOf(mine);
        double cash = 0, bank = 0, credit = 0, pur = 0, ex = 0, wd = 0, sIn = 0, sEx = 0;
        final simple = s['shop_type'] == 'simple_cash';
        for (final e in mine) {
          cash += toNum(e['cash_sale']);
          bank += toNum(e['bank_sale']);
          credit += toNum(e['credit_sale']);
          pur += toNum(e['purchase_amount']);
          ex += toNum(e['expense_amount']);
          wd += toNum(e['withdraw_amount']);
          if (simple) {
            if (e['entry_type'] == 'sale') sIn += toNum(e['cash_sale']);
            if (e['entry_type'] == 'expense') sEx += toNum(e['expense_amount']);
          }
        }
        return {
          'shop_id': s['id'],
          'shop_name': s['name'],
          'total_sale': simple ? sIn : sale,
          'cash_sale': simple ? sIn : cash,
          'bank_sale': simple ? 0 : bank,
          'credit_sale': simple ? 0 : credit,
          'purchase': simple ? 0 : pur,
          'expense': simple ? sEx : ex,
          'withdraw': simple ? 0 : wd,
          'expected_balance': simple ? 0 : bank - wd,
          'cash_position': simple ? sIn - sEx : (cash + wd) - (pur + ex),
        };
      }(),
  ];
  final tcp = summaries.fold<double>(0, (a, x) => a + toNum(x['cash_position']));
  final tbb = summaries.fold<double>(0, (a, x) => a + toNum(x['expected_balance']));
  final wh = Map<String, dynamic>.from(r[2] as Map);
  final stock = toNum(wh['current_stock']).toDouble(), recv = toNum(wh['receivable']).toDouble(), advance = toNum(wh['customer_advance']).toDouble();
  final whValue = diffSar(sumSar([stock, recv]), advance);
  double given = 0, received = 0;
  for (final e in rows(r[3])) {
    e['entry_type'] == 'given' ? given += toNum(e['amount']) : received += toNum(e['amount']);
  }
  final sup = rows(r[4]).where((p) => p['party_type'] == 'supplier').fold<double>(0, (a, x) => a + toNum(x['opening_payable']));
  return {
    'company': {'total_cash_position': tcp, 'total_bank_balance': tbb, 'total_invest': opening + tcp, 'wholesale_value': whValue},
    'shops': summaries,
    'wholesale': {'current_stock': stock, 'receivable': recv, 'customer_advance': advance, 'value': whValue},
    'employees': {'given': given, 'received': received, 'balance': given - received},
    'suppliers': {'total_due': sup},
    'meta': {'company_opening': opening, 'generated_at': DateTime.now().toUtc().toIso8601String(), 'wholesale_as_of': to},
  };
}

class MonthlySnapshotScreen extends StatefulWidget {
  const MonthlySnapshotScreen({super.key});
  @override
  State<MonthlySnapshotScreen> createState() => _MonthlySnapshotScreenState();
}

class _MonthlySnapshotScreenState extends State<MonthlySnapshotScreen> {
  final _k = GlobalKey<AsyncBodyState>();
  late String sel = () {
    final n = riyadhNow();
    return _first(DateTime(n.year, n.month - 1, 1));
  }();
  bool busy = false;

  @override
  Widget build(BuildContext context) {
    final admin = AppSession.instance.access!.isAdmin;
    return AsyncBody<List<Map<String, dynamic>>>(
      key: _k,
      load: () async => rows(await db.from('monthly_snapshots').select().order('month', ascending: false)),
      builder: (context, list, reload) {
        final exists = list.any((s) => '${s['month']}'.startsWith(sel));
        Future<void> doCreate() async {
          setState(() => busy = true);
          try {
            final p = await computeMonthSnapshot(sel);
            await db.from('monthly_snapshots').insert({'month': sel, 'label': monthLabelIso(sel), 'payload': p, 'created_by': AppSession.instance.user!.id});
            toast('Snapshot saved for ${monthLabelIso(sel)}');
            reload();
          } catch (e) {
            toastError(e);
          }
          if (mounted) setState(() => busy = false);
        }

        return ListView(padding: const EdgeInsets.fromLTRB(14, 8, 14, 24), children: [
          Align(alignment: Alignment.centerRight, child: Pill(tr('Read-only archive').toUpperCase(), color: AppColors.muted)),
          const SizedBox(height: 8),
          if (admin)
            Panel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(color: AppColors.accent, shape: BoxShape.circle),
                      child: Icon(Lucide.plus, size: 16, color: AppColors.primary)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(tr('Create Monthly Snapshot'), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                      Text(tr('Captures month totals + current wholesale / employee / supplier balances.'),
                          style: TextStyle(fontSize: 12, color: AppColors.muted)),
                    ]),
                  ),
                ]),
                const SizedBox(height: 10),
                Text(tr('MONTH'), style: TextStyle(fontSize: 12, letterSpacing: .4, color: AppColors.muted)),
                const SizedBox(height: 4),
                LayoutBuilder(builder: (context, c) {
                  final monthBox = Container(
                    height: 44,
                    decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
                    child: Row(children: [
                      InkWell(
                          onTap: () {
                            final d = DateTime.parse(sel);
                            setState(() => sel = _first(DateTime(d.year, d.month - 1, 1)));
                          },
                          child: const Padding(padding: EdgeInsets.all(8), child: Icon(Lucide.chevronLeft, size: 18))),
                      Expanded(child: Center(child: Text(monthLabelIso(sel), maxLines: 1, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)))),
                      InkWell(
                          onTap: () {
                            final d = DateTime.parse(sel);
                            setState(() => sel = _first(DateTime(d.year, d.month + 1, 1)));
                          },
                          child: const Padding(padding: EdgeInsets.all(8), child: Icon(Lucide.chevronRight, size: 18))),
                    ]),
                  );
                  final btn =
                      GradientButton(exists ? tr('Exists') : tr('Create Snapshot'), icon: Lucide.plus, height: 44, onPressed: busy || exists ? null : doCreate);
                  if (c.maxWidth < 330) return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [monthBox, const SizedBox(height: 8), btn]);
                  return Row(children: [Expanded(child: monthBox), const SizedBox(width: 8), SizedBox(width: 150, child: btn)]);
                }),
              ]),
            ),
          const Eyebrow('Saved snapshots'),
          if (list.isEmpty)
            Panel(
              padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 16),
              child: Column(children: [
                Icon(Lucide.fileText, color: AppColors.muted, size: 22),
                const SizedBox(height: 8),
                Text(tr('No snapshots yet'), style: const TextStyle(fontWeight: FontWeight.w600)),
                Text(tr('Create your first month-end snapshot above.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ]),
            ),
          for (final s in list)
            () {
              final co = ((s['payload'] as Map?)?['company'] as Map?) ?? {};
              return Panel(
                margin: const EdgeInsets.only(bottom: 8),
                onTap: () => showSheet<void>(
                  context,
                  (c) => _SnapshotView(
                    s: s,
                    onDelete: !admin
                        ? null
                        : () async {
                            if (!await confirm(c, 'Delete snapshot?',
                                message: tr('This permanently removes the saved month-end summary. No transactions are affected.'),
                                danger: true,
                                ok: 'Delete')) return;
                            try {
                              await mustChange(db.from('monthly_snapshots').delete().eq('id', s['id']));
                              toast('Snapshot deleted');
                              if (c.mounted) Navigator.pop(c);
                              reload();
                            } catch (e) {
                              toastError(e);
                            }
                          },
                  ),
                ),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Icon(Lucide.calendarDays, size: 16, color: AppColors.muted),
                        const SizedBox(width: 8),
                        Flexible(
                            child: Text('${s['label'] ?? s['month']}',
                                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)))
                      ]),
                      const SizedBox(height: 2),
                      Text('${tr('Saved')} ${fmtDate(s['created_at'])}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                      const SizedBox(height: 3),
                      Text('Invest: ${sar(co['total_invest'])}  ·  WH: ${sar(co['wholesale_value'])}',
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                    ]),
                  ),
                  Icon(Lucide.chevronRight, size: 16, color: AppColors.muted),
                ]),
              );
            }(),
        ]);
      },
    );
  }
}

class _SnapshotView extends StatelessWidget {
  final Map<String, dynamic> s;
  final VoidCallback? onDelete;
  const _SnapshotView({required this.s, this.onDelete});

  Map get p => (s['payload'] as Map?) ?? {};

  @override
  Widget build(BuildContext context) {
    final c = (p['company'] as Map?) ?? {}, w = (p['wholesale'] as Map?) ?? {}, e = (p['employees'] as Map?) ?? {};
    final shops = (p['shops'] as List? ?? []).cast<Map>();
    const cols = [
      ('Total Sale', 'total_sale'),
      ('Cash', 'cash_sale'),
      ('Bank', 'bank_sale'),
      ('Credit', 'credit_sale'),
      ('Purchase', 'purchase'),
      ('Expense', 'expense'),
      ('Withdraw', 'withdraw'),
      ('Exp. Bank', 'expected_balance'),
      ('Cash Pos.', 'cash_position')
    ];
    Widget title(String t) => Container(
          margin: const EdgeInsets.only(top: 18, bottom: 4),
          padding: const EdgeInsets.only(bottom: 4),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.foreground.withValues(alpha: .2)))),
          child: Text(tr(t).toUpperCase(), style: const TextStyle(fontSize: 12, letterSpacing: 1.2, fontWeight: FontWeight.w700)),
        );
    Widget row(String l, dynamic v, [bool strong = false]) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            Expanded(child: Text(tr(l), style: TextStyle(fontSize: 13, fontWeight: strong ? FontWeight.w700 : FontWeight.w400))),
            Text(sar(v), style: TextStyle(fontSize: 13, fontWeight: strong ? FontWeight.w700 : FontWeight.w500)),
          ]),
        );
    Widget cell(String t, bool first, {bool strong = false, bool head = false}) => Padding(
          padding: EdgeInsets.fromLTRB(first ? 0 : 8, 6, 4, 6),
          child: Text(t,
              textAlign: first ? TextAlign.left : TextAlign.right,
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: strong || head
                      ? FontWeight.w700
                      : first
                          ? FontWeight.w500
                          : FontWeight.w400)),
        );
    TableRow line(List<Widget> cells, double w) =>
        TableRow(decoration: BoxDecoration(border: Border(bottom: BorderSide(width: w, color: AppColors.foreground.withValues(alpha: .15)))), children: cells);
    return ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), children: [
      SheetTitle('${s['label']} · Snapshot'),
      Row(children: [
        Expanded(
          child: OutlinedButton.icon(
            icon: const Icon(Lucide.printer, size: 16),
            label: Text(tr('Print / PDF')),
            onPressed: () => sharePdf(
                    'monthly-snapshot-${p['month'] ?? p['period_label'] ?? riyadhToday()}.pdf',
                    [
                      pdfHeader('Monthly Snapshot', subtitle: '${p['month'] ?? p['period_label'] ?? ''}'),
                      pdfSummary([
                        ['Total Cash Position', xMoney(c['total_cash_position'])],
                        ['Total Bank Balance', xMoney(c['total_bank_balance'])],
                        ['Total Invest', xMoney(c['total_invest'])],
                        ['Wholesale Value', xMoney(c['wholesale_value'])]
                      ], title: 'Company'),
                      pw.SizedBox(height: 10),
                      pdfTable([
                        'Shop',
                        'Total Sale',
                        'Cash',
                        'Bank',
                        'Credit',
                        'Purchase',
                        'Expense',
                        'Withdraw',
                        'Expected',
                        'Cash Position'
                      ], [
                        for (final s in shops)
                          [
                            '${s['shop_name']}',
                            xMoney(s['total_sale']),
                            xMoney(s['cash_sale']),
                            xMoney(s['bank_sale']),
                            xMoney(s['credit_sale']),
                            xMoney(s['purchase']),
                            xMoney(s['expense']),
                            xMoney(s['withdraw']),
                            xMoney(s['expected_balance']),
                            xMoney(s['cash_position'])
                          ],
                      ], right: {
                        1,
                        2,
                        3,
                        4,
                        5,
                        6,
                        7,
                        8,
                        9
                      }, widths: {
                        0: 1.8
                      }, size: 7.5),
                      pdfSummary([
                        ['Current Stock', xMoney(w['current_stock'])],
                        ['Receivable', xMoney(w['receivable'])],
                        ['Value', xMoney(w['value'])]
                      ], title: 'Wholesale'),
                      pdfSummary([
                        ['Given', xMoney(e['given'])],
                        ['Received', xMoney(e['received'])],
                        ['Balance', xMoney(e['balance'])]
                      ], title: 'Employees'),
                      pdfSummary([
                        ['Total Due', xMoney((p['suppliers'] as Map?)?['total_due'])]
                      ], title: 'Suppliers'),
                    ],
                    landscape: true,
                    text: 'Monthly Snapshot')
                .catchError((err) => toastError(err)),
          ),
        ),
        if (onDelete != null) ...[
          const SizedBox(width: 10),
          Expanded(
              child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
                  onPressed: onDelete,
                  icon: const Icon(Lucide.trash2, size: 16),
                  label: Text(tr('Delete')))),
        ],
      ]),
      const SizedBox(height: 18),
      Text('ShRiAh Group', textAlign: TextAlign.center, style: TextStyle(fontFamily: UiPrefs.instance.displayFont, fontSize: 22, fontWeight: FontWeight.w700)),
      Text(tr('Monthly Snapshot'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
      Text('${s['label']} · ${fmtDateTime(s['created_at'])}', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: AppColors.muted)),
      title('Company Summary'),
      row('Total Cash Position', c['total_cash_position']),
      row('Total Bank Balance', c['total_bank_balance']),
      row('Total Invest', c['total_invest'], true),
      row('Wholesale Value', c['wholesale_value']),
      title('Shop Summary'),
      if (shops.isEmpty)
        Text(tr('No shop data.'), style: TextStyle(fontSize: 13, color: AppColors.muted))
      else
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Table(defaultColumnWidth: const IntrinsicColumnWidth(), children: [
            line([cell(tr('Shop'), true, head: true), for (final x in cols) cell(tr(x.$1), false, head: true)], 1.5),
            for (final x in shops) line([cell('${x['shop_name']}', true), for (final k in cols) cell(sar(x[k.$2]), false, strong: k.$2 == 'cash_position')], 1),
            line([
              cell(tr('TOTAL'), true, strong: true),
              for (final k in cols) cell(sar(shops.fold<double>(0, (a, x) => a + toNum(x[k.$2]))), false, strong: true)
            ], 1.5),
          ]),
        ),
      title('Wholesale Summary'),
      row('Current Stock', w['current_stock']),
      row('Receivable', w['receivable']),
      if (toNum(w['customer_advance']) > 0) row('Customer advances (we owe)', -toNum(w['customer_advance'])),
      row('Wholesale Value', w['value'], true),
      title('Employee Summary'),
      row('Given (cumulative)', e['given']),
      row('Received (cumulative)', e['received']),
      row('Total Employee Balance', e['balance'], true),
      title('Supplier Summary'),
      row('Total Supplier Due', (p['suppliers'] as Map?)?['total_due'], true),
      const SizedBox(height: 16),
      Text(tr('This snapshot is a read-only archive. It does not affect any live calculations or reports.'),
          textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: AppColors.muted)),
    ]);
  }
}

// ---------------- Monthly Closing ----------------
Future<Map<String, dynamic>> buildClosingSnapshot(String monthKey) async {
  final d = DateTime.parse(monthKey);
  final from = _first(d), to = _last(d);
  final r = await Future.wait<dynamic>([
    db.from('shops').select('id,name,shop_type').eq('is_deleted', false),
    fetchAllRows(() => db
        .from('shop_entries')
        .select('shop_id,entry_type,cash_sale,withdraw_amount,purchase_amount,expense_amount')
        .eq('is_deleted', false)
        .gte('txn_date', from)
        .lte('txn_date', to)
        .order('id')),
    fetchAllRows(() => db.from('company_transactions').select('txn_type,amount').eq('is_deleted', false).gte('txn_date', from).lte('txn_date', to).order('id')),
    db.from('company_opening_balances').select('amount').eq('month', monthKey).maybeSingle(),
  ]);
  final shops = sortShops(rows(r[0])), entries = rows(r[1]), comp = rows(r[2]);
  final breakdown = <Map<String, dynamic>>[];
  double sInc = 0, sExp = 0, sProfit = 0;
  for (final s in shops) {
    final simple = s['shop_type'] == 'simple_cash';
    double cash = 0, wd = 0, pur = 0, ex = 0, cin = 0, cex = 0;
    for (final e in entries.where((e) => e['shop_id'] == s['id'])) {
      cash += toNum(e['cash_sale']);
      wd += toNum(e['withdraw_amount']);
      pur += toNum(e['purchase_amount']);
      ex += toNum(e['expense_amount']);
      if (simple) {
        if (e['entry_type'] == 'sale') cin += toNum(e['cash_sale']);
        if (e['entry_type'] == 'expense') cex += toNum(e['expense_amount']);
      }
    }
    final income = simple ? cin : cash + wd, exp = simple ? cex : pur + ex;
    breakdown.add({'shop_id': s['id'], 'name': s['name'] ?? '—', 'income': income, 'expense': exp, 'profit': income - exp});
    sInc += simple ? cin : cash + wd - pur;
    sExp += simple ? cex : ex;
    sProfit += income - exp;
  }
  final ci = comp.where((x) => x['txn_type'] == 'income').fold<double>(0, (a, x) => a + toNum(x['amount']));
  final ce = comp.where((x) => x['txn_type'] == 'expense').fold<double>(0, (a, x) => a + toNum(x['amount']));
  return {
    'period_start': from,
    'period_end': to,
    'total_shop_income': sInc,
    'total_shop_expense': sExp,
    'total_shop_profit': sProfit,
    'company_income': ci,
    'company_expense': ce,
    'company_net': ci - ce,
    'final_business_profit': sProfit + ci - ce,
    'total_shop_cash_position': sProfit,
    'opening_balance': toNum((r[3] as Map?)?['amount']).toDouble(),
    'bank_balance': 0,
    'shops': breakdown,
  };
}

class MonthlyClosingScreen extends StatefulWidget {
  const MonthlyClosingScreen({super.key});
  @override
  State<MonthlyClosingScreen> createState() => _MonthlyClosingScreenState();
}

class _MonthlyClosingScreenState extends State<MonthlyClosingScreen> {
  final _k = GlobalKey<AsyncBodyState>();
  late String month = _first(riyadhNow());
  final bank = TextEditingController();
  bool busy = false;

  Future<bool> _warn(String title, List<String> lead, List<String> points, String end, String ok, Color c) async =>
      await showCardPopup<bool>(
        context,
        (x) => CardPopup(
          title: Row(children: [
            Icon(Lucide.shieldAlert, size: 20, color: c),
            const SizedBox(width: 8),
            Expanded(child: Text(tr(title), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)))
          ]),
          footer: Row(children: [
            Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(x, false), child: Text(tr('Cancel')))),
            const SizedBox(width: 10),
            Expanded(child: FilledButton(style: solidButton(c), onPressed: () => Navigator.pop(x, true), child: Text(tr(ok)))),
          ]),
          children: [
            for (final l in lead) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(l, style: const TextStyle(fontSize: 14))),
            for (final p in points)
              Padding(padding: const EdgeInsets.only(left: 10, bottom: 3), child: Text('•  ${tr(p)}', style: const TextStyle(fontSize: 13))),
            const SizedBox(height: 8),
            Text(end, style: TextStyle(fontSize: 13, color: AppColors.muted)),
          ],
        ),
      ) ==
      true;

  Future<void> _close() async {
    final uid = AppSession.instance.user!.id;
    if (!await _warn(
        'WARNING',
        ['${tr('You are about to close:')} ${monthLabelIso(month)}', tr('After closing:')],
        const [
          'Transactions cannot be edited or deleted',
          'Purchases cannot be edited or deleted',
          'Expenses cannot be edited or deleted',
          'Company Transactions cannot be edited or deleted',
        ],
        tr('Final profit carries forward to next month opening balance. Continue?'),
        'Close Month',
        AppColors.danger)) {
      return;
    }
    safeSet(() => busy = true);
    try {
      final snap = await buildClosingSnapshot(month);
      final b = needNum(bank.text, tr('Bank balance'));
      await Books.monthlyClosings.put({
        'month': month,
        'status': 'closed',
        'closed_at': DateTime.now().toUtc().toIso8601String(),
        'closed_by': uid,
        'reopened_at': null,
        'reopened_by': null,
        'bank_balance': b,
        'total_shop_income': snap['total_shop_income'],
        'total_shop_expense': snap['total_shop_expense'],
        'total_shop_profit': snap['total_shop_profit'],
        'company_income': snap['company_income'],
        'company_expense': snap['company_expense'],
        'final_business_profit': snap['final_business_profit'],
        'total_shop_cash_position': snap['total_shop_cash_position'],
        'snapshot': {...snap, 'bank_balance': b},
      }, key: 'month');
      final d = DateTime.parse(month);
      try {
        await Books.openingBalances.put({
          'month': _first(DateTime(d.year, d.month + 1, 1)),
          'amount': snap['final_business_profit'],
          'notes': 'Auto: carried from ${month.substring(0, 7)}',
          'created_by': uid
        }, key: 'month');
      } catch (e, st) {
        logError('monthly close carry-forward', e, st);
        toast('Month closed, but next month\'s opening balance could not be saved. Set it in Company Transactions → Opening Balance.', error: true);
      }
      toast('${monthLabelIso(month)} closed');
      bank.clear();
      _k.currentState?.reload();
    } catch (e) {
      toastError(e);
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _reopen(Map c) async {
    if (!await _warn(
        'Reopen Closed Month',
        ['${tr('You are about to reopen a closed accounting month:')} ${monthLabelIso('${c['month']}')}', tr('Reopening a month may affect:')],
        const [
          'Reports',
          'Profit calculations',
          'Dashboard values',
          'Financial summaries',
          'Closing history',
        ],
        tr('Only reopen the month if you are certain that corrections are required.'),
        'Reopen Month',
        AppColors.warning)) {
      return;
    }
    try {
      await Books.monthlyClosings
          .change(c['id'], {'status': 'reopened', 'reopened_at': DateTime.now().toUtc().toIso8601String(), 'reopened_by': AppSession.instance.user!.id});
      toast('${monthLabelIso('${c['month']}')} reopened');
      _k.currentState?.reload();
    } catch (e) {
      toastError(e);
    }
  }

  @override
  void dispose() {
    bank.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!AppSession.instance.access!.isAdmin) return EmptyState('Monthly Closing can only be performed by an administrator.');
    return AsyncBody<(List<Map<String, dynamic>>, Map<String, String>)>(
      key: _k,
      load: () async => (rows(await db.from('monthly_closings').select().order('month', ascending: false)), await profileNames()),
      builder: (context, d, reload) {
        final (list, names) = d;
        final cur = list.where((c) => '${c['month']}'.startsWith(month)).firstOrNull;
        final closed = cur?['status'] == 'closed';
        final reopened = cur?['status'] == 'reopened';
        Widget lbl(String t) =>
            Padding(padding: const EdgeInsets.only(top: 10, bottom: 4), child: Text(tr(t), style: TextStyle(fontSize: 12, color: AppColors.muted)));
        return ListView(padding: const EdgeInsets.fromLTRB(14, 8, 14, 24), children: [
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Icon(Lucide.calendarDays, size: 15, color: AppColors.muted),
                const SizedBox(width: 6),
                Expanded(
                    child: Text(tr('SELECT MONTH'), style: TextStyle(fontSize: 12, letterSpacing: .5, fontWeight: FontWeight.w600, color: AppColors.muted))),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                      color: closed ? AppColors.danger : (reopened ? AppColors.warning : const Color(0xFF10B981)), borderRadius: BorderRadius.circular(99)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(closed ? Lucide.lock : Lucide.lockOpen, size: 11, color: Colors.white),
                    const SizedBox(width: 3),
                    Text(tr(closed ? 'CLOSED' : (reopened ? 'REOPENED' : 'OPEN')),
                        style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                  ]),
                ),
              ]),
              lbl('Month'),
              Container(
                height: 44,
                decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
                child: monthPicker(month, (v) => setState(() => month = v)),
              ),
              if (!closed) ...[
                lbl('Bank balance (SAR)'),
                TextField(
                    controller: bank,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: numInput,
                    decoration: const InputDecoration(hintText: '0.00')),
                const SizedBox(height: 12),
                GradientButton(tr('Close Month'), icon: Lucide.lock, height: 44, onPressed: busy ? null : _close),
              ] else ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                      color: AppColors.danger.withValues(alpha: .05),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.danger.withValues(alpha: .3))),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      const Icon(Lucide.lock, size: 14, color: AppColors.danger),
                      const SizedBox(width: 6),
                      Expanded(child: Text(tr('Month is closed'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.danger)))
                    ]),
                    const SizedBox(height: 3),
                    Text(tr('All transactions, purchases, expenses and company entries in this month are locked. Reopen to make changes.'),
                        style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  ]),
                ),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                      child: OutlinedButton.icon(
                          onPressed: () => _details(cur!, names), icon: const Icon(Lucide.eye, size: 16), label: FitText(tr('View Details')))),
                  const SizedBox(width: 8),
                  Expanded(
                      child:
                          OutlinedButton.icon(onPressed: () => _reopen(cur!), icon: const Icon(Lucide.lockOpen, size: 16), label: FitText(tr('Reopen Month')))),
                ]),
              ],
              if (cur != null)
                BoxCard(soft: true, children: [
                  FactList(_numbers(cur), size: 12.5),
                  const SizedBox(height: 4),
                  Row(children: [
                    Expanded(child: Text(tr('Final Business Profit'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
                    Text(sar(cur['final_business_profit']), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700))
                  ]),
                ]),
            ]),
          ),
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(Lucide.history, size: 15, color: AppColors.foreground),
                const SizedBox(width: 6),
                Text(tr('Closing History'), style: const TextStyle(fontWeight: FontWeight.w600))
              ]),
              const SizedBox(height: 4),
              if (list.isEmpty) Text(tr('No closings yet.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
            ]),
          ),
          for (final c in list)
            Panel(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              onTap: () => _details(c, names),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Flexible(child: Text(monthLabelIso('${c['month']}'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
                      const SizedBox(width: 8),
                      _badge(c)
                    ]),
                    const SizedBox(height: 3),
                    Text('${fmtDateTime(c['closed_at'])} · ${tr('by')} ${names['${c['closed_by']}'] ?? '—'}',
                        style: TextStyle(fontSize: 12, color: AppColors.muted)),
                    const SizedBox(height: 3),
                    Text('${tr('Final Profit')}: ${sar(c['final_business_profit'])}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  ]),
                ),
                Icon(Lucide.eye, size: 16, color: AppColors.muted),
              ]),
            ),
        ]);
      },
    );
  }

  Widget _badge(Map c) => TonePill(tr(c['status'] == 'closed' ? 'Closed' : 'Reopened'), c['status'] == 'closed' ? AppColors.danger : AppColors.success,
      filled: true, icon: c['status'] == 'closed' ? Lucide.lock : Lucide.lockOpen);

  List<(String, String)> _numbers(Map c) => [
        ('Shop Income', sar(c['total_shop_income'])),
        ('Shop Expense', sar(c['total_shop_expense'])),
        ('Shop Profit', sar(c['total_shop_profit'])),
        ('Company Income', sar(c['company_income'])),
        ('Company Expense', sar(c['company_expense'])),
        ('Bank Balance', sar(c['bank_balance'])),
        ('Shop Cash Position', sar(c['total_shop_cash_position'])),
      ];

  void _details(Map<String, dynamic> c, Map<String, String> names) {
    final shops = (((c['snapshot'] as Map?)?['shops'] as List?) ?? []).cast<Map>();
    showSheet<void>(
      context,
      (x) => ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), children: [
        SheetTitle('${monthLabelIso('${c['month']}')} ${tr('Closing Details')}'),
        BoxCard(soft: true, children: [
          Row(children: [const Expanded(child: SmallCaps('Status')), _badge(c)]),
          const SizedBox(height: 4),
          FactList([
            ('Closed Date', fmtDateTime(c['closed_at'])),
            ('Closed By', names['${c['closed_by']}'] ?? '—'),
            if (c['reopened_at'] != null) ('Reopened', '${fmtDateTime(c['reopened_at'])} · ${names['${c['reopened_by']}'] ?? '—'}'),
          ], size: 12.5),
        ]),
        const SizedBox(height: 14),
        const Align(alignment: Alignment.centerLeft, child: SmallCaps('Shop Summary')),
        if (shops.isEmpty)
          Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(tr('No per-shop breakdown saved for this closing.'), style: TextStyle(fontSize: 13, color: AppColors.muted))),
        for (final s in shops)
          BoxCard(children: [
            Text('${s['name']}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            FactList([('Income', sar(s['income'])), ('Expense', sar(s['expense'])), ('Profit', sar(s['profit']))], size: 12.5),
          ]),
        BoxCard(title: 'Company', children: [
          FactList(_numbers(c), size: 12.5),
          const SizedBox(height: 4),
          Row(children: [
            Expanded(child: Text(tr('Final Business Profit'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700))),
            Money(c['final_business_profit'], size: 17, color: toNum(c['final_business_profit']) < 0 ? AppColors.danger : AppColors.success)
          ]),
        ]),
        if (c['status'] == 'closed') ...[
          const SizedBox(height: 14),
          OutlinedButton.icon(
            onPressed: () {
              Navigator.pop(x);
              _reopen(c);
            },
            icon: const Icon(Lucide.lockOpen, size: 16),
            label: Text(tr('Reopen Month')),
          ),
        ],
      ]),
    );
  }
}
