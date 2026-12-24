part of 'wholesale_screen.dart';

// ---------------- Wholesale expenses (wholesale-expenses-view.tsx) ----------------
const _paidLabels = {'cash': 'Cash', 'bank': 'Bank', 'customer': 'Customer'};
const _ranges = {'today': 'Today', 'week': 'This week', 'month': 'This month', 'custom': 'Date range', 'all': 'All'};

class WholesaleExpenses extends StatefulWidget {
  final SdPerms sd;
  const WholesaleExpenses({super.key, required this.sd});
  @override
  State<WholesaleExpenses> createState() => _WholesaleExpensesState();
}

class _WholesaleExpensesState extends State<WholesaleExpenses> {
  String range = 'month', q = '', cat = 'all', user = 'all', paid = 'all';
  String from = '${riyadhToday().substring(0, 8)}01', to = riyadhToday();
  final _k = GlobalKey<AsyncBodyState>();
  Map<String, String> names = {};

  bool get _manage => AppSession.instance.access!.isAdmin || AppSession.instance.access!.isManager;

  @override
  void initState() {
    super.initState();
    profileNames().then((n) => safeSet(() => names = n), onError: (Object e, StackTrace st) => logError('expense names', e, st));
  }

  (String?, String?) get _span {
    final today = riyadhToday(), t = DateTime.parse('${today}T00:00:00Z');
    return switch (range) {
      'today' => (today, today),
      'week' => (ymd(t.subtract(Duration(days: t.weekday - 1))), today),
      'month' => ('${today.substring(0, 8)}01', today),
      'custom' => (from, to),
      _ => (null, null),
    };
  }

  void _span2(VoidCallback f) {
    setState(f);
    _k.currentState?.reload();
  }

  String _name(dynamic id) => names['$id'] ?? '—';

  String _paidText(Map r) {
    final base = tr(_paidLabels[r['paid_from']] ?? '${r['paid_from']}');
    if (r['paid_from'] == 'customer' && (r['customer'] as Map?)?['name'] != null) return '$base • ${(r['customer'] as Map)['name']}';
    if (r['paid_from'] == 'bank' && r['bank_account'] != null) return '$base • ${r['bank_account']}';
    return base;
  }

  Map<String, double> _group(List<Map<String, dynamic>> l, String Function(Map) key) {
    final m = <String, double>{};
    for (final r in l) {
      m[key(r)] = (m[key(r)] ?? 0) + toNum(r['amount']);
    }
    return Map.fromEntries(m.entries.toList()..sort((a, b) => b.value.compareTo(a.value)));
  }

