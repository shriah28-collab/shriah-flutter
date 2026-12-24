part of 'wholesale_screen.dart';

class _RecentEntriesState extends State<RecentEntries> {
  final items = <Map<String, dynamic>>[];
  String? cursor;
  bool loading = false, done = false;

  @override
  void initState() {
    super.initState();
    _more();
  }

  Future<void> _more() async {
    if (loading || done) return;
    setState(() => loading = true);
    try {
      dynamic q(String t, String cols) {
        var x = db.from(t).select(cols);
        if (t != 'pos_payments') x = x.eq('is_deleted', false);
        // The same second again, minus what is already shown: entries saved together are never skipped.
        if (cursor != null) x = x.lte('created_at', cursor!);
        return x.order('created_at', ascending: false).order('id').limit(10 + items.where((e) => '${e['at']}' == cursor).length);
      }

      final r = await Future.wait<dynamic>([
        q('shop_sales', 'id,invoice_number,total,created_at,customer_name'),
        q('shop_purchases', 'id,invoice_number,total,created_at,supplier_name'),
        q('pos_payments', 'id,amount,created_at,kind,method,notes,customer:pos_customers(name)'),
      ]);
      final merged = [
        if (filter == 'all' || filter == 'sale')
          for (final s in rows(r[0]))
            {
              'kind': 'sale',
              'id': s['id'],
              'title': s['customer_name'] ?? tr('Walk-in'),
              'sub': '${tr('Invoice')} #${s['invoice_number']}',
              'amount': s['total'],
              'at': s['created_at']
            },
        if (filter == 'all' || filter == 'purchase')
          for (final s in rows(r[1]))
            {
              'kind': 'purchase',
              'id': s['id'],
              'title': s['supplier_name'] ?? tr('Supplier'),
              'sub': '${tr('Invoice')} #${s['invoice_number']}',
              'amount': s['total'],
              'at': s['created_at']
            },
        if (filter == 'all' || filter == 'payment')
          for (final s in rows(r[2]))
            {
              'kind': 'payment',
              'meaning': paymentMeaning(s['kind'], s['method']),
              'id': s['id'],
              'title': (s['customer'] as Map?)?['name'] ?? tr('Customer'),
              'sub': s['notes'] ?? '',
              'amount': s['amount'],
              'at': s['created_at']
            },
      ]..sort((a, b) => '${b['at']}'.compareTo('${a['at']}'));
      final shown = {for (final e in items) '${e['kind']}|${e['id']}'};
      final page = merged.where((e) => !shown.contains('${e['kind']}|${e['id']}')).take(10).toList();
      items.addAll(page);
      if (page.isEmpty) {
        done = true;
      } else {
        cursor = '${page.last['at']}';
      }
    } catch (e) {
      toastError(e);
    }
    if (mounted) setState(() => loading = false);
  }

  String filter = 'all';

  void _setFilter(String f) {
    setState(() {
      filter = f;
      items.clear();
      cursor = null;
      done = false;
    });
    _more();
  }

