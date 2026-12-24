// Port of src/routes/_app/daily-closing.tsx
import 'package:flutter/material.dart';

import '../ui/lucide.dart';
import '../core/calc.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/rules.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/share_card.dart';
import '../ui/widgets.dart';
import 'closing_assistant.dart';
import '../logic/daily_closing.dart';
import '../logic/money.dart';
import '../core/num_input.dart';
import '../ui/load_state.dart';
import '../ui/unsaved.dart';
import '../data/books.dart';

const _warehouseTarget = 'Wholesale';

const _amber = AppColors.warning;

class DailyClosingScreen extends StatefulWidget {
  const DailyClosingScreen({super.key});
  @override
  State<DailyClosingScreen> createState() => _DailyClosingScreenState();
}

class _Holder {
  String name;
  double amount;
  _Holder(this.name, this.amount);
}

class _Day {
  late List<Map<String, dynamic>> shopEntries, whEntries, empEntries, tomorrowPurchases, txns, shops, closings;
  Map<String, dynamic>? prev, existing;
}

class _DailyClosingScreenState extends State<DailyClosingScreen> {
  final a = AppSession.instance.access!;
  late String date = WorkingDate.instance.date;
  _Day? d;
  Object? err;
  List<_Holder> holders = [_Holder('Main Drawer', 0)];
  String openingOverride = '';
  bool openingLocked = true, distLocked = true, saving = false;
  final notes = TextEditingController();
  List<({String name, double amount})> distribution = [];
  int formKey = 0;

  String get nextDate => ymd(DateTime.parse(date).add(const Duration(days: 1)));

  @override
  void initState() {
    super.initState();
    _load();
  }

  List<String> failed = const [];
  String? _loadedDay;

  Future<void> _load() async {
    final day = date;
    if (_loadedDay != day) safeSet(() => d = null); // never show (or save) one day's numbers under another date
    final p = LoadParts();
    Future<List<Map<String, dynamic>>?> list(String name, dynamic Function() read) => p.get(name, () async => rows(await read()));
    Future<Map<String, dynamic>?> one(String name, dynamic Function() read) =>
        p.get<Map<String, dynamic>?>(name, () async => (await read() as Map?)?.cast<String, dynamic>());
    final r = await Future.wait<dynamic>([
      list('Shop entries', () => fetchAllRows(() => db.from('shop_entries').select().eq('is_deleted', false).eq('txn_date', day).order('id'))),
      list('Warehouse', () => fetchAllRows(() => db.from('warehouse_ledger').select().eq('is_deleted', false).eq('txn_date', day).order('id'))),
      list('Employee entries', () => fetchAllRows(() => db.from('employee_entries').select().eq('is_deleted', false).eq('txn_date', day).order('id'))),
      list("Tomorrow's purchases", () => db.from('shop_entries').select().eq('is_deleted', false).eq('txn_date', nextDate).eq('entry_type', 'purchase')),
      list('Transactions', () => fetchAllRows(() => db.from('transactions').select().eq('is_deleted', false).eq('txn_date', day).order('id'))),
      list('Shops', () => db.from('shops').select('id,name,status').eq('is_deleted', false)),
      one(
          'Previous closing',
          () => db
              .from('daily_closings')
              .select()
              .eq('is_deleted', false)
              .lt('closing_date', day)
              .order('closing_date', ascending: false)
              .limit(1)
              .maybeSingle()),
      one("This day's closing", () => db.from('daily_closings').select().eq('is_deleted', false).eq('closing_date', day).maybeSingle()),
      list('Closing history', () => db.from('daily_closings').select().eq('is_deleted', false).order('closing_date', ascending: false).limit(30)),
    ]);
    if (!mounted || day != date) return;
    failed = p.failed.where((f) => f != 'Closing history').toList();
    if (failed.isNotEmpty) return setState(() {}); // a closing made from part of the day would be wrong for good
    _loadedDay = day;
    final x = _Day()
      ..shopEntries = rows(r[0])
      ..whEntries = rows(r[1])
      ..empEntries = rows(r[2])
      ..tomorrowPurchases = rows(r[3])
      ..txns = rows(r[4])
      ..shops = rows(r[5])
      ..prev = r[6] as Map<String, dynamic>?
      ..existing = r[7] as Map<String, dynamic>?
      ..closings = rows(r[8]);
    safeSet(() {
      d = x;
      err = null;
      _hydrate();
    });
  }

