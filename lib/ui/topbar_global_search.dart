part of 'topbar.dart';

class GlobalSearch extends StatefulWidget {
  final List<({String route, String label, IconData icon})> pages;
  final void Function(String route) onGo;
  const GlobalSearch({super.key, required this.pages, required this.onGo});

  static Future<void> open(BuildContext context, List<({String route, String label, IconData icon})> pages, void Function(String) onGo) =>
      Navigator.of(context).push(MaterialPageRoute(fullscreenDialog: true, builder: (_) => GlobalSearch(pages: pages, onGo: onGo)));

  @override
  State<GlobalSearch> createState() => _GlobalSearchState();
}

class _GlobalSearchState extends State<GlobalSearch> {
  final _q = TextEditingController();
  Timer? _debounce;
  bool loading = false;
  List<SearchHit> hits = [];
  int _seq = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  void _changed(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => _run(v.trim()));
  }

  Future<List<SearchHit>> _safe(Future<List<SearchHit>> Function() f) async {
    try {
      return await f();
    } catch (_) {
      return [];
    }
  }

  Future<void> _run(String q) async {
    final seq = ++_seq;
    if (q.length < 2) {
      setState(() {
        hits = [];
        loading = false;
      });
      return;
    }
    setState(() => loading = true);
    final a = AppSession.instance.access!;
    final like = '%${searchTerm(q)}%';
    final n = num.tryParse(q.replaceAll(',', ''));
    final pages = [
      for (final p in widget.pages)
        if (tr(p.label).toLowerCase().contains(q.toLowerCase()) || p.label.toLowerCase().contains(q.toLowerCase()))
          SearchHit(tr(p.label), tr('Page'), p.route, p.icon),
    ];
    final tasks = <Future<List<SearchHit>>>[
      if (a.hasPage('store-admin'))
        _safe(() async => [
              for (final r in rows(await db
                  .from('pos_customers')
                  .select('id,name,phone')
                  .eq('is_deleted', false)
                  .or('name.ilike.$like,name_ar.ilike.$like,phone.ilike.$like,alias.ilike.$like')
                  .order('name')
                  .limit(8)))
                SearchHit(
                    '${r['name']}', [tr('Customer'), r['phone']].where((x) => x != null && '$x'.isNotEmpty).join(' · '), 'store-admin:customers', Lucide.user,
                    open: (c) async {
                  final sd = await salesDeliveryPerms();
                  if (c.mounted) await openCustomer(c, r, sd);
                }),
            ]),
      if (a.hasPage('store-admin'))
        _safe(() async => [
              for (final r in rows(await db
                  .from('shop_products')
                  .select('id,name,item_code,price,stock')
                  .eq('is_deleted', false)
                  .neq('is_active', false)
                  .or('name.ilike.$like,name_bn.ilike.$like,name_ar.ilike.$like,item_code.ilike.$like,barcode.ilike.$like,search_keywords.ilike.$like')
                  .order('name')
                  .limit(8)))
                SearchHit('${r['name']}', [tr('Product'), r['item_code'], '${tr('Stock')} ${num2(r['stock'])}'].where((x) => x != null).join(' · '), 'products',
                    Lucide.package,
                    amount: toNum(r['price']), before: () => ProductsScreen.openSearch = '${r['item_code'] ?? r['name']}'),
            ]),
      if (a.hasPage('employees'))
        _safe(() async => [
              for (final r in rows(await db.from('employees').select('id,name,shop_name').eq('is_deleted', false).ilike('name', like).order('name').limit(8)))
                SearchHit('${r['name']}', [tr('Employee'), r['shop_name']].where((x) => x != null).join(' · '), 'employees', Lucide.idCard,
                    open: (c) => openPage(c, '${r['name']}', (_) => EmployeeProfile(employeeId: '${r['id']}'))),
            ]),
      if (a.hasPage('shop'))
        _safe(() async {
          var qb = db
              .from('shop_entries')
              .select('id,entry_type,notes,txn_date,cash_sale,pos_sale,bank_sale,credit_sale,purchase_amount,withdraw_amount,expense_amount,shops(name)')
              .eq('is_deleted', false);
          final cols = ['cash_sale', 'pos_sale', 'bank_sale', 'credit_sale', 'purchase_amount', 'withdraw_amount', 'expense_amount'];
          final r = await (n != null ? qb.or(cols.map((c) => '$c.eq.$n').join(',')) : qb.ilike('notes', like)).order('txn_date', ascending: false).limit(10);
          return [
            for (final e in rows(r))
              SearchHit('${(e['shops'] as Map?)?['name'] ?? tr('Shop')} · ${tr('${e['entry_type'] ?? 'entry'}')}',
                  '${fmtDate(e['txn_date'])}${'${e['notes'] ?? ''}'.isNotEmpty ? ' · ${e['notes']}' : ''}', 'shop', Lucide.store,
                  amount: cols.map((c) => toNum(e[c])).fold<num>(0, (s, v) => s + v),
                  date: '${e['txn_date']}',
                  before: () => ShopScreen.openEntry = '${e['id']}'),
          ];
        }),
      if (a.hasPage('company-transactions'))
        _safe(() async {
          final qb = db.from('company_transactions').select('id,txn_type,category,amount,txn_date,notes').eq('is_deleted', false);
          final r = await (n != null ? qb.eq('amount', n) : qb.or('notes.ilike.$like,category.ilike.$like')).order('txn_date', ascending: false).limit(8);
          return [
            for (final e in rows(r))
              SearchHit(tr(e['txn_type'] == 'income' ? 'Company Income' : 'Company Expense'), '${e['category'] ?? ''} · ${fmtDate(e['txn_date'])}',
                  'company-transactions', Lucide.building2,
                  amount: toNum(e['amount']), before: () => CompanyTransactionsScreen.openDay = '${e['txn_date']}'),
          ];
        }),
      if (a.hasPage('employees'))
        _safe(() async {
          final qb = db.from('employee_entries').select('id,employee_id,entry_type,amount,notes,created_at,employees(name)').eq('is_deleted', false);
          final r = await (n != null ? qb.eq('amount', n) : qb.ilike('notes', like)).order('created_at', ascending: false).limit(8);
          return [
            for (final e in rows(r))
              SearchHit('${(e['employees'] as Map?)?['name'] ?? tr('Employee')} · ${tr(e['entry_type'] == 'given' ? 'Money Given' : 'Money Received')}',
                  '${'${e['created_at']}'.substring(0, 10)}${'${e['notes'] ?? ''}'.isNotEmpty ? ' · ${e['notes']}' : ''}', 'employees', Lucide.users,
                  amount: toNum(e['amount']),
                  open: (c) =>
                      openPage(c, '${(e['employees'] as Map?)?['name'] ?? tr('Employee')}', (_) => EmployeeProfile(employeeId: '${e['employee_id']}'))),
          ];
        }),
    ];
    final res = (await Future.wait(tasks)).expand((e) => e).toList();
    if (!mounted || seq != _seq) return;
    setState(() {
      hits = [...pages, ...res];
      loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: TextField(
          key: const Key('global-search'),
          controller: _q,
          autofocus: true,
          decoration: InputDecoration(hintText: tr('Search anything...'), border: InputBorder.none, filled: false),
          onChanged: _changed,
          onSubmitted: (v) => _run(v.trim()),
        ),
        actions: [
          if (_q.text.isNotEmpty)
            IconButton(
                tooltip: tr('Close'),
                icon: const Icon(Lucide.x),
                onPressed: () {
                  _q.clear();
                  _run('');
                })
        ],
      ),
      body: loading
          ? const Loading()
          : hits.isEmpty
              ? EmptyState(_q.text.trim().length < 2 ? 'Type a name, amount, note, product or page.' : 'No results', icon: Lucide.search)
              : ListView.separated(
                  itemCount: hits.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final h = hits[i];
                    return ListTile(
                      leading: Icon(h.icon, color: AppColors.primary),
                      title: Text(h.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(h.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
                      trailing: h.amount == null ? const Icon(Lucide.chevronRight) : Text(sar(h.amount), style: const TextStyle(fontWeight: FontWeight.w700)),
                      onTap: () {
                        final page = Navigator.of(context, rootNavigator: true).context; // this search is gone by then
                        Navigator.pop(context);
                        h.before?.call();
                        widget.onGo(h.route);
                        h.open?.call(page);
                      },
                    );
                  },
                ),
    );
  }
}

class _BellButton extends StatelessWidget {
  final int unread;
  final VoidCallback onTap;
  const _BellButton({super.key, required this.unread, required this.onTap});
  @override
  Widget build(BuildContext context) => Tooltip(
        message: tr('Notifications'),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: SizedBox(
            width: 38,
            height: 41,
            child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
              Icon(Lucide.bell, size: 21, color: AppColors.foreground),
              if (unread > 0)
                Positioned(
                  right: 3,
                  top: 4,
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 18),
                    height: 18,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    alignment: Alignment.center,
                    decoration:
                        BoxDecoration(color: AppColors.danger, borderRadius: BorderRadius.circular(8), border: Border.all(color: AppColors.card, width: 1.5)),
                    child: Text(unread > 99 ? '99+' : '$unread', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
                  ),
                ),
            ]),
          ),
        ),
      );
}