  Widget _breakdown(String title, Map<String, double> m) => Panel(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Align(alignment: AlignmentDirectional.centerStart, child: SmallCaps(title)),
          for (final e in m.entries)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(children: [
                Expanded(child: Text(e.key, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14))),
                Text(num2(e.value), style: const TextStyle(fontSize: 14))
              ]),
            ),
        ]),
      );

  @override
  Widget build(BuildContext context) => AsyncBody<List<Map<String, dynamic>>>(
        key: _k,
        load: () async {
          final (f0, f1) = _span;
          var x = db
              .from('wholesale_expenses')
              .select(
                  'id,expense_date,category,category_id,amount,payment_method,paid_from,customer_id,bank_account,notes,reference_no,created_by,created_at,customer:pos_customers!wholesale_expenses_customer_id_fkey(name)')
              .eq('is_deleted', false);
          if (f0 != null) x = x.gte('expense_date', f0);
          if (f1 != null) x = x.lte('expense_date', f1);
          return fetchAllRows(() => x.order('expense_date', ascending: false).order('created_at', ascending: false).order('id'), complete: true);
        },
        builder: (context, all, reload) {
          final list = all
              .where((r) =>
                  (cat == 'all' || r['category'] == cat) &&
                  (user == 'all' || r['created_by'] == user) &&
                  (paid == 'all' || r['paid_from'] == paid) &&
                  (q.isEmpty ||
                      '${r['category']} ${r['notes'] ?? ''} ${r['reference_no'] ?? ''} ${r['payment_method'] ?? ''} ${r['amount']}'.toLowerCase().contains(q)))
              .toList();
          final total = list.fold<double>(0, (s, r) => s + toNum(r['amount']));
          return ListView(padding: const EdgeInsets.fromLTRB(14, 10, 14, 90), children: [
            Row(children: [
              Icon(Lucide.receipt, size: 19, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(child: Text(tr('W. Expense'), style: TextStyle(fontFamily: UiPrefs.instance.displayFont, fontSize: 18, fontWeight: FontWeight.w700))),
              if (_manage)
                IconButton(
                    tooltip: tr('Manage categories'),
                    icon: Icon(Lucide.settings2, size: 17, color: AppColors.muted),
                    onPressed: () => showDialog<void>(context: context, builder: (_) => const _ExpenseCategories())),
              SaveButton.icon(
                key: const Key('wexp-add'),
                style: FilledButton.styleFrom(minimumSize: const Size(0, 38), padding: const EdgeInsets.symmetric(horizontal: 12)),
                onPressed: () async {
                  if (!widget.sd.can('allow_expense')) return toast('You do not have permission to add expenses', error: true);
                  if (await expenseForm(context, widget.sd)) reload();
                },
                icon: const Icon(Lucide.plus, size: 16),
                label: Text(tr('Add Expense')),
              ),
            ]),
            Panel(
              margin: const EdgeInsets.only(top: 12, bottom: 10),
              padding: const EdgeInsets.all(12),
              color: Color.alphaBlend(AppColors.primary.withValues(alpha: .05), AppColors.card),
              borderColor: AppColors.primary.withValues(alpha: .2),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Align(alignment: AlignmentDirectional.centerStart, child: SmallCaps('${tr('Total')} · ${tr(_ranges[range]!)}')),
                Text(sar(total), style: const TextStyle(fontSize: 24, height: 1.3, fontWeight: FontWeight.w700)),
                Text('${list.length} ${tr(list.length == 1 ? 'expense' : 'expenses')}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ]),
            ),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final e in _ranges.entries)
                GestureDetector(
                  key: Key('wexp-range-${e.key}'),
                  onTap: () => _span2(() => range = e.key),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                    decoration: BoxDecoration(
                        color: range == e.key ? AppColors.primary : AppColors.card,
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(color: range == e.key ? AppColors.primary : AppColors.border)),
                    child: Text(tr(e.value), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: range == e.key ? Colors.white : null)),
                  ),
                ),
            ]),
            if (range == 'custom') ...[
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: DateField(label: '', value: from, onChanged: (v) => _span2(() => from = v))),
                const SizedBox(width: 8),
                Expanded(child: DateField(label: '', value: to, onChanged: (v) => _span2(() => to = v))),
              ]),
            ],
            const SizedBox(height: 10),
            TextField(
                decoration: InputDecoration(prefixIcon: const Icon(Lucide.search, size: 16), hintText: tr('Search note, reference…')),
                onChanged: (v) => setState(() => q = v.trim().toLowerCase())),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                  child: SelectBox(
                      value: cat,
                      options: [
                        ('all', 'All categories'),
                        for (final c in {for (final r in all) '${r['category']}', if (cat != 'all') cat}) (c, c)
                      ],
                      onChanged: (v) => setState(() => cat = v))),
              const SizedBox(width: 8),
              Expanded(
                  child: SelectBox(
                      value: user,
                      options: [
                        ('all', 'All users'),
                        for (final u in {
                          for (final r in all)
                            if (r['created_by'] != null) '${r['created_by']}',
                          if (user != 'all') user
                        })
                          (u, _name(u))
                      ],
                      onChanged: (v) => setState(() => user = v))),
            ]),
            const SizedBox(height: 8),
            SelectBox(
                value: paid,
                options: const [('all', 'Paid from: All'), ('cash', 'Cash'), ('bank', 'Bank'), ('customer', 'Customer')],
                onChanged: (v) => setState(() => paid = v)),
            if (_manage && list.isNotEmpty) ...[
              _breakdown('By category', _group(list, (r) => '${r['category']}')),
              _breakdown('By user', _group(list, (r) => _name(r['created_by'])))
            ],
            const SizedBox(height: 6),
            if (list.isEmpty)
              Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(tr('No expenses found'), textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: AppColors.muted))),
            MoreRows(
                count: list.length,
                row: (i) {
                  final r = list[i];
                  return Panel(
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    onTap: () => _detail(r),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${r['category']}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                          Text('${fmtDate(r['expense_date'])} · ${_paidText(r)} · ${_name(r['created_by'])}',
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                          if ('${r['notes'] ?? ''}'.isNotEmpty)
                            Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text('${r['notes']}',
                                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted))),
                        ]),
                      ),
                      const SizedBox(width: 12),
                      Text(sar(r['amount']), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                    ]),
                  );
                }),
          ]);
        },
      );

  void _detail(Map<String, dynamic> r) {
    final facts = [
      ('Amount', sar(r['amount'])),
      ('Category', '${r['category']}'),
      ('Expense date', (fmtDate(r['expense_date']))),
      ('Paid from', _paidText(r)),
      ('Reference', or(r['reference_no'], '—')),
      ('Note', or(r['notes'], '—')),
      ('Source', tr('Wholesale')),
      ('Created by', _name(r['created_by'])),
      ('Created at', fmtDateTime(r['created_at'])),
      ('Expense ID', '${r['id']}'.substring(0, 8).toUpperCase()),
    ];
    showDialog<void>(
      context: context,
      builder: (d) => SheetDialog(
        title: Text(tr('Expense details')),
        content: SingleChildScrollView(
          child: Container(
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
            child: Column(children: [
              for (final (i, f) in facts.indexed) ...[
                if (i > 0) Divider(height: 1, color: AppColors.border),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tr(f.$1), style: TextStyle(fontSize: 14, color: AppColors.muted)),
                    const SizedBox(width: 12),
                    Expanded(child: Text(f.$2, textAlign: TextAlign.right, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500))),
                  ]),
                ),
              ],
            ]),
          ),
        ),
        actions: !_manage
            ? null
            : [
                OutlinedButton.icon(
                  onPressed: () async {
                    if (!await confirm(d, 'Delete this expense?',
                        message: r['paid_from'] == 'customer' ? "The customer's due adjustment will be reversed." : 'The deduction will be reversed.',
                        ok: 'Delete',
                        danger: true)) {
                      return;
                    }
                    try {
                      await Books.wholesaleExpenses.remove(r['id']);
                      toast('Expense deleted — balances restored');
                      if (d.mounted) Navigator.pop(d);
                      _k.currentState?.reload();
                    } catch (e) {
                      showActionError(e);
                    }
                  },
                  icon: const Icon(Lucide.trash2, size: 16),
                  label: Text(tr('Delete')),
                ),
                SaveButton.icon(
                  onPressed: () async {
                    Navigator.pop(d);
                    if (await expenseForm(context, widget.sd, initial: r)) _k.currentState?.reload();
                  },
                  icon: const Icon(Lucide.pencil, size: 16),
                  label: Text(tr('Edit')),
                ),
              ],
      ),
    );
  }
}

