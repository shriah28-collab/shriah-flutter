part of 'profit_summary_screen.dart';

Widget _formula(String title, List<(String, num, String)> lines) => Container(
      margin: const EdgeInsets.only(top: 6),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
            color: AppColors.soft.withValues(alpha: .4),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            alignment: Alignment.centerLeft,
            child: SmallCaps(title)),
        for (final l in lines)
          Container(
            color: l.$3 == '=' ? AppColors.soft.withValues(alpha: .3) : null,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(children: [
              Expanded(child: Text(tr(l.$1), style: TextStyle(fontSize: 13, fontWeight: l.$3 == '=' ? FontWeight.w600 : FontWeight.w400))),
              Text(
                  '${l.$3 == '-' ? '− ' : l.$3 == '+' ? '+ ' : ''}${num2(l.$2)}',
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: l.$3 == '=' ? FontWeight.w700 : FontWeight.w500,
                      color: l.$3 == '-'
                          ? AppColors.danger
                          : l.$3 == '+'
                              ? AppColors.success
                              : _profitTone(l.$2))),
            ]),
          ),
      ]),
    );

class ProfitReportView extends StatefulWidget {
  final Map report;
  const ProfitReportView({super.key, required this.report});
  @override
  State<ProfitReportView> createState() => _ProfitReportViewState();
}

class _ProfitReportViewState extends State<ProfitReportView> {
  final open = <String, String>{}; // shop id → income / expense / profit
  bool salary = true, company = false;

