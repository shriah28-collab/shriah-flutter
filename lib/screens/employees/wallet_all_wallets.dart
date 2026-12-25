part of 'wallet.dart';

/// Admin/manager view of every linked employee's wallet.
class AllWallets extends StatefulWidget {
  const AllWallets({super.key});
  @override
  State<AllWallets> createState() => _AllWalletsState();
}

class _AllWalletsState extends State<AllWallets> {
  bool get _canCats {
    final a = AppSession.instance.access!;
    return (a.isAdmin || a.isManager) && ['create', 'edit', 'delete'].any((k) => a.has('employees.expense_categories.$k'));
  }

  bool showFilters = false;
  String preset = 'month', emp = 'all', shop = 'all', cat = 'all', kind = 'all', search = '';
  late String from, to;
  int reload = 0;

  @override
  void initState() {
    super.initState();
    _apply('month');
  }

  void _apply(String p) {
    preset = p;
    final today = riyadhToday();
    if (p == 'custom') return;
    if (p == 'today') {
      from = today;
      to = today;
    } else if (p == 'yesterday') {
      from = to = addDaysYmd(today, -1);
    } else if (p == 'week') {
      from = addDaysYmd(today, -6);
      to = today;
    } else {
      from = '${today.substring(0, 7)}-01';
      to = today;
    }
  }