  List<String> get distTargets => [
        ...sortShops(d!.shops.where((s) => s['status'] != 'archived').toList()).map((s) => '${s['name']}'),
        _warehouseTarget,
      ];

  String shopName(dynamic id) => '${d!.shops.where((s) => s['id'] == id).firstOrNull?['name'] ?? '—'}';

  List<({String name, double amount})> get autoDistribution {
    final by = <String, double>{};
    for (final e in d!.tomorrowPurchases) {
      final n = shopName(e['shop_id']);
      by[n] = (by[n] ?? 0) + toNum(e['purchase_amount']);
    }
    return [for (final n in distTargets) (name: n, amount: round2(by[n]))];
  }

  void _hydrate() {
    final ex = d!.existing;
    formKey++;
    openingLocked = true;
    distLocked = true;
    if (ex != null) {
      final saved = (ex['holders'] as List? ?? []).where((h) => h != null && (h['name'] != null || h['amount'] != null)).toList();
      holders = saved.isNotEmpty
          ? [for (final h in saved) _Holder('${h['name'] ?? 'Cash'}', toNum(h['amount']).toDouble())]
          : [_Holder('Main Drawer', toNum(ex['counted_cash']).toDouble())];
      openingOverride = '${ex['opening_cash'] ?? ''}';
      notes.text = '${ex['notes'] ?? ''}';
      final sd = (ex['distribution'] as List? ?? []);
      final l = [
        for (final n in distTargets)
          (
            name: n,
            amount: toNum(sd.where((r) {
              final rn = '${r?['name'] ?? ''}'.toLowerCase();
              return rn == n.toLowerCase() || (n.toLowerCase() == 'wholesale' && rn == 'warehouse');
            }).firstOrNull?['amount'])
                .toDouble()
          ),
      ];
      for (final r in sd) {
        final nm = '${r?['name'] ?? ''}';
        if (nm.isNotEmpty && toNum(r['amount']) > 0 && nm.toLowerCase() != 'warehouse' && !l.any((x) => x.name.toLowerCase() == nm.toLowerCase())) {
          l.add((name: nm, amount: toNum(r['amount']).toDouble()));
        }
      }
      distribution = l;
    } else {
      holders = [_Holder('Main Drawer', 0)];
      openingOverride = '';
      notes.text = '';
      distribution = autoDistribution;
    }
  }

