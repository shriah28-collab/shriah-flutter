// Port of src/routes/_app/summary.tsx (Home).
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ui/lucide.dart';
import '../core/calc.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/widgets.dart';
import 'shell.dart';
import '../core/log.dart';
import '../core/num_input.dart';
import '../ui/load_state.dart';
import '../logic/money.dart';
import '../data/books.dart';

/// Null = this part could not be loaded. Every total that needs it is then unknown too.
class _HomeData {
  final double? companyOpening, totalShopCash, wholesaleValue, employeeOutstanding, companyBalance, companyOpeningMonth;
  final WholesaleFinancials? wh;
  final List<({String id, String name, double position})> shops;
  final List<Map<String, dynamic>> snapshots;
  final List<String> failed;
  _HomeData(this.companyOpening, this.totalShopCash, this.wholesaleValue, this.employeeOutstanding, this.companyBalance, this.companyOpeningMonth, this.wh,
      this.shops, this.snapshots, this.failed);
  double? get totalInvest => sumKnown([companyOpening, totalShopCash, companyBalance]);
  double? get cashInApp {
    final i = totalInvest, w = wholesaleValue, e = employeeOutstanding;
    return i == null || w == null || e == null ? null : diffSar(diffSar(i, w), e);
  }
}

Future<_HomeData> _load() async {
  final range = WorkingDate.instance.monthRange;
  final monthKey = '${range.from.substring(0, 7)}-01';
  final p = LoadParts();
  final opening = p.get('Company opening', fetchCompanyOpening);
  final shopRows = p.get('Shops', () async => rows(await db.from('shops').select().eq('is_deleted', false)));
  final sums = p.get('Shop cash', () => fetchShopSums(from: range.from, to: range.to));
  final wholesale = p.get('Wholesale', fetchWholesaleFinancials);
  final employees = p.get('Employees', fetchEmployeeBalances);
  final company = p.get(
      'Company transactions',
      () => fetchAllRows(() => db
          .from('company_transactions')
          .select('txn_type, amount')
          .eq('is_deleted', false)
          .gte('txn_date', range.from)
          .lte('txn_date', range.to)
          .order('id')));
  final month = p.get('Month opening',
      () async => toNum((await db.from('company_opening_balances').select('amount').eq('month', monthKey).maybeSingle())?['amount']).toDouble());
  final saved = p.get(
      'Cash In Hand History',
      () async =>
          rows(await db.from('cash_in_hand_snapshots').select().order('snapshot_date', ascending: false).order('created_at', ascending: false).limit(60)));

  final shops = sortShops(await shopRows ?? const []),
      sumRows = await sums,
      wh = await wholesale,
      emps = await employees,
      tx = await company,
      openMonth = await month;
  final pos = sumRows == null || !p.has('Shops') ? null : shopPositionsFromSums(shops, sumRows);
  double? balance;
  if (tx != null && openMonth != null) {
    balance = sumSar([
      openMonth,
      for (final t in tx)
        t['txn_type'] == 'income'
            ? toNum(t['amount'])
            : t['txn_type'] == 'expense'
                ? -toNum(t['amount'])
                : 0
    ]);
  }
  return _HomeData(await opening, pos?.total, wh?.warehouseValue, emps == null ? null : sumEmployeeOutstanding(emps), balance, openMonth, wh,
      [for (final s in shops) (id: '${s['id']}', name: '${s['name']}', position: pos?.byId['${s['id']}'] ?? 0)], await saved ?? const [], p.failed);
}

class SummaryScreen extends StatelessWidget {
  const SummaryScreen({super.key});

  @override
  Widget build(BuildContext context) => AsyncBody<_HomeData>(
        load: _load,
        builder: (context, d, reload) => _SummaryView(d, reload),
      );
}

class _Holder {
  String name;
  double amount;
  _Holder(this.name, this.amount);
}

class _SummaryView extends StatefulWidget {
  final _HomeData d;
  final Future<void> Function() reload;
  const _SummaryView(this.d, this.reload);
  @override
  State<_SummaryView> createState() => _SummaryViewState();
}

