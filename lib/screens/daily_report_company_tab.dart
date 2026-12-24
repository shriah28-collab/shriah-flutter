part of 'daily_report_screen.dart';

class _CompanyTab extends StatelessWidget {
  final String date;
  const _CompanyTab({super.key, required this.date});
  @override
  Widget build(BuildContext context) {
    final a = AppSession.instance.access!;
    if (!a.allowed.contains('company-transactions')) return const _StateMsg('You do not have access to Company Transaction data.');
    return AsyncBody<List<dynamic>>(
      load: () => Future.wait<dynamic>([
        fetchAllRows(() => db
            .from('company_transactions')
            .select('id,txn_type,category,amount,notes,txn_date,created_at,created_by')
            .eq('is_deleted', false)
            .eq('txn_date', date)
            .order('created_at')),
        profileNames(),
      ]),
      builder: (context, r, _) {
        final txns = r[0] as List<Map<String, dynamic>>;
        final names = r[1] as Map<String, String>;
        final income = txns.where((t) => t['txn_type'] == 'income').toList();
        final expense = txns.where((t) => t['txn_type'] == 'expense').toList();
        List<Widget> groups(List<Map<String, dynamic>> l, String tone) => [
              for (final g in _groupBy(l, (t) => or(t['category'], 'Other')).entries)
                _group(g.key, _sum(g.value, 'amount'), tone, [
                  for (final t in g.value) _txn(or(t['notes'], g.key), toNum(t['amount']), timeOf(t['created_at']), null, names['${t['created_by']}'], tone),
                ]),
            ];
        return ListView(padding: const EdgeInsets.all(12), children: [
          _Section(
              label: 'Income',
              icon: Lucide.trendingUp,
              total: _sum(income, 'amount'),
              count: income.length,
              tone: 'success',
              children: groups(income, 'success')),
          _Section(
              label: 'Expense',
              icon: Lucide.trendingDown,
              total: _sum(expense, 'amount'),
              count: expense.length,
              tone: 'danger',
              children: groups(expense, 'danger')),
        ]);
      },
    );
  }
}