  Widget _shop(Map s) {
    final id = '${s['shop_id']}', view = open[id];
    final inc = toNum(s['profit_before_expense']), exp = toNum(s['total_expense']), net = toNum(s['net_profit']);
    Widget btn(String k, String label, num v, Color c) => Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => view == k ? open.remove(id) : open[id] = k),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
              decoration: BoxDecoration(
                  color: view == k ? c.withValues(alpha: .08) : AppColors.soft.withValues(alpha: .35),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: view == k ? c.withValues(alpha: .5) : AppColors.border)),
              child: Row(children: [_statBlock(label, v, c)]),
            ),
          ),
        );
    final list = [for (final e in (s['expenses'] as List? ?? [])) ('${e['date']}', '${e['note']}', toNum(e['amount']))];
    return Panel(
      margin: const EdgeInsets.only(bottom: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('${s['shop_name']}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600))),
          Icon(view == null ? Lucide.chevronDown : Lucide.chevronUp, size: 16, color: AppColors.muted)
        ]),
        const SizedBox(height: 10),
        Row(children: [
          btn('income', 'Income', inc, AppColors.success),
          const SizedBox(width: 8),
          btn('expense', 'Expense', exp, AppColors.danger),
          const SizedBox(width: 8),
          btn('profit', 'Profit', net, _profitTone(net))
        ]),
        if (view != null) const SizedBox(height: 6),
        if (view == 'income')
          _formula('Income Details', [
            ('Cash Sale', toNum(s['cash_sale']), '+'),
            ('Bank Withdraw', toNum(s['bank_withdraw']), '+'),
            ('Total Purchase', toNum(s['total_purchase']), '-'),
            ('Shop Income', inc, '=')
          ]),
        if (view == 'expense')
          _moneyRows(
              'No expenses in this period.',
              list.isEmpty ? [for (final e in (s['expense_breakdown'] as List? ?? [])) ('', '${e['label']}', toNum(e['amount']))] : list,
              'Total Shop Expense',
              exp,
              AppColors.danger),
        if (view == 'profit') _formula('Profit Calculation', [('Income', inc, '+'), ('Expense', exp, '-'), ('Net Profit', net, '=')]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final report = widget.report, t = report['totals'] as Map, c = report['company'] as Map;
    final shops = (report['shops'] as List).cast<Map>(), net = toNum(t['net_profit']), last = toNum(report['final_business_profit']);
    final people = [for (final s in shops) ...(s['salary_rows'] as List? ?? []).cast<Map>()];
    final txns = (c['txns'] as List? ?? []).cast<Map>();
    List<(String, String, num)> side(String type) => txns.isEmpty
        ? [for (final e in (c['${type}_breakdown'] as List? ?? [])) ('', '${e['label']}', toNum(e['amount']))]
        : [
            for (final x in txns)
              if (x['type'] == type) ('${x['date']}', [x['category'], x['note']].where((e) => or(e, '').isNotEmpty).join(' · '), toNum(x['amount']))
          ];
    Widget head(IconData icon, String title, bool on, VoidCallback tap) => InkWell(
          onTap: tap,
          child: Row(children: [
            Icon(icon, size: 16, color: AppColors.primary),
            const SizedBox(width: 8),
            Expanded(child: Text(tr(title), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
            Icon(on ? Lucide.chevronUp : Lucide.chevronDown, size: 16, color: AppColors.muted)
          ]),
        );
    Widget fact(String l, String v, [Color? col]) => Expanded(
          child: Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(color: AppColors.soft.withValues(alpha: .4), borderRadius: BorderRadius.circular(12)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr(l), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
              Text(v, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: col))
            ]),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Panel(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(children: [
          Expanded(
              child: Text(report['scope'] == 'company' ? tr('All Shops') : (shops.isEmpty ? '—' : '${shops.first['shop_name']}'),
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
          Text('${report['period_label']}', style: TextStyle(fontSize: 13, color: AppColors.muted)),
        ]),
      ),
      for (final s in shops) _shop(s),
      Panel(
        margin: const EdgeInsets.only(bottom: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const SmallCaps('Summary'),
          const SizedBox(height: 10),
          Row(children: [
            _statBlock('Total Income', toNum(t['profit_before_expense']), AppColors.success),
            const SizedBox(width: 10),
            _statBlock('Total Expense', toNum(t['total_expense']), AppColors.danger),
            const SizedBox(width: 10),
            _statBlock('Net Profit', net, _profitTone(net))
          ]),
        ]),
      ),
      Panel(
        margin: const EdgeInsets.only(bottom: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          head(Lucide.users, 'Salary Summary', salary, () => setState(() => salary = !salary)),
          if (salary) ...[
            const SizedBox(height: 12),
            Row(children: [
              fact('Total Employees', num2(t['salary_employee_count'])),
              const SizedBox(width: 8),
              fact('Worked Days', num2(t['salary_worked_days_total'])),
              const SizedBox(width: 8),
              fact('Salary Expense', sar(t['salary_total']), AppColors.primary)
            ]),
            const SizedBox(height: 8),
            Text(
                '${tr('Daily Salary = Monthly Salary ÷ 30 · Period')} = ${report['period_days']} ${tr('days')}. ${tr('Calculated from the Employee Profile salary; ledger balances are excluded.')}',
                style: TextStyle(fontSize: 12, color: AppColors.muted)),
            if (people.isEmpty)
              Padding(
                  padding: const EdgeInsets.all(12),
                  child:
                      Text(tr('No employees configured for this scope.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: AppColors.muted))),
            for (final x in people)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border.withValues(alpha: .5)))),
                child: Row(children: [
                  Expanded(child: Text('${x['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))),
                  Text('${num2(x['monthly_salary'])} · ${num2(x['worked_days'])}d', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  const SizedBox(width: 12),
                  Text(sar(x['calculated_salary']), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                ]),
              ),
          ],
        ]),
      ),
      Panel(
        margin: const EdgeInsets.only(bottom: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          head(Lucide.building2, 'Company (Head Office)', company, () => setState(() => company = !company)),
          const SizedBox(height: 10),
          Row(children: [
            _statBlock('Income', toNum(c['income']), AppColors.success),
            const SizedBox(width: 10),
            _statBlock('Expense', toNum(c['expense']), AppColors.danger),
            const SizedBox(width: 10),
            _statBlock('Net Position', toNum(c['net']), _profitTone(toNum(c['net'])))
          ]),
          if (company) ...[
            const SizedBox(height: 12),
            const Align(alignment: Alignment.centerLeft, child: SmallCaps('Income')),
            _moneyRows('No income in this period.', side('income'), 'Total Income', toNum(c['income']), AppColors.success),
            const SizedBox(height: 12),
            const Align(alignment: Alignment.centerLeft, child: SmallCaps('Expense')),
            _moneyRows('No expense in this period.', side('expense'), 'Total Expense', toNum(c['expense']), AppColors.danger),
          ],
        ]),
      ),
      Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [
            Color.alphaBlend(_profitTone(last).withValues(alpha: .12), AppColors.card),
            Color.alphaBlend(_profitTone(last).withValues(alpha: .05), AppColors.card)
          ]),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(width: 2, color: _profitTone(last).withValues(alpha: .4)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SmallCaps('Final Business Profit', icon: Lucide.wallet, color: AppColors.muted),
          const SizedBox(height: 6),
          Money(last, size: 29, color: _profitTone(last)),
          const SizedBox(height: 4),
          Text('${tr('Shop Net Profit')} ${sar(net)} + ${tr('Company Net Profit')} ${sar(c['net'])}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
        ]),
      ),
    ]);
  }
}