  @override
  Widget build(BuildContext context) => AsyncBody<List<List<Map<String, dynamic>>>>(
        key: ValueKey('$from$to$reload'),
        load: () async {
          final r = await Future.wait<dynamic>([
            db.from('employees').select('id, name, shop_id, shop_name, user_id').eq('is_deleted', false).not('user_id', 'is', null).order('name'),
            db.from('employee_expense_categories').select('id, name').order('sort_order'),
            db
                .from('employee_expenses')
                .select(walletCols)
                .eq('is_deleted', false)
                .gte('txn_date', from)
                .lte('txn_date', to)
                .order('txn_date', ascending: false)
                .order('created_at', ascending: false),
          ]);
          return [rows(r[0]), rows(r[1]), rows(r[2])];
        },
        builder: (context, d, reloadFn) {
          final emps = {for (final e in d[0]) '${e['id']}': e};
          final shops = <String, String>{
            for (final e in d[0])
              if (e['shop_id'] != null && e['shop_name'] != null) '${e['shop_id']}': '${e['shop_name']}'
          };
          final q = search.trim().toLowerCase();
          final list = d[2].where((x) {
            final e = emps['${x['employee_id']}'];
            if (e == null) return false;
            if (emp != 'all' && x['employee_id'] != emp) return false;
            if (shop != 'all' && e['shop_id'] != shop) return false;
            if (cat != 'all' && x['category'] != cat) return false;
            if (kind != 'all' && x['kind'] != kind) return false;
            if (q.isNotEmpty && !'${e['name']} ${x['note']} ${x['amount']}'.toLowerCase().contains(q)) return false;
            return true;
          }).toList();
          final t = computeWalletTotals(list);
          String nameOf(dynamic id) => '${emps['$id']?['name'] ?? '—'}';
          return ListView(padding: const EdgeInsets.fromLTRB(14, 8, 14, 24), children: [
            Row(children: [
              Expanded(
                child: UiPrefs.instance.aurora
                    ? const SizedBox.shrink()
                    : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(tr('Employee Wallet'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                        Text(tr('Tracking only — never affects company accounting.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                      ]),
              ),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                const SmallCaps('Balance'),
                Money(t.balance, decimals: true, size: 16, color: t.balance >= 0 ? AppColors.primary : AppColors.danger)
              ]),
            ]),
            const SizedBox(height: 6),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final o in const [
                    ['today', 'Today'],
                    ['yesterday', 'Yesterday'],
                    ['week', 'This Week'],
                    ['month', 'This Month'],
                    ['custom', 'Custom']
                  ])
                    ChoicePill(label: Text(tr(o[1])), selected: preset == o[0], onSelected: (_) => setState(() => _apply(o[0]))),
                ]),
              ),
              PopupMenuButton<String>(
                onSelected: (v) async {
                  if (v == 'filters') return setState(() => showFilters = !showFilters);
                  if (v != 'cats') return _export(v, list, nameOf);
                  await pushSheet<void>(context, (_) => const ExpenseCategories());
                  safeSet(() => reload++);
                },
                itemBuilder: (_) => [
                  if (_canCats) menuItem('cats', Lucide.tags, 'Expense Categories'),
                  menuItem('filters', Lucide.slidersHorizontal, showFilters ? 'Hide filters' : 'Filters'),
                  const PopupMenuDivider(),
                  menuItem('pdf', Lucide.fileText, 'Export PDF'),
                  menuItem('xlsx', Lucide.fileSpreadsheet, 'Export Excel'),
                  menuItem('share', Lucide.share2, 'Share Report'),
                ],
                child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
                    child: Icon(Lucide.ellipsisVertical, size: 18, color: AppColors.foreground)),
              ),
            ]),
            if (preset == 'custom') ...[
              const SizedBox(height: 6),
              Row(children: [
                Expanded(child: DateField(label: 'From', value: from, onChanged: (v) => setState(() => from = v))),
                const SizedBox(width: 8),
                Expanded(child: DateField(label: 'To', value: to, onChanged: (v) => setState(() => to = v))),
              ]),
            ],
            const SizedBox(height: 8),
            Row(children: [
              for (final (i, x) in [('Deposit', t.deposit, AppColors.success), ('Expense', t.expense, AppColors.danger), ('Records', null, null)].indexed) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: Panel(
                    margin: EdgeInsets.zero,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      SmallCaps(x.$1),
                      const SizedBox(height: 3),
                      x.$2 == null
                          ? Text('${list.length}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))
                          : Money(x.$2, decimals: true, size: 14, color: x.$3),
                    ]),
                  ),
                ),
              ],
            ]),
            if (showFilters)
              BoxCard(children: [
                TextField(
                    decoration: InputDecoration(prefixIcon: const Icon(Lucide.search, size: 16), hintText: tr('Search employee, note, or amount')),
                    onChanged: (v) => setState(() => search = v)),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                      child: SelectBox(
                          value: emp,
                          options: [('all', 'All employees'), for (final e in d[0]) ('${e['id']}', '${e['name']}')],
                          onChanged: (v) => setState(() => emp = v))),
                  const SizedBox(width: 8),
                  Expanded(
                      child: SelectBox(
                          value: shop,
                          options: [('all', 'All shops'), for (final e in shops.entries) (e.key, e.value)],
                          onChanged: (v) => setState(() => shop = v))),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                      child: SelectBox(
                          value: cat,
                          options: [('all', 'All categories'), for (final c in d[1]) ('${c['name']}', '${c['name']}')],
                          onChanged: (v) => setState(() => cat = v))),
                  const SizedBox(width: 8),
                  Expanded(
                      child: SelectBox(
                          value: kind,
                          options: const [('all', 'All types'), ('expense', 'Expense'), ('deposit', 'Deposit')],
                          onChanged: (v) => setState(() => kind = v))),
                ]),
              ]),
            const SizedBox(height: 8),
            ...() {
              final wal = <String, ({double dep, double exp, int pending})>{};
              for (final r in d[2]) {
                final k = '${r['employee_id']}';
                final c = wal[k] ?? (dep: 0.0, exp: 0.0, pending: 0);
                wal[k] = r['kind'] == 'deposit'
                    ? (
                        dep: c.dep + (r['status'] == 'verified' ? toNum(r['amount']).toDouble() : 0),
                        exp: c.exp,
                        pending: c.pending + (r['status'] == 'pending' ? 1 : 0)
                      )
                    : (dep: c.dep, exp: c.exp + (r['status'] == 'rejected' ? 0 : toNum(r['amount']).toDouble()), pending: c.pending);
              }
              final per = <String, ({double total, int count})>{};
              for (final x in list) {
                final c = per['${x['employee_id']}'] ?? (total: 0.0, count: 0);
                per['${x['employee_id']}'] = (total: c.total + toNum(x['amount']).toDouble(), count: c.count + 1);
              }
              final order = per.entries.toList()..sort((a, b) => b.value.total.compareTo(a.value.total));
              if (order.isEmpty) return <Widget>[];
              return <Widget>[
                const Eyebrow('By employee'),
                for (final e in order)
                  () {
                    final em = emps[e.key];
                    final w = wal[e.key] ?? (dep: 0.0, exp: 0.0, pending: 0);
                    final bal = w.dep - w.exp;
                    return Panel(
                      margin: const EdgeInsets.only(bottom: 6),
                      onTap: () => openEmployeePage(context, e.key, '${em?['name'] ?? ''}'),
                      child: Row(children: [
                        InitialCircle('${em?['name'] ?? '?'}'),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Row(children: [
                              Flexible(
                                  child: Text('${em?['name'] ?? 'Unknown'}',
                                      maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
                              if (w.pending > 0)
                                Padding(
                                    padding: const EdgeInsets.only(left: 6),
                                    child: TonePill('${w.pending} ${tr('pending')}', AppColors.warning, filled: true, icon: Lucide.clock)),
                            ]),
                            Text('${em?['shop_name'] ?? '—'} · ${e.value.count} ${tr('in range')}',
                                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                          ]),
                        ),
                        const SizedBox(width: 8),
                        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                          const SmallCaps('Wallet', icon: Lucide.wallet),
                          Money(bal, decimals: true, size: 14, color: bal >= 0 ? AppColors.primary : AppColors.danger)
                        ]),
                        const SizedBox(width: 4),
                        Icon(Lucide.chevronRight, size: 16, color: AppColors.muted),
                      ]),
                    );
                  }(),
                const SizedBox(height: 8),
              ];
            }(),
            Eyebrow('${tr('All transactions')} (${list.length})'),
            if (list.isEmpty) EmptyState('No transactions match these filters.'),
            for (final x in list)
              walletRow(
                context,
                x,
                who: nameOf(x['employee_id']),
                boxed: true,
                onTap: () => openWalletDetail(context, x, nameOf(x['employee_id'])),
                menu: x['kind'] == 'deposit' && x['status'] == 'pending'
                    ? IconButton(
                        tooltip: tr('Verify'),
                        icon: const Icon(Lucide.badgeCheck, color: AppColors.success),
                        onPressed: () async {
                          try {
                            await Books.wallet.change(x['id'], {
                              'status': 'verified',
                              'verified_by': AppSession.instance.user!.id,
                              'verified_at': DateTime.now().toUtc().toIso8601String(),
                            });
                            toast('Deposit verified');
                            safeSet(() => reload++);
                          } catch (e) {
                            toastError(e);
                          }
                        },
                      )
                    : null,
              ),
          ]);
        },
      );

  Future<void> _export(String how, List<Map<String, dynamic>> list, String Function(dynamic) nameOf) async {
    final t = computeWalletTotals(list);
    try {
      if (how == 'pdf') {
        await sharePdf('employee-wallet-$from-$to.pdf', [
          pdfHeader('Employee Wallet Report', subtitle: fmtRange(from, to)),
          pdfTable([
            'Date',
            'Employee',
            'Type',
            'Category',
            'Amount',
            'Note'
          ], [
            for (final r in list)
              [
                '${r['txn_date']}',
                nameOf(r['employee_id']),
                r['kind'] == 'deposit' ? 'Deposit' : 'Expense',
                '${r['category'] ?? '-'}',
                xMoney(r['amount']),
                '${r['note'] ?? ''}'
              ],
          ], right: {
            4
          }, widths: {
            0: 1.2,
            1: 1.6,
            2: 1,
            3: 1.2,
            4: 1,
            5: 2.5
          }),
          pdfSummary([
            ['Total Deposit', 'SAR ${xMoney(t.deposit)}'],
            ['Total Expense', 'SAR ${xMoney(t.expense)}'],
            ['Wallet Balance', 'SAR ${xMoney(t.balance)}']
          ]),
        ]);
      } else if (how == 'xlsx') {
        await shareExcel('employee-wallet-$from-$to.xlsx', {
          'Wallet': [
            ['Date', 'Employee', 'Type', 'Category', 'Amount', 'Status', 'Note'],
            for (final r in list)
              [
                r['txn_date'],
                nameOf(r['employee_id']),
                r['kind'] == 'deposit' ? 'Deposit' : 'Expense',
                r['category'],
                toNum(r['amount']),
                r['status'],
                r['note']
              ],
          ],
        });
      } else {
        final b = StringBuffer('*Employee Wallet Report*\n${fmtRange(from, to)}\n\n');
        for (final r in list) {
          b.writeln(
              '${r['txn_date']} · ${nameOf(r['employee_id'])} · ${r['kind'] == 'deposit' ? 'Deposit' : (r['category'] ?? 'Expense')} · SAR ${xMoney(r['amount'])}');
        }
        b.writeln('\nDeposit: SAR ${xMoney(t.deposit)}\nExpense: SAR ${xMoney(t.expense)}\nBalance: SAR ${xMoney(t.balance)}');
        await Share.share(b.toString());
      }
    } catch (e) {
      toastError(e);
    }
  }
}

