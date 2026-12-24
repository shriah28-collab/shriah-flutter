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
                        danger: true)) return;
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

class _ExpenseForm extends StatefulWidget {
  final SdPerms sd;
  final List<Map<String, dynamic>> cats;
  final Map<String, dynamic>? initial;
  const _ExpenseForm(this.sd, this.cats, this.initial);
  @override
  State<_ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends State<_ExpenseForm> {
  late final Map<String, dynamic>? old = widget.initial;
  late String date = '${old?['expense_date'] ?? riyadhToday()}';
  late String? catId = old?['category_id']?.toString();
  late String paidFrom = '${old?['paid_from'] ?? 'cash'}';
  late Map<String, dynamic>? cust = old?['customer_id'] == null ? null : {'id': old!['customer_id'], 'name': (old!['customer'] as Map?)?['name'] ?? ''};
  double? due;
  bool saving = false;
  late final amount = TextEditingController(text: old == null ? '' : '${old!['amount']}');
  late final bank = TextEditingController(text: '${old?['bank_account'] ?? ''}');
  late final ref = TextEditingController(text: '${old?['reference_no'] ?? ''}');
  late final notes = TextEditingController(text: '${old?['notes'] ?? ''}');

  @override
  void initState() {
    super.initState();
    _loadDue();
  }

  @override
  void dispose() {
    for (final c in [amount, bank, ref, notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadDue() async {
    final id = cust?['id'];
    if (id == null) return;
    try {
      final d = await db.rpc('wh_customer_due', params: {'_customer': id, '_exclude_expense': old?['id']});
      if (id == cust?['id']) safeSet(() => due = toNum(d).toDouble());
    } catch (e) {
      toastError(e);
    }
  }

  double get amt => parseNum(amount.text) ?? 0;

  String? get _custError => paidFrom != 'customer' || cust == null || due == null
      ? null
      : due! <= 0
          ? 'No outstanding due available — this customer currently has no outstanding due to adjust.'
          : amt > due!
              ? "Expense amount cannot exceed the customer's outstanding due (maximum SAR ${due!.toStringAsFixed(2)})."
              : null;

  Future<void> _save() async {
    String? t(TextEditingController x) => x.text.trim().isEmpty ? null : x.text.trim();
    final cat = widget.cats.where((c) => '${c['id']}' == catId).firstOrNull;
    final err = !widget.sd.can('allow_expense')
        ? 'You do not have permission to add expenses'
        : old == null && date.compareTo(riyadhToday()) < 0 && !widget.sd.can('allow_backdated')
            ? 'Backdated entries are not allowed for your account'
            : cat == null
                ? 'Select a category'
                : amt <= 0
                    ? 'Enter an amount greater than 0'
                    : paidFrom == 'customer' && cust == null
                        ? 'Select a customer'
                        : paidFrom == 'customer' && due == null
                            ? 'Please wait — loading the customer due'
                            : _custError;
    if (err != null) return toast(err, error: true);
    setState(() => saving = true);
    final payload = {
      'expense_date': date,
      'category_id': cat!['id'],
      'category': '${cat['name']}'.replaceAll(RegExp(r' \(archived\)$'), ''),
      'amount': amt,
      'paid_from': paidFrom,
      'payment_method': paidFrom == 'customer' ? 'other' : paidFrom,
      'customer_id': paidFrom == 'customer' ? cust!['id'] : null,
      'bank_account': paidFrom == 'bank' ? t(bank) : null,
      'reference_no': t(ref),
      'notes': t(notes),
    };
    try {
      if (old == null) {
        await Books.wholesaleExpenses.add({...payload, 'created_by': AppSession.instance.user!.id});
      } else {
        await Books.wholesaleExpenses.change(old!['id'], payload);
      }
      toast(old == null ? 'Expense saved' : 'Expense updated');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      showActionError(e);
      safeSet(() => saving = false);
    }
  }

  Widget _customer() {
    Widget n(String l, String v, {Color? color}) => Expanded(
            child: Column(children: [
          Text(tr(l).toUpperCase(), style: TextStyle(fontSize: 12, color: AppColors.muted)),
          Text(v, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: color))
        ]));
    final e = _custError;
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
          onTap: () async {
            final c = await pickCustomer(context, allowAdd: false);
            if (c == null) return;
            safeSet(() {
              cust = c;
              due = null;
            });
            _loadDue();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              if (cust == null) ...[Icon(Lucide.search, size: 16, color: AppColors.muted), const SizedBox(width: 8)],
              Expanded(
                  child: Text(cust == null ? tr('Search customer name or phone') : '${cust!['name']}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, fontWeight: cust == null ? null : FontWeight.w600, color: cust == null ? AppColors.muted : null))),
              if (cust != null) Text(tr('Change'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.primary)),
            ]),
          ),
        ),
        if (cust != null)
          Container(
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: AppColors.soft.withValues(alpha: .5), borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              n('Current due', due == null ? '…' : num2(due)),
              n('Expense', '−${num2(amt)}'),
              n('Due after', due == null ? '…' : num2(due! - amt), color: due != null && due! - amt < 0 ? AppColors.danger : null)
            ]),
          ),
        if (e != null)
          Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(tr(e), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.danger))),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => SheetDialog(
        title: Text(tr(old == null ? 'Add Wholesale Expense' : 'Edit Wholesale Expense')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(
                child: Labeled(
                  tr('Expense date'),
                  child: DateField(
                    label: '',
                    value: date,
                    onChanged: (v) {
                      if (old == null && v.compareTo(riyadhToday()) < 0 && !widget.sd.can('allow_backdated'))
                        return toast('Backdated entries are not allowed for your account', error: true);
                      setState(() => date = v);
                    },
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                  child: Labeled(tr('Amount (SAR) *'),
                      child: TextField(
                          key: const Key('wexp-amount'),
                          controller: amount,
                          onChanged: (_) => setState(() {}),
                          keyboardType: const TextInputType.numberWithOptions(decimal: true)))),
            ]),
            Labeled(tr('Category *'),
                child: SelectBox(
                    fieldKey: const Key('wexp-cat'),
                    value: catId,
                    hint: 'Select category',
                    options: [for (final c in widget.cats) ('${c['id']}', '${c['name']}')],
                    onChanged: (v) => setState(() => catId = v))),
            Labeled(tr('Paid from'),
                child: SegmentTabs(items: const [
                  ['cash', 'Cash'],
                  ['bank', 'Bank'],
                  ['customer', 'Customer']
                ], value: paidFrom, onChanged: (v) => setState(() => paidFrom = v), keyPrefix: 'wexp-from-')),
            if (paidFrom == 'bank')
              Labeled(tr('Bank account'), child: TextField(controller: bank, decoration: InputDecoration(hintText: tr('Optional, e.g. Al Rajhi ****1234')))),
            if (paidFrom == 'customer') _customer(),
            Labeled(tr('Reference / Voucher no.'), child: TextField(controller: ref, decoration: InputDecoration(hintText: tr('Optional')))),
            Labeled(tr('Note / Description'),
                child: TextField(controller: notes, minLines: 2, maxLines: 4, decoration: InputDecoration(hintText: tr('Optional')))),
          ]),
        ),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('Cancel'))),
          FilledButton(
              key: const Key('wexp-save'),
              onPressed: saving || _custError != null ? null : _save,
              child: Text(tr(saving
                  ? 'Saving…'
                  : old == null
                      ? 'Save expense'
                      : 'Save changes'))),
        ],
      );
}