class _Saved extends StatelessWidget {
  @override
  Widget build(BuildContext context) => AsyncBody<List<Map<String, dynamic>>>(
        load: () async => rows(await db.from('profit_snapshots').select().order('created_at', ascending: false)),
        builder: (context, list, reload) {
          if (list.isEmpty) return EmptyState('No snapshots saved yet');
          return ListView(padding: const EdgeInsets.fromLTRB(14, 10, 14, 24), children: [
            for (final s in list)
              Panel(
                margin: const EdgeInsets.only(bottom: 8),
                onTap: () => _open(context, s, reload),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Icon(Lucide.calendarDays, size: 16, color: AppColors.muted),
                        const SizedBox(width: 8),
                        Flexible(
                            child: Text('${s['name']}',
                                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)))
                      ]),
                      const SizedBox(height: 2),
                      Text('${tr('Saved')} ${fmtDate(s['created_at'])}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                      const SizedBox(height: 3),
                      Text('${tr('Net Profit')}: ${sar(s['net_profit'])}',
                          style:
                              TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: toNum(s['net_profit']) < 0 ? AppColors.danger : AppColors.success)),
                    ]),
                  ),
                  Icon(Lucide.chevronRight, size: 16, color: AppColors.muted),
                ]),
              ),
          ]);
        },
      );

  void _open(BuildContext context, Map<String, dynamic> s, Future<void> Function() reload) => showSheet<void>(
        context,
        (c) => ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 0, 16, 20), children: [
          SheetTitle('${s['name']}'),
          Row(children: [
            if (s['payload'] is Map) ...[
              Expanded(
                  child: OutlinedButton.icon(
                      onPressed: () => shareProfitReport(context, s['payload'] as Map),
                      icon: const Icon(Lucide.printer, size: 16),
                      label: Text(tr('Print / PDF')))),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
                onPressed: () async {
                  if (!await confirm(c, 'Delete snapshot?',
                      message: tr('This removes the saved profit summary. No transactions are affected.'), danger: true, ok: 'Delete')) {
                    return;
                  }
                  try {
                    await Books.profits.remove(s['id']);
                    toast('Snapshot deleted');
                    if (c.mounted) Navigator.pop(c);
                    reload();
                  } catch (e) {
                    toastError(e);
                  }
                },
                icon: const Icon(Lucide.trash2, size: 16),
                label: Text(tr('Delete')),
              ),
            ),
          ]),
          const SizedBox(height: 12),
          if (s['payload'] is Map) ProfitReportView(report: s['payload'] as Map) else EmptyState('No details'),
        ]),
      );
}