class _SummaryViewState extends State<_SummaryView> {
  static const _lsKey = 'summary_cash_holders_v1';
  List<_Holder> holders = [_Holder('', 0)];
  bool saving = false;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      final raw = p.getString(_lsKey);
      if (raw == null) return;
      try {
        final l = (jsonDecode(raw) as List).map((e) => _Holder('${e['name'] ?? ''}', toNum(e['amount']).toDouble())).toList();
        if (l.isNotEmpty && mounted) setState(() => holders = l);
      } catch (e, st) {
        logError('summary_screen:99', e, st);
      }
    });
  }

  Future<void> _persist() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(
        _lsKey,
        jsonEncode([
          for (final h in holders) {'name': h.name, 'amount': h.amount}
        ]));
  }

  double get cashInHand => sumSar(holders.map((h) => h.amount));

  Future<void> _saveSnapshot() async {
    final d = widget.d, app = d.cashInApp;
    if (app == null) return toast('Cash In App is not known yet. Reload and try again.', error: true);
    final diff = diffSar(cashInHand, app);
    setState(() => saving = true);
    try {
      await Books.cashSnapshots.add({
        'snapshot_date': WorkingDate.instance.date,
        'cash_in_hand': double.parse(cashInHand.toStringAsFixed(2)),
        'cash_in_app': double.parse(app.toStringAsFixed(2)),
        'difference': double.parse(diff.toStringAsFixed(2)),
        'holders': [
          for (final h in holders.where((h) => h.name.isNotEmpty || h.amount != 0)) {'name': h.name, 'amount': h.amount}
        ],
        'created_by': AppSession.instance.user!.id,
      });
      toast('${tr('Saved snapshot for')} ${WorkingDate.instance.date}');
      await widget.reload();
    } catch (e) {
      toastError(e);
    }
    if (mounted) setState(() => saving = false);
  }

  Future<void> _deleteSnapshot(String id) async {
    try {
      await Books.cashSnapshots.remove(id);
      toast('Snapshot deleted');
      await widget.reload();
    } catch (e) {
      toastError(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    final a = AppSession.instance.access!;
    final app = d.cashInApp, diff = app == null ? null : diffSar(cashInHand, app);
    final tone = diff == null
        ? 'unknown'
        : diff < -0.01
            ? 'short'
            : (diff > 0.01 ? 'extra' : 'perfect');
    final toneColor = tone == 'short'
        ? AppColors.danger
        : (tone == 'extra'
            ? AppColors.warning
            : tone == 'unknown'
                ? AppColors.muted
                : AppColors.success);
    final toneLabel = tone == 'unknown'
        ? 'Not known'
        : tone == 'short'
            ? 'Cash Shortage'
            : (tone == 'extra' ? 'Extra Cash Found' : 'Perfect Match');

    String n(double? v) => v == null ? '—' : num2(v);

    return ListView(padding: const EdgeInsets.fromLTRB(14, 8, 14, 24), children: [
      MissingParts(d.failed, widget.reload),
      Panel(
        key: const Key('cash-in-app-card'),
        padding: const EdgeInsets.all(14),
        borderColor: AppColors.primary.withValues(alpha: .3),
        gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color.alphaBlend(AppColors.accent.withValues(alpha: .9), AppColors.card), AppColors.card]),
        onTap: () => _info('Total Cash In App',
            'Total Invest:        ${n(d.totalInvest)}\n− Wholesale Value:   ${n(d.wholesaleValue)}\n− Employee Outstand: ${n(d.employeeOutstanding)}\n──────────\n= Cash In App:       ${n(d.cashInApp)}'),
        child: Row(children: [
          IconTile(Lucide.wallet, size: 38, bg: AppColors.accent, color: AppColors.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('Total Cash In App').toUpperCase(),
                  style: TextStyle(fontSize: 12, letterSpacing: .6, fontWeight: FontWeight.w600, color: AppColors.primary)),
              const SizedBox(height: 2),
              Money(d.cashInApp, key: const Key('cash-in-app'), size: 27, color: AppColors.accentFg),
            ]),
          ),
        ]),
      ),
      if (a.hasPage('ai-insights'))
        Panel(
          color: AppColors.soft,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          onTap: () => goRoute(context, 'ai-insights'),
          child: Row(children: [
            IconTile(Lucide.sparkles, size: 38, bg: AppColors.border.withValues(alpha: .6), color: AppColors.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('Ask ShRiAh AI').toUpperCase(), style: TextStyle(fontSize: 12, letterSpacing: .6, fontWeight: FontWeight.w600, color: AppColors.muted)),
                Text(tr('Get insights on demand'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
              ]),
            ),
            Icon(Lucide.chevronRight, color: AppColors.muted),
          ]),
        ),
      SectionCard(
        title: '01 · Company Foundation',
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Column(children: [
          _row('Company Opening Balance', d.companyOpening,
              trailing: a.isSuperAdmin && d.companyOpening != null
                  ? InkWell(
                      onTap: () => _editOpening(d.companyOpening!),
                      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Icon(Lucide.pencil, size: 15, color: AppColors.muted)))
                  : null),
          Divider(height: 1, color: AppColors.border.withValues(alpha: .6)),
          _row('Total Shop Cash Position', d.totalShopCash, onTap: _shopsDrill),
          Divider(height: 1, color: AppColors.border.withValues(alpha: .6)),
          _row('Total Invest', d.totalInvest,
              bold: true, onTap: () => _info('Total Invest', '${n(d.companyOpening)} + ${n(d.totalShopCash)} + ${n(d.companyBalance)} = ${n(d.totalInvest)}')),
        ]),
      ),
      const Eyebrow('Wholesale & Employee', number: '02'),
      StatTile('Wholesale Current Value', d.wholesaleValue, icon: Lucide.package, onTap: _whDrill),
      StatTile('Employee Outstanding', d.employeeOutstanding, icon: Lucide.link),
      StatTile('Current Company Balance', d.companyBalance,
          icon: Lucide.building2,
          onTap: () => _info('Current Company Balance', 'Opening ${n(d.companyOpeningMonth)} + Income − Expense = ${n(d.companyBalance)}')),
      SectionCard(
        title: '04 · Cash In Hand',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr('Real-world cash holders'), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
          Text(tr('Add every person or location that physically holds cash.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
          const SizedBox(height: 10),
          for (var i = 0; i < holders.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                Expanded(
                  child: TextFormField(
                    key: ValueKey('h-name-$i-${holders.length}'),
                    initialValue: holders[i].name,
                    decoration: InputDecoration(hintText: '${tr('Holder')} ${i + 1}', filled: true, fillColor: AppColors.soft),
                    onChanged: (v) {
                      holders[i].name = v;
                      _persist();
                    },
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 115,
                  child: TextFormField(
                    key: ValueKey('h-amt-$i-${holders.length}'),
                    initialValue: holders[i].amount == 0 ? '' : num2(holders[i].amount).replaceAll(',', ''),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: numInput,
                    textAlign: TextAlign.end,
                    decoration: InputDecoration(hintText: '0', filled: true, fillColor: AppColors.soft),
                    onChanged: (v) {
                      setState(() => holders[i].amount = parseNum(v) ?? 0);
                      _persist();
                    },
                  ),
                ),
                IconButton(
                  tooltip: tr('Delete'),
                  icon: Icon(Lucide.trash2, color: AppColors.muted, size: 20),
                  onPressed: holders.length <= 1
                      ? null
                      : () {
                          setState(() => holders.removeAt(i));
                          _persist();
                        },
                ),
              ]),
            ),
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => holders.add(_Holder('', 0))),
            child: DottedBox(
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(Lucide.plus, size: 16, color: AppColors.foreground),
              const SizedBox(width: 4),
              Text(tr('Add Holder'), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13))
            ])),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(16)),
            child: Row(children: [
              Expanded(
                  child: Text(tr('Total Cash In Hand').toUpperCase(),
                      style: TextStyle(fontSize: 12, letterSpacing: .5, fontWeight: FontWeight.w600, color: AppColors.muted))),
              Money(cashInHand, size: 20),
            ]),
          ),
          const SizedBox(height: 10),
          GradientButton('${tr('Save Today')} (${WorkingDate.instance.date})', icon: Lucide.save, onPressed: saving ? null : _saveSnapshot),
        ]),
      ),
      SectionCard(
        title: '04b · Cash In Hand History',
        child: d.snapshots.isEmpty
            ? Padding(
                padding: const EdgeInsets.symmetric(vertical: 18),
                child: Column(children: [
                  Icon(Lucide.history, color: AppColors.muted, size: 20),
                  const SizedBox(height: 6),
                  Text(tr('No saved snapshots yet. Save your first daily cash count above.'),
                      textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted, fontSize: 13)),
                ]),
              )
            : Column(children: [
                for (final s in d.snapshots)
                  Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                    decoration: BoxDecoration(
                        color: AppColors.soft.withValues(alpha: .35), borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            Text('${s['snapshot_date']}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                            const SizedBox(width: 8),
                            () {
                              final df = toNum(s['difference']);
                              if (df < -0.01) return Flexible(child: TonePill('${tr('Shortage')} ${num2(df)}', AppColors.danger, filled: true));
                              if (df > 0.01) return Flexible(child: TonePill('${tr('Extra')} +${num2(df)}', AppColors.warning, filled: true));
                              return Flexible(child: TonePill(tr('Matched'), AppColors.success, filled: true));
                            }(),
                          ]),
                          const SizedBox(height: 3),
                          Text('${tr('Hand')} ${num2(s['cash_in_hand'])} · ${tr('App')} ${num2(s['cash_in_app'])}',
                              style: TextStyle(fontSize: 12, color: AppColors.muted)),
                        ]),
                      ),
                      IconButton(
                          tooltip: tr('Delete'), icon: Icon(Lucide.trash2, size: 16, color: AppColors.muted), onPressed: () => _deleteSnapshot('${s['id']}')),
                    ]),
                  ),
              ]),
      ),
      const Eyebrow('Verification', number: '05'),
      Panel(
        color: toneColor == AppColors.warning ? const Color(0xFFFFFBEB) : toneColor.withValues(alpha: .07),
        borderColor: toneColor.withValues(alpha: .35),
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: toneColor.withValues(alpha: .15), borderRadius: BorderRadius.circular(99)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(
                  tone == 'short'
                      ? Lucide.trendingDown
                      : tone == 'extra'
                          ? Lucide.trendingUp
                          : tone == 'unknown'
                              ? Lucide.circleAlert
                              : Lucide.circleCheck,
                  size: 13,
                  color: tone == 'extra' ? AppColors.warning : toneColor),
              const SizedBox(width: 4),
              Text(tr(toneLabel).toUpperCase(),
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: .4, color: tone == 'extra' ? AppColors.warning : toneColor)),
            ]),
          ),
          const SizedBox(height: 6),
          Text(tr('Cash In Hand − Cash In App'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
          const SizedBox(height: 8),
          Money(diff?.abs(), size: 28, color: tone == 'extra' ? AppColors.warning : toneColor),
        ]),
      ),
    ]);
  }

  Widget _row(String label, double? v, {bool bold = false, VoidCallback? onTap, Widget? trailing}) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 11),
          child: Row(children: [
            Expanded(child: Text(tr(label), style: TextStyle(fontSize: 13, fontWeight: bold ? FontWeight.w700 : FontWeight.w400))),
            if (trailing != null) trailing,
            const SizedBox(width: 6),
            Money(v, size: bold ? 17 : 13.5, decimals: !bold, color: bold ? AppColors.primary : null),
            if (onTap != null && !bold) Icon(Lucide.chevronRight, size: 16, color: AppColors.muted),
          ]),
        ),
      );

  void _info(String title, String formula) => showDialog(
        context: context,
        builder: (c) => SheetDialog(
          title: Text(tr(title)),
          content: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
                color: AppColors.soft.withValues(alpha: .5), borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
            child: Text(formula, style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Close')))],
        ),
      );

  void _drill(String title, List<(String, double)> lines, String totalLabel, double? total) => showSheet<void>(
        context,
        (c) => ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), children: [
          SheetTitle(tr(title)),
          if (lines.isEmpty) Text(tr('No shops yet.'), style: TextStyle(fontSize: 13, color: AppColors.muted)),
          for (final l in lines)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
              child:
                  Row(children: [Expanded(child: Text(tr(l.$1), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500))), Money(l.$2, size: 14.5)]),
            ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: tintBox(radius: 13),
            child: Row(children: [Expanded(child: SmallCaps(totalLabel, color: AppColors.primary)), Money(total, size: 18)]),
          ),
        ]),
      );

  void _shopsDrill() => _drill('Shop Cash Position Breakdown', [for (final s in widget.d.shops) (s.name, s.position)], 'Total', widget.d.totalShopCash);

  void _whDrill() => _drill(
      'Warehouse Current Value',
      [
        if (widget.d.wh case final w?) ...[
          ('Current Stock', w.currentStock),
          ('Receivable', w.receivable),
          if (w.customerAdvance > 0) ('Customer advances (we owe)', -w.customerAdvance)
        ],
      ],
      'Current Value',
      widget.d.wholesaleValue);

  Future<void> _editOpening(double current) async {
    Map? status;
    try {
      status = await db.rpc('company_opening_status') as Map?;
    } catch (_) {
      toast('Only Super Admin can edit this.', error: true);
      return;
    }
    if (!mounted) return;
    final pinSet = status?['pin_set'] == true;
    final amount = TextEditingController(text: current.toStringAsFixed(current % 1 == 0 ? 0 : 2));
    final note = TextEditingController();
    final pin = TextEditingController();
    final newPin = TextEditingController();
    final newPin2 = TextEditingController();
    var mode = pinSet ? 'edit' : 'pin';
    await showDialog(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => SheetDialog(
          title: Text(tr('Company Opening Balance')),
          content: SingleChildScrollView(
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: mode == 'pin'
                    ? [
                        Text(
                            tr(pinSet
                                ? 'Change the edit password.'
                                : 'First, set a hard edit password (min 8 characters, letters + numbers). You will need it every time you edit.'),
                            style: const TextStyle(fontSize: 12)),
                        if (pinSet) Labeled('Current password', child: TextField(controller: pin, obscureText: true)),
                        Labeled('New password', child: TextField(controller: newPin, obscureText: true)),
                        Labeled('Confirm new password', child: TextField(controller: newPin2, obscureText: true)),
                      ]
                    : [
                        Text('${tr('Current')}: ${num2(current)} SAR', style: TextStyle(fontSize: 13, color: AppColors.muted)),
                        Labeled('New amount (SAR)',
                            child:
                                TextField(controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), inputFormatters: numInput)),
                        Labeled('Reason / note (optional)', child: TextField(controller: note)),
                        Labeled('Edit password', child: TextField(controller: pin, obscureText: true)),
                        TextButton(onPressed: () => set(() => mode = 'pin'), child: Text(tr('Change edit password'))),
                      ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Cancel'))),
            SaveButton(
              onPressed: () async {
                try {
                  if (mode == 'pin') {
                    if (newPin.text != newPin2.text) {
                      toast('Passwords do not match', error: true);
                      return;
                    }
                    await db.rpc('set_company_opening_pin', params: {'new_pin': newPin.text, 'old_pin': pinSet ? pin.text : null});
                    toast('Edit password saved');
                    set(() => mode = 'edit');
                  } else {
                    final n = parseNum(amount.text);
                    if (n == null || n < 0) {
                      toast('Enter a valid amount', error: true);
                      return;
                    }
                    await db.rpc('update_company_opening', params: {'new_amount': n, 'pin': pin.text, 'note': note.text});
                    toast('Company Opening Balance updated');
                    if (c.mounted) Navigator.pop(c);
                    await widget.reload();
                  }
                } catch (e) {
                  toastError(e);
                }
              },
              child: Text(tr(mode == 'pin' ? 'Save password' : 'Update balance')),
            ),
          ],
        ),
      ),
    );
  }
}