/// SalesDeliveryDashboard (store-admin.tsx) — quick actions, today's counts, recent entries.
class _SdDashboard extends StatelessWidget {
  final VoidCallback onSale, onPurchase, onProducts;
  final Future<void> Function([Map<String, dynamic>?]) onPaymentIn;
  final void Function(String) onTab;
  final VoidCallback? onExpenses;
  const _SdDashboard(
      {required this.onSale, required this.onPurchase, required this.onPaymentIn, required this.onTab, required this.onProducts, this.onExpenses});

  Future<(Map<String, int>, List<Map<String, dynamic>>)> _load() async {
    final w = WorkingDate.instance.date;
    final start = DateTime.parse('${w}T00:00:00+03:00').toUtc().toIso8601String(), end = DateTime.parse('${w}T23:59:59+03:00').toUtc().toIso8601String();
    final r = await Future.wait<dynamic>([
      db.from('shop_orders').select('id').eq('status', 'pending').eq('is_deleted', false),
      fetchAllRows(() => db.from('shop_sales').select('id').gte('created_at', start).lte('created_at', end).eq('is_deleted', false).order('id')),
      fetchAllRows(() => db.from('shop_purchases').select('id').gte('created_at', start).lte('created_at', end).eq('is_deleted', false).order('id')),
      db.from('shop_sales').select('id,invoice_number,total,created_at,customer_name').eq('is_deleted', false).order('created_at', ascending: false).limit(8),
      db.from('shop_purchases').select('id,total,created_at,supplier_name').eq('is_deleted', false).order('created_at', ascending: false).limit(8),
      db.from('pos_payments').select('id,amount,created_at,kind,notes').eq('kind', 'payment_in').order('created_at', ascending: false).limit(8),
    ]);
    final items = <Map<String, dynamic>>[
      for (final x in rows(r[3]))
        {'kind': 'Sale', 'title': x['customer_name'] ?? 'Invoice #${x['invoice_number'] ?? ''}', 'amount': toNum(x['total']), 'at': '${x['created_at']}'},
      for (final x in rows(r[4])) {'kind': 'Purchase', 'title': x['supplier_name'] ?? 'Purchase', 'amount': toNum(x['total']), 'at': '${x['created_at']}'},
      for (final x in rows(r[5])) {'kind': 'Payment In', 'title': x['notes'] ?? 'Payment received', 'amount': toNum(x['amount']), 'at': '${x['created_at']}'},
    ]..sort((a, b) => '${b['at']}'.compareTo('${a['at']}'));
    return ({'pending': (r[0] as List).length, 'sales': (r[1] as List).length, 'purchases': (r[2] as List).length}, items.take(12).toList());
  }