  @override
  Widget build(BuildContext context) {
    final shown = items.where((e) => filter == 'all' || (filter == 'payment' ? !['sale', 'purchase'].contains(e['kind']) : e['kind'] == filter)).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(2, 6, 2, 8),
        child: Row(children: [
          Expanded(
              child: Text(tr('Recent entry').toUpperCase(),
                  style: TextStyle(fontSize: 12, letterSpacing: 1.4, fontWeight: FontWeight.w700, color: AppColors.muted))),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), border: Border.all(color: AppColors.border)),
            child: Text('${shown.length}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          ),
        ]),
      ),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final f in const [
            ['all', 'All'],
            ['sale', 'Sale'],
            ['purchase', 'Purchase'],
            ['payment', 'Payment']
          ])
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: GestureDetector(
                onTap: () => _setFilter(f[0]),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                      gradient: filter == f[0] ? primaryGradient() : null,
                      color: filter == f[0] ? null : AppColors.soft,
                      borderRadius: BorderRadius.circular(99)),
                  child: Text(tr(f[1]), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: filter == f[0] ? Colors.white : AppColors.muted)),
                ),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 8),
      Panel(
        padding: const EdgeInsets.all(8),
        child: Column(children: [
          if (shown.isEmpty && !loading)
            Padding(
                padding: const EdgeInsets.symmetric(vertical: 28), child: Text(tr('No entries yet.'), style: TextStyle(color: AppColors.muted, fontSize: 13))),
          for (var i = 0; i < shown.length; i++) ...[
            if (i > 0) Divider(height: 1, color: AppColors.border.withValues(alpha: .4)),
            _row(shown[i]),
          ],
          if (loading) const Padding(padding: EdgeInsets.all(10), child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))),
          if (!loading && !done && shown.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: _more,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                      color: AppColors.soft.withValues(alpha: .3),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border.withValues(alpha: .6))),
                  child: Text(tr('Load more'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.muted)),
                ),
              ),
            ),
        ]),
      ),
    ]);
  }

  Widget _row(Map<String, dynamic> e) {
    final k = '${e['kind']}';
    final (IconData icon, Color fg, String label, String sign) = switch (k) {
      'sale' => (Lucide.shoppingBag, AppColors.success, 'Sale', '+'),
      'purchase' => (Lucide.truck, AppColors.warning, 'Purchase', '−'),
      _ => switch (e['meaning'] as ({String label, PayFlow flow})) {
          (label: final l, flow: PayFlow.moneyIn) => (Lucide.arrowDownLeft, AppColors.success, l, '+'),
          (label: final l, flow: PayFlow.moneyOut) => (Lucide.arrowUpRight, AppColors.danger, l, '−'),
          (label: final l, flow: PayFlow.noCash) => (Lucide.refreshCw, AppColors.muted, l, ''),
        },
    };
    final t = DateTime.tryParse('${e['at']}')?.toUtc().add(const Duration(hours: 3));
    final when = t == null ? '' : '${DateFormat('dd MMM').format(t)} ${DateFormat('HH:mm').format(t)}';
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () {
        if (k == 'sale') showSaleDetail(context, '${e['id']}');
        if (k == 'purchase') showPurchaseDetail(context, '${e['id']}');
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 9),
        child: Row(children: [
          Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(color: fg.withValues(alpha: .1), borderRadius: BorderRadius.circular(12)),
              child: Icon(icon, size: 16, color: fg)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text.rich(TextSpan(children: [
                TextSpan(text: tr(label).toUpperCase(), style: TextStyle(fontSize: 12, letterSpacing: .6, fontWeight: FontWeight.w600, color: AppColors.muted)),
                TextSpan(text: '  · $when', style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ])),
              Text('${e['title']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
              if ('${e['sub'] ?? ''}'.isNotEmpty)
                Text('${e['sub']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
            ]),
          ),
          Text('$sign ${sar(e['amount'])}',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: sign == '+' ? AppColors.success : AppColors.danger)),
          if (k == 'sale') ...[
            const SizedBox(width: 6),
            PopupMenuButton<String>(
              key: Key('wa-${e['id']}'),
              tooltip: tr('Share invoice on WhatsApp'),
              padding: EdgeInsets.zero,
              onSelected: (v) => sendSaleInvoiceToWhatsApp(context, '${e['id']}', v),
              itemBuilder: (_) => [
                menuItem('image', Lucide.image, 'Invoice as picture'),
                menuItem('pdf', Lucide.fileText, 'Invoice as PDF'),
              ],
              child: Container(
                  width: 28,
                  height: 28,
                  decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0x1A25D366)),
                  child: const Icon(Lucide.messageCircle, size: 14, color: Color(0xFF25D366))),
            ),
          ],
        ]),
      ),
    );
  }
}

// ---------------- Sales / Purchases list ----------------
class TxnList extends StatefulWidget {
  final String kind;
  final Future<void> Function() onNew;
  const TxnList({super.key, required this.kind, required this.onNew});
  @override
  State<TxnList> createState() => _TxnListState();
}