/// Categories the employees can pick for an expense: add, rename, switch off, delete.
class ExpenseCategories extends StatefulWidget {
  const ExpenseCategories({super.key});
  @override
  State<ExpenseCategories> createState() => _ExpenseCategoriesState();
}

class _ExpenseCategoriesState extends State<ExpenseCategories> {
  final add = TextEditingController();
  List<Map<String, dynamic>>? list;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    add.dispose();
    super.dispose();
  }

  Future<void> _load() => _do(() async {
        final r = rows(await db.from('employee_expense_categories').select('id, name, is_active, sort_order').order('sort_order').order('name'));
        safeSet(() => list = r);
      }, load: false);

  Future<void> _do(Future<void> Function() f, {String? ok, bool load = true}) async {
    try {
      await f();
      if (ok != null) toast(ok);
      if (load) await _load();
    } catch (e) {
      toastError(e);
    }
  }

  Future<void> _add() async {
    final n = add.text.trim();
    if (n.isEmpty) return toast('Enter a name', error: true);
    final next = (list ?? const []).fold<num>(0, (m, r) => toNum(r['sort_order']) > m ? toNum(r['sort_order']) : m).toInt() + 10;
    await _do(() async {
      await db.from('employee_expense_categories').insert({'name': n, 'sort_order': next});
      add.clear();
    }, ok: 'Category added');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: SheetBar(title: Text(tr('Expense Categories'))),
        body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 20), children: [
          Text(tr('Manage categories employees can pick when submitting expenses. Disable to hide from the picker.'),
              style: TextStyle(fontSize: 12, color: AppColors.muted)),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
                child: TextField(
                    key: const Key('ec-name'), controller: add, onSubmitted: (_) => _add(), decoration: InputDecoration(hintText: tr('New category name')))),
            const SizedBox(width: 8),
            FilledButton.icon(key: const Key('ec-add'), onPressed: _add, icon: const Icon(Lucide.plus, size: 16), label: Text(tr('Add'))),
          ]),
          const SizedBox(height: 12),
          if (list == null) const Loading(),
          if (list != null && list!.isEmpty) EmptyState('No categories yet.'),
          for (final r in list ?? const <Map<String, dynamic>>[])
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
              decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
              child: Row(children: [
                Expanded(
                    child: Text('${r['name']}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: r['is_active'] == true ? null : AppColors.muted,
                            decoration: r['is_active'] == true ? null : TextDecoration.lineThrough))),
                Text(tr(r['is_active'] == true ? 'Active' : 'Off'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                SizedBox(
                  height: 36,
                  child: Transform.scale(
                      scale: .75,
                      child: Switch(
                          value: r['is_active'] == true,
                          onChanged: (v) => _do(() => mustChange(db.from('employee_expense_categories').update({'is_active': v}).eq('id', r['id']))))),
                ),
                SquareAct(Lucide.pencil, () async {
                  final n = await promptText(context, 'Rename', initial: '${r['name']}');
                  if (n != null) await _do(() => mustChange(db.from('employee_expense_categories').update({'name': n}).eq('id', r['id'])), ok: 'Renamed');
                }),
                SquareAct(Lucide.trash2, () async {
                  if (await confirm(context, 'Delete "${r['name']}"?', danger: true, ok: 'Delete')) {
                    await _do(() => mustChange(db.from('employee_expense_categories').delete().eq('id', r['id'])), ok: 'Deleted');
                  }
                }, color: AppColors.danger),
              ]),
            ),
        ]),
      );
}
