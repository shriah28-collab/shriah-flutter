part of 'monthly_screens.dart';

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