class _TxnListState extends State<TxnList> {
  final _k = GlobalKey<AsyncBodyState>();
  bool get sale => widget.kind == 'sale';
  String q = '', sub = 'completed';
  int cards = 0; // bump to reload the two total cards

  void _reload() {
    _k.currentState?.reload();
    safeSet(() => cards++);
  }

  Widget _buttons() {
    final style = FilledButton.styleFrom(
        minimumSize: const Size(0, 42),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        textStyle: TextStyle(fontFamily: UiPrefs.instance.font, fontSize: 13, fontWeight: FontWeight.w600));
    Widget one(Key key, IconData i, String t, VoidCallback f) => FilledButton(
          key: key,
          style: style,
          onPressed: f,
          child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [Icon(i, size: 16), const SizedBox(width: 6), Flexible(child: Text(tr(t), maxLines: 1, overflow: TextOverflow.ellipsis))]),
        );
    if (!sale)
      return Align(alignment: AlignmentDirectional.centerEnd, child: one(const Key('new-purchase'), Lucide.plus, 'New purchase', () => widget.onNew()));
    return Row(children: [
      Expanded(child: one(const Key('new-sale'), Lucide.plus, 'New Sale', () => widget.onNew())),
      const SizedBox(width: 8),
      Expanded(
        child: one(const Key('new-return'), Lucide.undo2, 'New Sales Return', () async {
          final sd = await salesDeliveryPerms();
          if (!sd.can('allow_sales_return')) return toast('Sales return is not allowed for your account', error: true);
          if (!mounted) return;
          if (await pushSheet<bool>(context, (_) => const SalesReturnWizard()) == true) _reload();
        }),
      ),
    ]);
  }

  Widget _header() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (sale) ...[
          _TotalSaleCard(key: ValueKey('total-$cards')),
          const SizedBox(height: 10),
          _ReturnsCard(key: ValueKey('returns-$cards')),
          const SizedBox(height: 10),
          SegmentTabs(items: const [
            ['completed', 'Completed Sales'],
            ['bin', 'Recycle Bin']
          ], value: sub, onChanged: (v) => setState(() => sub = v), keyPrefix: 'sale-sub-'),
          const SizedBox(height: 10),
        ],
        if (sub == 'completed') ...[
          _buttons(),
          const SizedBox(height: 10),
          TextField(
            decoration: InputDecoration(
                prefixIcon: const Icon(Lucide.search, size: 16), hintText: tr(sale ? 'Search invoice or customer' : 'Search invoice or supplier')),
            onChanged: (v) => setState(() => q = v.trim().toLowerCase()),
          ),
          const SizedBox(height: 10),
        ],
      ]);

  @override
  Widget build(BuildContext context) {
    const pad = EdgeInsets.fromLTRB(14, 10, 14, 90);
    if (sub == 'bin') {
      return ListView(padding: pad, children: [
        _header(),
        Panel(
            margin: EdgeInsets.zero,
            padding: const EdgeInsets.all(4),
            child: SizedBox(height: MediaQuery.sizeOf(context).height * .6, child: const RecycleBinScreen())),
      ]);
    }
    final table = sale ? 'shop_sales' : 'shop_purchases';
    return AsyncBody<List<Map<String, dynamic>>>(
      key: _k,
      load: () async => rows(await db.from(table).select().eq('is_deleted', false).order('created_at', ascending: false).limit(200)),
      builder: (context, data, reload) {
        final list =
            data.where((r) => q.isEmpty || '${r['invoice_number']} ${r['customer_name'] ?? r['supplier_name'] ?? ''}'.toLowerCase().contains(q)).toList();
        return ListView.builder(
          padding: pad,
          itemCount: list.isEmpty ? 2 : list.length + 1,
          itemBuilder: (c, i) => i == 0
              ? _header()
              : list.isEmpty
                  ? Panel(
                      padding: const EdgeInsets.all(36),
                      child: Text(tr(sale ? 'No sales yet.' : 'No purchases yet.'),
                          textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: AppColors.muted)))
                  : _row(i - 1, list[i - 1], table),
        );
      },
    );
  }

  Widget _row(int i, Map<String, dynamic> r, String table) {
    Widget act(IconData icon, Color c, String tip, VoidCallback f) => IconButton(
          tooltip: tr(tip),
          onPressed: f,
          icon: Icon(icon, size: 16, color: c),
          style: IconButton.styleFrom(
              minimumSize: const Size(36, 40), fixedSize: const Size(36, 40), padding: EdgeInsets.zero, tapTargetSize: MaterialTapTargetSize.shrinkWrap),
        );
    return Panel(
      key: Key('${widget.kind}-row-$i'),
      padding: const EdgeInsets.all(12),
      onTap: () async {
        if (sale ? await showSaleDetail(context, '${r['id']}') : await showPurchaseDetail(context, '${r['id']}')) _reload();
      },
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('#${r['invoice_number'] ?? ''}',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            Text('${r[sale ? 'customer_name' : 'supplier_name'] ?? ''}',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
            Text('${(r['items'] as List? ?? []).length} ${tr('items')} · ${fmtDateTime(r['created_at'])}',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
            offlineTagFor(r),
          ]),
        ),
        const SizedBox(width: 8),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('SAR ${toNum(r['total']).toStringAsFixed(2)}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Row(mainAxisSize: MainAxisSize.min, children: [
            if (sale) act(Lucide.messageCircle, AppColors.success, 'Share to WhatsApp', () => sendSaleInvoiceToWhatsApp(context, '${r['id']}', 'image')),
            if (AppSession.instance.access!.isAdmin) act(Lucide.trash2, const Color(0xFFF43F5E), 'Move to Recycle Bin', () => _delete(r, table)),
          ]),
        ]),
      ]),
    );
  }

  Future<void> _delete(Map<String, dynamic> r, String table) async {
    if (!await confirm(context, 'Delete this ${widget.kind}?',
        message: tr('Stock will be restored. You can recover it from Recycle Bin.'), danger: true, ok: 'Delete')) return;
    try {
      await softDelete(table, '${r['id']}');
      toast('Moved to Recycle Bin — stock restored');
      _reload();
    } catch (e) {
      showActionError(e);
    }
  }
}