  @override
  Widget build(BuildContext context) => AsyncBody<(Map<String, int>, List<Map<String, dynamic>>)>(
        load: _load,
        builder: (context, d, reload) {
          final (c, recent) = d;
          Widget tile(IconData i, String l, VoidCallback? f, {int? badge, bool primary = false}) => Panel(
              color: primary ? AppColors.primary.withValues(alpha: .06) : null,
              padding: EdgeInsets.zero,
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: f,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(children: [
                    Icon(i, color: primary ? AppColors.primary : AppColors.muted),
                    const SizedBox(width: 8),
                    Expanded(child: Text(tr(l), style: const TextStyle(fontWeight: FontWeight.w600))),
                    if ((badge ?? 0) > 0) Badge(label: Text('$badge')),
                  ]),
                ),
              ));
          return RefreshIndicator(
            onRefresh: reload,
            child: ListView(padding: const EdgeInsets.all(12), children: [
              Text(tr('Quick actions'), style: const TextStyle(fontWeight: FontWeight.w700)),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                childAspectRatio: 3,
                children: [
                  tile(Lucide.shoppingBag, 'New Sale', onSale, primary: true),
                  tile(Lucide.truck, 'Purchase', onPurchase),
                  tile(Lucide.wallet, 'Payment In', () => onPaymentIn()),
                  tile(Lucide.users, 'Customers', () => onTab('customers')),
                  tile(Lucide.shoppingCart, 'Pending Orders', () => onTab('orders'), badge: c['pending']),
                  tile(Lucide.package, 'Products', onProducts),
                  if (onExpenses != null) tile(Lucide.receipt, 'Expenses', onExpenses),
                ],
              ),
              const SizedBox(height: 8),
              Text(tr("Today's activity"), style: const TextStyle(fontWeight: FontWeight.w700)),
              Row(children: [
                Expanded(child: StatTile('Sales today', c['sales'], money: false)),
                Expanded(child: StatTile('Purchases today', c['purchases'], money: false)),
                Expanded(child: StatTile('Pending orders', c['pending'], money: false)),
              ]),
              const SizedBox(height: 8),
              Text(tr('Recent entries'), style: const TextStyle(fontWeight: FontWeight.w700)),
              if (recent.isEmpty) EmptyState('No recent activity'),
              for (final r in recent)
                ListTile(
                  dense: true,
                  title: Text('${r['title']}', maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${tr('${r['kind']}')} · ${fmtDateTime(r['at'])}'),
                  trailing: Text(sar(r['amount']), style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
            ]),
          );
        },
      );
}