/// Add / remove expense categories; one that is in use is archived instead of deleted.
class _ExpenseCategories extends StatefulWidget {
  const _ExpenseCategories();
  @override
  State<_ExpenseCategories> createState() => _ExpenseCategoriesState();
}

class _ExpenseCategoriesState extends State<_ExpenseCategories> {
  static const _table = 'wholesale_expense_categories';
  List<Map<String, dynamic>>? cats;
  final name = TextEditingController();
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = rows(await db.from(_table).select('id,name').eq('is_active', true).order('sort_order'));
      safeSet(() => cats = r);
    } catch (e) {
      toastError(e);
    }
  }

  Future<void> _add() async {
    final n = name.text.trim();
    if (n.isEmpty) return toast('Enter a category name', error: true);
    setState(() => busy = true);
    try {
      final old = await db.from(_table).select('id').eq('name', n).maybeSingle();
      if (old != null) {
        await mustChange(db.from(_table).update({'is_active': true}).eq('id', old['id']));
      } else {
        await db.from(_table).insert({'name': n, 'sort_order': 100});
      }
      name.clear();
      toast('Category added');
      await _load();
    } catch (e) {
      showActionError(e);
    }
    safeSet(() => busy = false);
  }

  Future<void> _remove(Map<String, dynamic> c) async {
    try {
      final used = rows(await db.from('wholesale_expenses').select('id').eq('category_id', c['id']).limit(1)).isNotEmpty;
      if (!mounted) return;
      if (!await confirm(context, 'Remove this category?',
          message: used
              ? 'This category is used by existing expenses. It will be archived instead of permanently deleted.'
              : '"${c['name']}" will be permanently deleted.',
          ok: used ? 'Archive' : 'Delete',
          danger: true)) {
        return;
      }
      if (used) {
        await mustChange(db.from(_table).update({'is_active': false}).eq('id', c['id']));
      } else {
        await mustChange(db.from(_table).delete().eq('id', c['id']));
      }
      toast(used ? 'Category archived' : 'Category deleted');
      await _load();
    } catch (e) {
      showActionError(e);
    }
  }

  @override
  Widget build(BuildContext context) => SheetDialog(
        title: Text(tr('Expense categories')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: TextField(controller: name, decoration: InputDecoration(hintText: tr('New category')))),
              const SizedBox(width: 8),
              FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size(46, 46), padding: EdgeInsets.zero),
                  onPressed: busy ? null : _add,
                  child: const Icon(Lucide.plus, size: 17)),
            ]),
            const SizedBox(height: 14),
            if (cats == null)
              const Loading()
            else
              Container(
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
                child: Column(children: [
                  for (final (i, c) in cats!.indexed) ...[
                    if (i > 0) Divider(height: 1, color: AppColors.border),
                    Padding(
                      padding: const EdgeInsets.only(left: 12, right: 2),
                      child: Row(children: [
                        Expanded(child: Text('${c['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14))),
                        IconButton(tooltip: tr('Delete'), icon: Icon(Lucide.trash2, size: 15, color: AppColors.muted), onPressed: () => _remove(c)),
                      ]),
                    ),
                  ],
                ]),
              ),
          ]),
        ),
      );
}

Future<bool> expenseForm(BuildContext context, SdPerms sd, {Map<String, dynamic>? initial}) async {
  final cats = rows(await db.from('wholesale_expense_categories').select('id,name').eq('is_active', true).order('sort_order'));
  if (initial?['category_id'] != null && !cats.any((c) => c['id'] == initial!['category_id'])) {
    cats.add({'id': initial!['category_id'], 'name': '${initial['category']} (archived)'});
  }
  if (!context.mounted) return false;
  return await showDialog<bool>(context: context, builder: (_) => _ExpenseForm(sd, cats, initial)) == true;
}