/// WholesaleTotalSaleCard: sales total of a day, week (from Sunday), month or own range.
class _TotalSaleCard extends StatefulWidget {
  const _TotalSaleCard({super.key});
  @override
  State<_TotalSaleCard> createState() => _TotalSaleCardState();
}

class _TotalSaleCardState extends State<_TotalSaleCard> {
  static String mode = 'daily';
  String anchor = riyadhToday(), from = riyadhToday(), to = riyadhToday();
  double? total;
  int _run = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final run = ++_run;
    setState(() => total = null);
    final a = DateTime.parse('${anchor}T00:00:00Z');
    final (DateTime s, DateTime e) = switch (mode) {
      'weekly' => (a.subtract(Duration(days: a.weekday % 7)), a.add(Duration(days: 7 - a.weekday % 7))),
      'monthly' => (DateTime.utc(a.year, a.month), DateTime.utc(a.year, a.month + 1)),
      'custom' => (DateTime.parse('${from}T00:00:00Z'), DateTime.parse('${to}T00:00:00Z').add(const Duration(days: 1))),
      _ => (a, a.add(const Duration(days: 1))),
    };
    // Days start at midnight in Saudi Arabia.
    String at(DateTime d) => d.subtract(const Duration(hours: 3)).toIso8601String();
    try {
      final r = await fetchAllRows(
          () => db.from('shop_sales').select('id,total').eq('is_deleted', false).gte('created_at', at(s)).lt('created_at', at(e)).order('id'));
      if (run == _run) safeSet(() => total = r.fold<double>(0, (x, y) => x + toNum(y['total'])));
    } catch (e) {
      toastError(e);
    }
  }

  void _set(VoidCallback f) {
    f();
    _load();
  }

  @override
  Widget build(BuildContext context) => Panel(
        margin: EdgeInsets.zero,
        padding: const EdgeInsets.all(12),
        borderColor: const Color(0x3310B981),
        gradient: LinearGradient(
            begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.alphaBlend(const Color(0x1A10B981), AppColors.card), AppColors.card]),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr('Total Sale').toUpperCase(), style: TextStyle(fontSize: 12, letterSpacing: 1.4, fontWeight: FontWeight.w700, color: AppColors.muted)),
          const SizedBox(height: 2),
          Text(total == null ? '…' : sar(total),
              key: const Key('total-sale'), style: const TextStyle(fontSize: 24, height: 1.2, fontWeight: FontWeight.w700, color: AppColors.success)),
          const SizedBox(height: 10),
          Wrap(runSpacing: 4, children: [
            for (final m in const [
              ['daily', 'Daily'],
              ['weekly', 'Weekly'],
              ['monthly', 'Monthly'],
              ['custom', 'Custom']
            ])
              Padding(padding: const EdgeInsetsDirectional.only(end: 4), child: _SmallPill(m[1], mode == m[0], () => _set(() => mode = m[0]))),
          ]),
          const SizedBox(height: 8),
          if (mode == 'custom')
            Row(children: [
              Expanded(child: DateField(label: '', value: from, onChanged: (v) => _set(() => from = v))),
              const SizedBox(width: 8),
              Expanded(child: DateField(label: '', value: to, onChanged: (v) => _set(() => to = v))),
            ])
          else
            DateField(label: '', value: anchor, onChanged: (v) => _set(() => anchor = v)),
        ]),
      );
}