  Widget _bigTotal(String label, double v, Color c, VoidCallback onTap) => Panel(
        onTap: onTap,
        gradient: LinearGradient(
            begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.alphaBlend(c.withValues(alpha: .08), AppColors.card), AppColors.card]),
        borderColor: c.withValues(alpha: .2),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr(label).toUpperCase(), style: TextStyle(fontSize: 12, letterSpacing: .5, fontWeight: FontWeight.w600, color: c)),
          const SizedBox(height: 4),
          Money(v, size: 26, color: c),
        ]),
      );

  @override
  void dispose() {
    notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (err != null && d == null) return ErrorView(err!, onRetry: _load);
    if (failed.isNotEmpty) {
      return ListView(padding: const EdgeInsets.all(14), children: [
        MissingParts(failed, _load),
        Text(tr('The closing opens when the whole day is loaded, so a wrong total can never be saved.'),
            style: TextStyle(fontSize: 13, color: AppColors.muted)),
      ]);
    }
    if (d == null) return const Loading();
    final x = d!;
    final suggestedOpening = toNum(x.prev?['counted_cash']).toDouble();
    final openingCash = openingLocked ? suggestedOpening : (parseNum(openingOverride) ?? suggestedOpening);
    final autoDistTotal = autoDistribution.fold<double>(0, (s, r) => s + r.amount);
    final distTotal = distribution.fold<double>(0, (s, r) => s + r.amount);
    final counted = holders.fold<double>(0, (s, h) => s + h.amount);
    final anyHolder = holders.any((h) => h.amount > 0);
    final c = computeDailyClosing(
        shopEntries: x.shopEntries,
        whEntries: x.whEntries,
        empEntries: x.empEntries,
        txns: x.txns,
        openingCash: openingCash,
        distTotal: distTotal,
        counted: counted);
    final (cashSale, withdraw, otherCashIn, employeeReceived, purchase, employeePaid, expense) =
        (c.cashSale, c.withdraw, c.otherCashIn, c.employeeReceived, c.purchase, c.employeePaid, c.expense);
    final (totalReceived, totalGiven, totalAvailable, expected, diff, tone) = (c.totalReceived, c.totalGiven, c.totalAvailable, c.expected, c.diff, c.tone);
    final toneColor = tone == 'shortage' ? AppColors.danger : (tone == 'extra' ? AppColors.success : AppColors.muted);
    final toneLabel = tone == 'shortage' ? 'Cash Shortage' : (tone == 'extra' ? 'Extra Cash' : 'Closing Matched');
    bool lockWarning = false;
    if (x.existing != null) {
      final closedAt = DateTime.tryParse('${x.existing!['updated_at'] ?? x.existing!['created_at']}');
      if (closedAt != null) {
        lockWarning = [...x.txns, ...x.shopEntries].any((e) => (DateTime.tryParse('${e['created_at']}') ?? DateTime(2000)).isAfter(closedAt));
      }
    }

    Future<void> save() async {
      if (counted <= 0 && !anyHolder) return toast('Enter the actual cash in hand', error: true);
      setState(() => saving = true);
      try {
        final payload = {
          'closing_date': date,
          'opening_cash': openingCash,
          'cash_sale': cashSale + otherCashIn + employeeReceived,
          'withdraw': withdraw,
          'purchase': purchase,
          'expense': expense + employeePaid,
          'expected_cash': expected,
          'counted_cash': counted,
          'difference': diff,
          'status': tone,
          'notes': notes.text.isEmpty ? null : notes.text,
          'holders': [
            for (final h in holders.where((h) => h.amount > 0 || h.name.trim().isNotEmpty)) {'name': h.name.isEmpty ? 'Cash' : h.name, 'amount': h.amount}
          ],
          'distribution': [
            for (final r in distribution.where((r) => r.amount > 0)) {'name': r.name, 'amount': r.amount}
          ],
          'distribution_total': distTotal,
          'created_by': AppSession.instance.user!.id,
        };
        final wasNew = x.existing == null;
        if (!wasNew) {
          await Books.dailyClosings.change(x.existing!['id'], payload);
        } else {
          await Books.dailyClosings.add(payload);
        }
        toast(wasNew ? 'Closing saved' : 'Closing updated');
        await _load();
        if (mounted) UnsavedGuard.saved(this.context);
      } catch (e) {
        toastError(e);
      }
      if (mounted) setState(() => saving = false);
    }

    final entrySources = <String, List<({String label, Map<String, dynamic> e, double amount})>>{
      'cash_sale': [
        for (final e in x.shopEntries)
          if (e['entry_type'] == 'sale') (label: shopName(e['shop_id']), e: e, amount: toNum(e['cash_sale']).toDouble())
      ],
      'withdraw': [
        for (final e in x.shopEntries)
          if (e['entry_type'] == 'withdraw') (label: shopName(e['shop_id']), e: e, amount: toNum(e['withdraw_amount']).toDouble())
      ],
      'purchase': [
        for (final e in x.shopEntries)
          if (e['entry_type'] == 'purchase') (label: shopName(e['shop_id']), e: e, amount: toNum(e['purchase_amount']).toDouble()),
        for (final e in x.whEntries)
          if (e['entry_type'] == 'warehouse_purchase' && (e['payment_status'] == 'cash' || e['payment_status'] == 'partial'))
            (label: 'Wholesale · ${or(e['party_name'], '—')}', e: e, amount: toNum(e['payment_status'] == 'cash' ? e['amount'] : e['paid_amount']).toDouble()),
      ],
      'expense': [
        for (final e in x.shopEntries)
          if (e['entry_type'] == 'expense') (label: shopName(e['shop_id']), e: e, amount: toNum(e['expense_amount']).toDouble()),
        for (final t in x.txns)
          if (t['type'] == 'cash_out' && or(t['source'], '').isEmpty) (label: or(t['category'], tr('Cash Out')), e: t, amount: toNum(t['amount']).toDouble()),
      ],
      'employee': [
        for (final e in x.empEntries)
          if (e['entry_type'] == 'given') (label: tr('Employee'), e: e, amount: toNum(e['amount']).toDouble())
      ],
      'distribution': [for (final e in x.tomorrowPurchases) (label: shopName(e['shop_id']), e: e, amount: toNum(e['purchase_amount']).toDouble())],
    };
    void open(String title, String sub, double total, {String? note, List<(String, double)> parts = const [], String? entries}) =>
        _breakdown(title, sub, total, note: note, parts: parts, entries: entries == null ? null : entrySources[entries]!, tomorrow: entries == 'distribution');

    Widget stat(String l, double v, [VoidCallback? onTap]) => Expanded(
            child: Panel(
          onTap: onTap,
          margin: const EdgeInsets.symmetric(vertical: 4, horizontal: 3),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr(l).toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, letterSpacing: .4, fontWeight: FontWeight.w600, color: AppColors.muted)),
            const SizedBox(height: 4),
            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Money(v, size: 14, decimals: true)),
          ]),
        ));

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(key: ValueKey(formKey), padding: const EdgeInsets.fromLTRB(14, 8, 14, 24), children: [
        Align(
          alignment: Alignment.centerRight,
          child: SizedBox(
            width: 160,
            child: DateField(
                label: '',
                value: date,
                onChanged: (v) async {
                  date = v;
                  await _load();
                }),
          ),
        ),
        if (x.existing != null) _note(Lucide.lock, 'Closing already saved for this date. Editing will update it.', AppColors.muted),
        if (lockWarning) _note(Lucide.triangleAlert, 'Entries changed after closing — re-save to reconcile.', AppColors.warning),
        const Eyebrow('Opening Cash', number: '01'),
        Panel(
          onTap: () => open('Opening Cash', 'Cash on hand before today', openingCash,
              note: x.prev == null ? tr('Manually entered') : '${tr('Carried from')} ${x.prev!['closing_date']} = ${sar(openingCash)}'),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const SmallCaps('Cash on hand before today'),
                const SizedBox(height: 2),
                Text(x.prev == null ? tr('No prior closing — enter manually') : '${tr('Auto from')} ${x.prev!['closing_date']}: ${sar(suggestedOpening)}',
                    style: TextStyle(fontSize: 12, color: AppColors.muted)),
                if (!openingLocked && (openingCash - suggestedOpening).abs() > .01)
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Flexible(child: TonePill(tr('Manual Override'), AppColors.warning, filled: true)),
                      const SizedBox(width: 6),
                      InkWell(
                        onTap: () {
                          setState(() {
                            openingOverride = '';
                            openingLocked = true;
                          });
                          toast('Opening Cash reset to auto value');
                        },
                        child: Text(tr('Reset to Auto'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                      ),
                    ]),
                  ),
              ]),
            ),
            const SizedBox(width: 8),
            if (openingLocked) ...[
              Money(openingCash, size: 16),
              const SizedBox(width: 8),
              _smallButton(Lucide.pencil, 'Edit', () async {
                if (await confirm(context, 'Override auto-calculated value?',
                    message: tr(
                        "You are overriding automatically calculated finance values. Opening Cash is normally carried forward from the previous day's closing."),
                    ok: 'Continue Editing')) {
                  safeSet(() {
                    openingLocked = false;
                    if (openingOverride.isEmpty) openingOverride = '$suggestedOpening';
                  });
                }
              }),
            ] else
              SizedBox(
                width: 120,
                child: TextFormField(
                  initialValue: openingOverride,
                  autofocus: true,
                  textAlign: TextAlign.end,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: numInput,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  decoration: InputDecoration(hintText: '$suggestedOpening'),
                  onChanged: (v) => setState(() => openingOverride = v),
                ),
              ),
          ]),
        ),
        const Eyebrow('Today Cash Received', number: '02'),
        _bigTotal(
            'Total Received',
            totalReceived,
            AppColors.success,
            () => open('Total Cash Received', 'All cash that came in today', totalReceived,
                parts: [('Cash Sale', cashSale), ('Withdraw', withdraw), ('Employee Received', employeeReceived), ('Other Cash In', otherCashIn)])),
        Row(children: [
          stat('Cash Sale', cashSale, () => open('Cash Sale', "Today's cash sales by shop", cashSale, entries: 'cash_sale')),
          stat('Withdraw', withdraw, () => open('Bank Withdraw', "Today's bank withdrawals", withdraw, entries: 'withdraw')),
          stat('Other In', otherCashIn + employeeReceived),
        ]),
        const Eyebrow('Today Cash Given', number: '03'),
        _bigTotal(
            'Total Given',
            totalGiven,
            AppColors.danger,
            () => open('Total Cash Given', 'All cash that went out today', totalGiven,
                parts: [('Purchase', -purchase), ('Expense', -expense), ('Employee Payments', -employeePaid)])),
        Row(children: [
          stat('Purchase', purchase, () => open('Purchase', "Today's purchase cash out", purchase, entries: 'purchase')),
          stat('Expense', expense, () => open('Expense', "Today's expenses (non-employee)", expense, entries: 'expense')),
          stat('Employee', employeePaid, () => open('Employee Payments', "Today's payments to employees", employeePaid, entries: 'employee')),
        ]),
        const Eyebrow('Tomorrow Purchase Distribution', number: '04'),
        Panel(
          gradient: LinearGradient(
              begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.alphaBlend(_amber.withValues(alpha: .09), AppColors.card), AppColors.card]),
          borderColor: _amber.withValues(alpha: .25),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Icon(Lucide.packageOpen, size: 16, color: _amber),
              const SizedBox(width: 7),
              Expanded(
                  child: Text(tr("Cash given out tonight for tomorrow's purchases").toUpperCase(),
                      style: const TextStyle(fontSize: 12, letterSpacing: .4, fontWeight: FontWeight.w600, color: _amber))),
              const SizedBox(width: 6),
              distLocked
                  ? _smallButton(Lucide.pencil, 'Edit', () async {
                      if (await confirm(context, 'Override auto-calculated values?',
                          message:
                              "${tr("You are overriding automatically calculated finance values. Tomorrow Purchase Distribution is normally filled from the next day's purchase entries.")} (${sar(autoDistTotal)})",
                          ok: 'Continue Editing')) {
                        safeSet(() => distLocked = false);
                      }
                    }, _amber)
                  : _smallButton(Lucide.rotateCcw, 'Reset', () {
                      setState(() {
                        distLocked = true;
                        distribution = autoDistribution;
                        formKey++;
                      });
                      toast('Distribution reset to auto values');
                    }, _amber),
            ]),
            if (x.tomorrowPurchases.isEmpty && distTotal == 0) _note(Lucide.triangleAlert, '${tr('No tomorrow purchase entries found for')} $nextDate', _amber),
            if (x.tomorrowPurchases.isNotEmpty && distLocked)
              _note(Lucide.check, '${tr('Auto-filled from')} ${x.tomorrowPurchases.length} ${tr('purchase entries on')} $nextDate', AppColors.success),
            if (!distLocked && (distTotal - autoDistTotal).abs() > 0.01)
              _note(
                  Lucide.triangleAlert,
                  '${tr('Manual Override')}: ${distTotal - autoDistTotal >= 0 ? '+' : ''}${num2(distTotal - autoDistTotal)} SAR (${tr('auto')} = ${num2(autoDistTotal)})',
                  _amber),
            const SizedBox(height: 6),
            for (var i = 0; i < distribution.length; i++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Expanded(
                      child: Text(distribution[i].name,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500))),
                  const SizedBox(width: 8),
                  distLocked
                      ? Text(num2(distribution[i].amount), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))
                      : SizedBox(
                          width: 112,
                          child: TextFormField(
                            initialValue: distribution[i].amount == 0 ? '' : '${distribution[i].amount}',
                            textAlign: TextAlign.end,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            inputFormatters: numInput,
                            onChanged: (v) => setState(() => distribution[i] = (name: distribution[i].name, amount: round2(v))),
                          ),
                        ),
                ]),
              ),
            const SizedBox(height: 8),
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => open('Tomorrow Distribution', 'Cash distributed for next-day purchases', distTotal,
                  parts: [for (final r in distribution) (r.name, -r.amount)], entries: 'distribution'),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(color: _amber.withValues(alpha: .12), borderRadius: BorderRadius.circular(12)),
                child: Row(children: [const Expanded(child: SmallCaps('Total Distributed', color: _amber)), Money(distTotal, size: 18, color: _amber)]),
              ),
            ),
            const SizedBox(height: 8),
            Row(children: [
              const SizedBox(width: 12),
              Expanded(child: Text(tr('Total Available'), style: TextStyle(fontSize: 12, color: AppColors.muted))),
              Text(num2(totalAvailable), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              const SizedBox(width: 12),
            ]),
          ]),
        ),
        const Eyebrow('Expected Cash In Hand', number: '05'),
        () {
          final ec = expected < 0 ? AppColors.danger : AppColors.primary;
          return Panel(
            onTap: () => open('Expected Cash', 'Live formula breakdown', expected, parts: [
              ('Opening Cash', openingCash),
              ('Withdraw', withdraw),
              ('Other Income', otherCashIn),
              ('Employee Received', employeeReceived),
              ('Tomorrow Distribution', -distTotal),
              ('Expense', -expense),
              ('Employee Given', -employeePaid),
            ]),
            gradient: LinearGradient(
                begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.alphaBlend(ec.withValues(alpha: .1), AppColors.card), AppColors.card]),
            borderColor: ec.withValues(alpha: .3),
            padding: const EdgeInsets.all(18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SmallCaps('Expected Cash', color: ec),
              const SizedBox(height: 3),
              Text(tr('Opening + Withdraw + Other In + Emp Received − Distribution − Expense − Emp Given'),
                  style: TextStyle(fontSize: 12, color: AppColors.muted)),
              const SizedBox(height: 8),
              Money(expected, size: 30, color: expected < 0 ? ec : AppColors.foreground),
              if (expected < 0) _note(Lucide.triangleAlert, 'Expected Cash Negative', ec),
            ]),
          );
        }(),
        const Eyebrow('Actual Cash In Hand', number: '06'),
        Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [const Expanded(child: SmallCaps('Cash counted across all holders')), const SizedBox(width: 8), Money(counted, size: 18)]),
            const SizedBox(height: 10),
            for (var i = 0; i < holders.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(children: [
                  Expanded(
                      child: TextFormField(
                          initialValue: holders[i].name,
                          style: const TextStyle(fontSize: 14),
                          decoration: InputDecoration(hintText: tr('Label (e.g. Main Drawer)')),
                          onChanged: (v) => holders[i].name = v)),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 108,
                    child: TextFormField(
                      key: Key('holder-$i'),
                      initialValue: holders[i].amount == 0 ? '' : '${holders[i].amount}',
                      textAlign: TextAlign.end,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: numInput,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                      decoration: const InputDecoration(hintText: '0'),
                      onChanged: (v) => setState(() => holders[i].amount = round2(v)),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Opacity(
                    opacity: holders.length > 1 ? 1 : .4,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: holders.length > 1
                          ? () => setState(() {
                                holders.removeAt(i);
                                formKey++;
                              })
                          : null,
                      child: Container(
                          width: 36,
                          height: 42,
                          decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
                          child: Icon(Lucide.x, size: 15, color: AppColors.muted)),
                    ),
                  ),
                ]),
              ),
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => setState(() => holders.add(_Holder('', 0))),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                    color: AppColors.soft.withValues(alpha: .4), borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(Lucide.plus, size: 15, color: AppColors.muted),
                  const SizedBox(width: 6),
                  Text(tr('Add Cash Field'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.muted))
                ]),
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
              child: Row(children: [const Expanded(child: SmallCaps('Final Actual Cash In Hand')), const SizedBox(width: 8), Money(counted, size: 20)]),
            ),
          ]),
        ),
        const Eyebrow('Difference', number: '07'),
        Panel(
          onTap: () => open('Difference', 'Actual − Expected', diff, parts: [('Actual', counted), ('Expected', -expected)]),
          color: Color.alphaBlend(toneColor.withValues(alpha: .08), AppColors.card),
          borderColor: toneColor.withValues(alpha: .3),
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            TonePill(tr(toneLabel).toUpperCase(), toneColor, filled: true, icon: tone == 'matched' ? Lucide.circleCheck : Lucide.triangleAlert),
            const SizedBox(height: 8),
            Money(diff.abs(), size: 30, color: toneColor),
          ]),
        ),
        const Eyebrow('Closing Assistant', number: 'AI'),
        ClosingAssistant(
          key: ValueKey(date),
          analyze: () => analyzeClosing(
            expected: expected,
            counted: counted,
            diff: diff,
            withdraw: withdraw,
            expense: expense,
            distributionTotal: distTotal,
            shopEntries: x.shopEntries,
            whEntries: x.whEntries,
            empEntries: x.empEntries,
            tomorrowPurchases: x.tomorrowPurchases,
          ),
        ),
        Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Align(alignment: Alignment.centerLeft, child: SmallCaps('Closing Notes (optional)')),
            const SizedBox(height: 8),
            TextField(controller: notes, decoration: InputDecoration(hintText: tr("Add any context about today's closing…")), minLines: 3, maxLines: 5),
          ]),
        ),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
            child: FilledButton(
              key: const Key('closing-save'),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              onPressed: saving ? null : save,
              child: Text(tr(saving ? 'Saving…' : (x.existing != null ? 'Update Closing' : 'Confirm Closing'))),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            style: OutlinedButton.styleFrom(minimumSize: const Size(52, 48), padding: EdgeInsets.zero),
            child: const Icon(Lucide.share2, size: 18),
            onPressed: () => shareCardImage(
              context,
              ShareCardData(
                subtitle: 'Daily Closing',
                amount: sar(diff),
                amountLabel: toneLabel,
                date: fmtDate(date),
                badge: 'Daily Closing',
                rows: [
                  ShareRow('Opening Cash', sar(openingCash)),
                  ShareRow('Cash Sale', sar(cashSale)),
                  ShareRow('Withdraw', sar(withdraw)),
                  if (employeeReceived != 0) ShareRow('Employee Received', sar(employeeReceived)),
                  if (otherCashIn != 0) ShareRow('Other Cash In', sar(otherCashIn)),
                  ShareRow('— Total Received', sar(totalReceived)),
                  ShareRow('Purchase', '− ${sar(purchase)}'),
                  ShareRow('Expense', '− ${sar(expense)}'),
                  if (employeePaid != 0) ShareRow('Employee Payment', '− ${sar(employeePaid)}'),
                  ShareRow('— Total Given', '− ${sar(totalGiven)}'),
                  for (final r in distribution.where((r) => r.amount > 0)) ShareRow('Distrib · ${r.name}', '− ${sar(r.amount)}'),
                  if (distTotal > 0) ShareRow('— Tomorrow Distribution', '− ${sar(distTotal)}'),
                  ShareRow('Expected Cash', sar(expected)),
                  ShareRow('Actual Cash', sar(counted)),
                ],
                notes: notes.text,
              ),
            ),
          ),
        ]),
        const Eyebrow('Closing History', number: '08'),
        if (x.closings.isEmpty) EmptyState('No closings yet.', icon: Lucide.history),
        for (final c in x.closings)
          Panel(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            onTap: () => _detail(c),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(fmtDate(c['closing_date']), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                  const SizedBox(height: 2),
                  Text('Exp ${num2(c['expected_cash'])} · Cnt ${num2(c['counted_cash'])}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                ]),
              ),
              Text('${toNum(c['difference']) > 0.01 ? '+' : ''}${num2(c['difference'])}',
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: toNum(c['difference']) < -0.01 ? AppColors.danger : (toNum(c['difference']) > 0.01 ? AppColors.success : AppColors.muted))),
              const SizedBox(width: 6),
              Icon(Lucide.chevronRight, size: 16, color: AppColors.muted),
            ]),
          ),
        const SizedBox(height: 40),
      ]),
    );
  }

  Widget _smallButton(IconData icon, String text, VoidCallback onTap, [Color? c]) => InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: (c ?? AppColors.border).withValues(alpha: c == null ? 1 : .4))),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 12, color: c ?? AppColors.muted),
            const SizedBox(width: 5),
            Text(tr(text), style: TextStyle(fontSize: 12, color: c ?? AppColors.muted))
          ]),
        ),
      );

  Widget _note(IconData icon, String text, Color c) => Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        decoration:
            BoxDecoration(color: c.withValues(alpha: .09), borderRadius: BorderRadius.circular(12), border: Border.all(color: c.withValues(alpha: .25))),
        child: Row(
            children: [Icon(icon, size: 13, color: c), const SizedBox(width: 7), Expanded(child: Text(tr(text), style: TextStyle(fontSize: 12, color: c)))]),
      );

  Widget _line(String label, double v) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
        child: Row(children: [
          Expanded(child: Text(tr(label), style: const TextStyle(fontSize: 14))),
          Text('${v < 0 ? '− ' : ''}${sar(v.abs())}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: v < 0 ? AppColors.danger : null)),
        ]),
      );

  Widget _sumLine(String label, dynamic v, Color bg, Color fg, {bool signed = false}) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12), border: signed ? Border.all(color: AppColors.border) : null),
        child: Row(children: [
          Expanded(child: SmallCaps(label, color: fg)),
          Text('${signed && toNum(v) > 0 ? '+' : ''}${sar(v)}',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: signed && toNum(v) < 0 ? AppColors.danger : null))
        ]),
      );

  /// Popup behind every number: total, how it is made, and the entries it comes from.
  void _breakdown(String title, String sub, double total,
          {String? note,
          List<(String, double)> parts = const [],
          List<({String label, Map<String, dynamic> e, double amount})>? entries,
          bool tomorrow = false}) =>
      showSheet<void>(
        context,
        (c) => ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), children: [
          SheetTitle('${tr(title)} — $date'),
          Text(tr(sub), style: TextStyle(fontSize: 12, color: AppColors.muted)),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: tintBox(radius: 18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [Expanded(child: SmallCaps('Total', color: AppColors.primary)), Money(total, size: 24)]),
              if (note != null) ...[const SizedBox(height: 8), Text(note, style: TextStyle(fontSize: 12, color: AppColors.muted))],
            ]),
          ),
          const SizedBox(height: 12),
          for (final p in parts) _line(p.$1, p.$2),
          if (entries != null) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Align(
                  alignment: Alignment.centerLeft,
                  child: SmallCaps('${tomorrow ? '${tr('Tomorrow purchases')} ($nextDate)' : tr('Entries')} (${entries.length})')),
            ),
            if (entries.isEmpty)
              Padding(
                  padding: const EdgeInsets.all(18),
                  child: Text(tr('No entries on this date.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: AppColors.muted))),
            for (final x in entries)
              Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(x.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                      Text(fmtDateTime(x.e['created_at']).split(', ').last, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                      if (or(x.e['notes'], '').isNotEmpty)
                        Text('${x.e['notes']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                    ]),
                  ),
                  const SizedBox(width: 10),
                  Money(x.amount, size: 14),
                ]),
              ),
          ],
        ]),
      );

  void _detail(Map<String, dynamic> c) => showSheet(
        context,
        (s) => ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), children: [
          SheetTitle('${tr('Closing')} — ${c['closing_date']}'),
          _line('Opening Cash', toNum(c['opening_cash']).toDouble()),
          _line('Cash Sale + Other', toNum(c['cash_sale']).toDouble()),
          _line('Withdraw', toNum(c['withdraw']).toDouble()),
          _line('Purchase', -toNum(c['purchase']).toDouble()),
          _line('Expense + Employee', -toNum(c['expense']).toDouble()),
          if (toNum(c['distribution_total']) > 0) _line('Tomorrow Distribution', -toNum(c['distribution_total']).toDouble()),
          if (c['distribution'] is List && (c['distribution'] as List).isNotEmpty)
            BoxCard(title: 'Distribution breakdown', children: [
              FactList([for (final r in c['distribution'] as List) ('${r?['name'] ?? ''}', num2(r?['amount']))])
            ]),
          const SizedBox(height: 8),
          _sumLine('Expected', c['expected_cash'], AppColors.primary.withValues(alpha: .07), AppColors.primary),
          _sumLine('Actual', c['counted_cash'], AppColors.soft.withValues(alpha: .6), AppColors.muted),
          _sumLine('Difference', c['difference'], AppColors.card, AppColors.muted, signed: true),
          if ('${c['notes'] ?? ''}'.isNotEmpty) BoxCard(title: 'Notes', soft: true, children: [Text('${c['notes']}', style: const TextStyle(fontSize: 14))]),
          if (c['holders'] is List && (c['holders'] as List).isNotEmpty)
            BoxCard(title: 'Cash Holders', children: [
              FactList([for (final h in c['holders'] as List) ('${h?['name'] ?? 'Cash'}', num2(h?['amount']))])
            ]),
          const SizedBox(height: 8),
          OutlinedButton.icon(
              onPressed: () => showEditHistory(context, 'daily_closings', '${c['id']}'),
              icon: const Icon(Lucide.history),
              label: Text(tr('View Edit History'))),
          if (a.isAdmin)
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(s);
                    date = '${c['closing_date']}';
                    toast('${tr('Edit mode')}: ${c['closing_date']}');
                    _load();
                  },
                  icon: const Icon(Lucide.pencil),
                  label: Text(tr('Edit Closing')),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SaveButton.icon(
                  style: solidButton(AppColors.danger),
                  onPressed: () async {
                    if (!await confirm(s, 'Delete this closing?',
                        message: '${fmtDate(c['closing_date'])}: ${tr('will be moved to the recycle bin. You can restore it later if needed.')}',
                        danger: true,
                        ok: 'Delete')) return;
                    try {
                      await Books.dailyClosings.remove(c['id']);
                      toast('Closing deleted');
                      if (s.mounted) Navigator.pop(s);
                      await _load();
                    } catch (e) {
                      toastError(e);
                    }
                  },
                  icon: const Icon(Lucide.trash2),
                  label: Text(tr('Delete')),
                ),
              ),
            ]),
        ]),
      );
}