/// Small round choice: solid main colour when chosen, soft grey when not.
class _SmallPill extends StatelessWidget {
  final String text;
  final bool on;
  final VoidCallback onTap;
  const _SmallPill(this.text, this.on, this.onTap);
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(color: on ? AppColors.primary : AppColors.soft, borderRadius: BorderRadius.circular(99)),
          child: Text(tr(text), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: on ? Colors.white : AppColors.muted)),
        ),
      );
}

/// WholesaleReturnsMiniCard
class _ReturnsCard extends StatefulWidget {
  const _ReturnsCard({super.key});
  @override
  State<_ReturnsCard> createState() => _ReturnsCardState();
}

class _ReturnsCardState extends State<_ReturnsCard> {
  List<double> v = const [0, 0, 0];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await fetchAllRows(() => db.from('sales_returns').select('id,created_at,return_value').order('id'), complete: true);
      final t = riyadhToday();
      final out = [0.0, 0.0, 0.0];
      for (final x in r) {
        final d = parseTs(x['created_at']), n = toNum(x['return_value']).toDouble();
        if (d == null) continue;
        if (ymd(d) == t) out[0] += n;
        if (ymd(d).substring(0, 7) == t.substring(0, 7)) out[1] += n;
        out[2] += n;
      }
      safeSet(() => v = out);
    } catch (e, st) {
      logError('wholesale returns card', e, st);
    }
  }

  @override
  Widget build(BuildContext context) {
    const tone = AppColors.warning;
    return Panel(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.all(12),
      borderColor: const Color(0x55F59E0B),
      gradient: LinearGradient(
          begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.alphaBlend(const Color(0x14F59E0B), AppColors.card), AppColors.card]),
      onTap: () => openPage(context, 'Sales Return', (_) => const SalesReturnScreen()),
      child: Column(children: [
        Row(children: [
          Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(color: const Color(0x26F59E0B), borderRadius: BorderRadius.circular(8)),
              child: const Icon(Lucide.undo2, size: 16, color: tone)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const SmallCaps('Sales Returns', color: tone),
              Text(tr('Tap to view full history'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
            ]),
          ),
          Icon(Lucide.chevronRight, size: 16, color: AppColors.muted),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          for (final (i, l) in const ['Today', 'This Month', 'Total'].indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 6),
                decoration: BoxDecoration(color: AppColors.background.withValues(alpha: .7), borderRadius: BorderRadius.circular(8)),
                child: Column(children: [
                  Text(tr(l).toUpperCase(), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.muted)),
                  Text(sar(v[i]), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: tone)),
                ]),
              ),
            ),
          ],
        ]),
      ]),
    );
  }
}
