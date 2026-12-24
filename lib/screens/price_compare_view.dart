part of 'price_compare_screen.dart';

class _PriceCompareScreenState extends State<PriceCompareScreen> {
  final a = AppSession.instance.access!;
  SdPerms? sd;
  EntryRules? rules;
  Map<String, dynamic>? product;
  String query = '';
  int reload = 0;

  /// Last loaded product list, kept on screen while the list reloads (no "No price records" flash).
  List<dynamic>? _lastLanding;
  bool historical = false;
  int limit = 200;
  final Set<String> _past = {}; // company rows with 'earlier purchases' open
  final search = TextEditingController();
  Timer? _typing;
  Map<String, String> people = {};
  String heard = ''; // what the last voice search heard
  String _answered = ''; // the search whose "right result?" bar was answered or closed
  bool listening = false;
  final scans = ScanSession(); // Multi Scan keeps its list until it is cleared

  @override
  void initState() {
    super.initState();
    CompanyDirectory.instance.load();
    Future.wait<dynamic>([salesDeliveryPerms(), myEntryRules()]).then((r) => safeSet(() {
          sd = r[0] as SdPerms;
          rules = r[1] as EntryRules;
        }));
    profileNames().then((m) => safeSet(() => people = m), onError: (Object e, StackTrace st) => logError('pc people', e, st));
  }

  @override
  void dispose() {
    _typing?.cancel();
    search.dispose();
    super.dispose();
  }

  void _search(String v) {
    _typing?.cancel();
    _typing = Timer(
        const Duration(milliseconds: 350),
        () => safeSet(() {
              query = v.trim();
              limit = 200;
            }));
  }

  bool _rule(String k) => rules != null && (rules!.admin || rules!.module('price_compare')[k] != false);
  bool get canCreate => a.can('price_compare.create') && _rule('can_add');
  bool get canEdit => a.can('price_compare.edit') && _rule('can_edit');
  bool get canDel => a.can('price_compare.delete') && _rule('can_delete');

  void _reload() {
    PcSearch.instance.reset();
    setState(() => reload++);
  }

  void _open(Map<String, dynamic>? p) => setState(() {
        product = p;
        historical = false;
        _past.clear();
      });

  @override
  Widget build(BuildContext context) {
    if (sd == null) return const Loading();
    if (!sd!.can('view_purchase_rate')) {
      return EmptyState('Price Compare shows purchase rates, so it is not available for your account.', icon: Lucide.lock);
    }
    return AnimatedBuilder(
      animation: Listenable.merge([CompanyDirectory.instance, localNamesVersion]),
      // Phone Back while a product is open: go back to the product list, not to the previous page.
      builder: (context, _) => PopScope(
        canPop: product == null,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && product != null) _open(null);
        },
        child: product == null ? _landing() : _detail(),
      ),
    );
  }

  Widget _userTag(dynamic id, {dynamic name}) {
    final label = '${name ?? ''}'.isNotEmpty ? '$name' : (people['${id ?? ''}'] ?? '');
    if (label.isEmpty) return const SizedBox.shrink();
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(Lucide.user, size: 12, color: AppColors.muted),
      const SizedBox(width: 3),
      Flexible(
          child:
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.muted))),
    ]);
  }

  Future<void> _addCompany() async {
    if (await supplierForm(context, needsReason: false)) CompanyDirectory.instance.load(force: true);
  }

  Widget _menu(Map<String, dynamic>? p,
      {List<Map<String, dynamic>> recs = const [], Future<void> Function()? pdf, Future<void> Function()? xlsx, VoidCallback? wa}) {
    final has = p != null && recs.isNotEmpty && (rules?.canExport ?? true);
    return PopupMenuButton<String>(
      key: const Key('pc-menu'),
      icon: const Icon(Lucide.ellipsisVertical),
      onSelected: (k) async {
        switch (k) {
          case 'pdf':
            await pdf?.call().catchError((Object e) => toastError(e));
          case 'xlsx':
            await xlsx?.call().catchError((Object e) => toastError(e));
          case 'wa':
            wa?.call();
          case 'edit':
            await _editProduct(p!);
          case 'del':
            await _deleteProduct(p!);
          case 'import':
            final imported = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const PriceCompareImportScreen()));
            if (imported == true) _reload();
          case 'multi':
            await _multiScan();
          case 'rules':
            await pushSheet<void>(context, (_) => const InvoiceRulesScreen());
          case 'clean':
            await _cleanOldPhotos();
          case 'match':
            final changed = await pushSheet<bool>(context, (_) => const MatchRulesScreen());
            if (changed == true) _reload();
          case 'company':
            await _addCompany();
          case 'refresh':
            _reload();
        }
      },
      itemBuilder: (_) => [
        if (p != null) menuItem('pdf', Lucide.fileText, 'Export PDF', enabled: has),
        if (p != null) menuItem('xlsx', Lucide.fileSpreadsheet, 'Export Excel', enabled: has),
        if (p != null) menuItem('wa', Lucide.share2, 'Share on WhatsApp', enabled: has),
        if (p != null && canEdit) menuItem('edit', Lucide.pencil, 'Edit Full Product'),
        if (p != null && canDel) menuItem('del', Lucide.trash2, 'Delete Product', danger: true),
        if (canCreate) menuItem('import', Lucide.receipt, 'Import from Invoice'),
        if (p == null) menuItem('multi', Lucide.scanLine, 'Multi Scan'),
        if (p == null && a.isAdmin) menuItem('rules', Lucide.bookOpen, 'Invoice Rules'),
        if (p == null && a.isAdmin) menuItem('match', Lucide.slidersHorizontal, 'Matching Rules'),
        if (p == null && a.isAdmin && canEdit) menuItem('clean', Lucide.wandSparkles, 'Clean old product photos'),
        menuItem('company', Lucide.building2, 'Add Company'),
        menuItem('refresh', Lucide.refreshCw, 'Refresh'),
      ],
    );
  }

  /// White background for photos uploaded before cleaning existed. The old files stay in storage.
  Future<void> _cleanOldPhotos() async {
    try {
      final all = await fetchAllRows(() => db.from('price_compare_products').select('id,image_url').not('image_url', 'is', null).order('id'));
      final todo = all.where((p) {
        final u = '${p['image_url']}';
        return u.contains('/$productImagesBucket/') && !RegExp(r'/(clean|web|rot)-[^/]*$').hasMatch(u) && !u.toLowerCase().contains('.pdf');
      }).toList();
      if (todo.isEmpty) return toast('All product photos are already clean');
      if (!mounted ||
          !await confirm(context, 'Remove the background of the product photos?',
              message: '${todo.length} ${tr('photo(s). The old photos are kept in storage.')}', ok: 'Start')) {
        return;
      }
      var ok = 0;
      for (final (i, p) in todo.indexed) {
        if (!mounted) return;
        final url = '${p['image_url']}', clean = await cleanProductPhoto(url, quiet: true);
        if (clean != url) {
          await db.from('price_compare_products').update({'image_url': clean}).eq('id', p['id']);
          ok++;
        }
        if ((i + 1) % 10 == 0) toast('${tr('Cleaning photos…')} ${i + 1} / ${todo.length}');
      }
      toast('${tr('Cleaned')}: $ok${ok < todo.length ? ' · ${todo.length - ok} ${tr('failed')}' : ''}');
      if (mounted) _reload();
    } catch (e) {
      toastError(e);
    }
  }

  Widget _thumb(dynamic url, double size, {double radius = 14, double icon = 20}) => ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Container(
          width: size,
          height: size,
          color: AppColors.soft,
          child: url != null && '$url'.isNotEmpty
              ? Image.network('$url', cacheWidth: 240, fit: BoxFit.cover, errorBuilder: (a, b, c) => Icon(Lucide.package, size: icon, color: AppColors.muted))
              : Icon(Lucide.package, size: icon, color: AppColors.muted),
        ),
      );

  // ---------------- landing ----------------
  Future<List<Map<String, dynamic>>> _products() async {
    if (query.isNotEmpty) return PcSearch.instance.search(query, limit: limit + 1);
    final out = <Map<String, dynamic>>[];
    while (out.length <= limit) {
      final size = min(1000, limit + 1 - out.length);
      final page = rows(
          await db.from('price_compare_products').select(pcProductCols).order('name', ascending: true).order('id').range(out.length, out.length + size - 1));
      out.addAll(page);
      if (page.length < size) break;
    }
    return out;
  }

  Future<Map<String, List<Map<String, dynamic>>>> _prices(List<String> ids) async {
    final by = <String, List<Map<String, dynamic>>>{};
    for (var i = 0; i < ids.length; i += 100) {
      final part = ids.sublist(i, min(i + 100, ids.length));
      for (final r in await fetchAllRows(() => db
          .from('price_compare_records')
          .select('id,created_at,product_id,purchase_price,price_unit,supplier_name,market_name,record_date')
          .inFilter('product_id', part)
          .order('id'))) {
        by.putIfAbsent('${r['product_id']}', () => []).add(r);
      }
    }
    return by;
  }

  Widget _landing() => Scaffold(
        backgroundColor: Colors.transparent,
        floatingActionButton: canCreate && MediaQuery.of(context).viewInsets.bottom == 0
            ? AddFab(key: const Key('pc-add-product'), label: 'Add Product', onPressed: () => _addProduct())
            : null,
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: Column(children: [
              Row(children: [
                _titleIcon(),
                const SizedBox(width: 10),
                Expanded(
                    child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child:
                            Text(tr('Product Prices'), style: TextStyle(fontFamily: UiPrefs.instance.displayFont, fontSize: 20, fontWeight: FontWeight.w800)))),
                const SizedBox(width: 6),
                const TutorialButton('price_compare'),
                _menu(null),
              ]),
              const SizedBox(height: 10),
              TextField(
                key: const Key('pc-search'),
                controller: search,
                textInputAction: TextInputAction.search,
                onChanged: (v) {
                  heard = '';
                  _search(v);
                },
                decoration: InputDecoration(
                  prefixIcon: const Icon(Lucide.search, size: 20),
                  hintText: tr(listening ? 'Listening… say the product name' : 'Search name, barcode, company…'),
                  suffixIcon: Row(mainAxisSize: MainAxisSize.min, children: [
                    ValueListenableBuilder(
                      valueListenable: search,
                      builder: (_, v, __) => v.text.isEmpty
                          ? const SizedBox.shrink()
                          : IconButton(
                              tooltip: tr('Clear search'),
                              icon: const Icon(Lucide.x, size: 20),
                              onPressed: () {
                                search.clear();
                                heard = '';
                                _search('');
                              },
                            ),
                    ),
                    MicButton(
                      key: const Key('pc-mic'),
                      onPartial: (t) => search.text = t,
                      onListening: (on) => safeSet(() => listening = on),
                      onHeard: _heard,
                    ),
                    Padding(
                      padding: const EdgeInsets.all(6),
                      child: Material(
                        color: AppColors.primary,
                        borderRadius: BorderRadius.circular(16),
                        child: InkWell(
                          key: const Key('pc-scan'),
                          borderRadius: BorderRadius.circular(16),
                          onTap: _scan,
                          onLongPress: _multiScan,
                          child: const SizedBox(width: 44, height: 40, child: Icon(Lucide.scanLine, size: 21, color: Colors.white)),
                        ),
                      ),
                    ),
                  ]),
                ),
              ),
            ]),
          ),
          Expanded(
            child: AsyncBody<List<dynamic>>(
              key: ValueKey('$query|$limit|$reload'),
              initialData: _lastLanding,
              load: () async {
                final products = await _products();
                final prices = await _prices([for (final p in products.take(limit)) '${p['id']}']);
                return _lastLanding = [products, prices];
              },
              builder: (context, d, _) {
                final all = d[0] as List<Map<String, dynamic>>;
                final prices = d[1] as Map<String, List<Map<String, dynamic>>>;
                final more = all.length > limit;
                final products = more ? all.sublist(0, limit) : all;
                if (products.isEmpty) return ListView(padding: const EdgeInsets.fromLTRB(12, 4, 12, 96), children: _noProducts());
                final cards = ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 96),
                  itemCount: products.length + (more ? 1 : 0),
                  itemBuilder: (_, i) => i == products.length
                      ? OutlinedButton(onPressed: () => setState(() => limit += 200), child: Text(tr('Load more products')))
                      : _productCard(products[i], prices['${products[i]['id']}'] ?? const []),
                );
                final ask = _askRight(products.first);
                return ask == null ? cards : Column(children: [ask, Expanded(child: cards)]);
              },
            ),
          ),
        ]),
      );

  Widget _titleIcon() => Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: .1), borderRadius: BorderRadius.circular(12)),
        child: Icon(Lucide.database, size: 20, color: AppColors.primary),
      );

  Future<void> _addProduct({String initial = ''}) async {
    final p = await _productForm(initial: initial);
    if (p == null || !mounted) return;
    if (p['_open'] is Map<String, dynamic>) {
      final old = p['_open'] as Map<String, dynamic>;
      _open(old);
      if (canEdit) await _editProduct(old);
      return;
    }
    _reload();
    _open(p);
  }

  /// Voice: a phrase learned before opens its product name; else the guess that finds something is searched.
  Future<void> _heard(List<String> list) async {
    var text = list.first;
    try {
      final index = await PcSearch.instance.index();
      final id = learnedProduct(list, await loadVoiceMemory());
      final known = id == null ? null : index.products.where((p) => '${p['id']}' == id).firstOrNull;
      text = known != null ? '${known['name']}' : list.firstWhere((h) => index.search(h, limit: 1).isNotEmpty, orElse: () => list.first);
    } catch (e, st) {
      logError('voice search', e, st);
    }
    if (!mounted) return;
    search.text = text;
    heard = list.first;
    _search(text);
  }

  /// "Heard … 👍 👎": teaches the search which product a phrase means.
  Widget? _askRight(Map<String, dynamic> first) {
    final term = heard.isNotEmpty ? heard : (query.length >= 3 && !RegExp(r'^\d{5,}$').hasMatch(query) ? query : '');
    if (term.isEmpty || _answered == '$term|${first['id']}') return null;
    void done() => setState(() {
          _answered = '$term|${first['id']}';
          heard = '';
        });
    Future<void> remember(Map<String, dynamic> p) async {
      try {
        await learnVoice(term, '${p['id']}');
        toast('${tr('Remembered')}: “$term” = ${p['name']}');
      } catch (e) {
        toastError(e);
      }
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      padding: const EdgeInsets.only(left: 12),
      decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(16)),
      child: Row(children: [
        Icon(heard.isNotEmpty ? Lucide.mic : Lucide.search, size: 15, color: AppColors.muted),
        const SizedBox(width: 6),
        Expanded(
            child: Text('${tr(heard.isNotEmpty ? 'Heard' : 'Top result right?')} “$term”',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: AppColors.muted))),
        IconButton(
          key: const Key('pc-right'),
          tooltip: tr('Right — remember this'),
          icon: const Text('👍', style: TextStyle(fontSize: 18)),
          onPressed: () {
            remember(first);
            done();
          },
        ),
        IconButton(
          key: const Key('pc-wrong'),
          tooltip: tr('Wrong — pick the right one'),
          icon: const Text('👎', style: TextStyle(fontSize: 18)),
          onPressed: () async {
            final p = await pickPcProduct(context);
            if (p == null || !mounted) return;
            remember(p);
            done();
            _open(p);
          },
        ),
        IconButton(tooltip: tr('Close'), icon: const Icon(Lucide.x, size: 17), onPressed: done),
      ]),
    );
  }

  Future<void> _multiScan() async {
    final c =
        await Navigator.of(context).push<ScanChoice>(MaterialPageRoute(builder: (_) => MultiScanScreen(session: scans, canAdd: canCreate, prices: _prices)));
    if (c == null || !mounted) return;
    if (c.open != null) return _open(c.open);
    await _addProduct(initial: c.add!);
  }

  Future<void> _scan() async {
    final code = await scanBarcode(context);
    if (code == null) return;
    try {
      final hit = rows(await db.from('price_compare_products').select(pcProductCols).eq('barcode', code).limit(1));
      if (!mounted) return;
      if (hit.isNotEmpty) return _open(hit.first);
      search.text = code;
      _search(code);
      toast('No product matches this barcode', error: true);
    } catch (e) {
      toastError(e);
    }
  }

  List<Widget> _noProducts() => [
        if (canCreate && query.isNotEmpty)
          Panel(
            borderColor: AppColors.primary.withValues(alpha: .4),
            onTap: () => _addProduct(initial: query),
            child: Row(children: [
              Icon(Lucide.squarePlus, size: 36, color: AppColors.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr('Add to product list'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                  Text('“$query”', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                ]),
              ),
            ]),
          ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(24), border: Border.all(color: AppColors.border, width: 2)),
          child: Column(children: [
            Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.primary.withValues(alpha: .1)),
                child: Icon(Lucide.package, size: 32, color: AppColors.primary)),
            const SizedBox(height: 12),
            Text(tr(query.isNotEmpty ? 'No products found.' : 'No products available.'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            const SizedBox(height: 4),
            Text(tr(query.isNotEmpty ? 'Try a different search or add this product using the + button.' : 'Tap the + button to add your first product.'),
                textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: AppColors.muted)),
          ]),
        ),
      ];

  /// Bangla app: the Arabic-sound reading (or the Bangla name) is the main title, the English name is under it.
  ({String main, String sub}) _title(Map p) {
    final name = '${p['name']}';
    if (I18n.instance.lang != 'bn') return (main: name, sub: '');
    final main = or(p['ar_reading'], or(localName(name), name));
    return (main: main, sub: main == name ? '' : name);
  }

  Widget _chip(String s, {Color? bg, Color? fg, double size = 10}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(color: bg ?? AppColors.soft, borderRadius: BorderRadius.circular(8)),
        child: Text(s, maxLines: 1, style: TextStyle(fontSize: size, fontWeight: FontWeight.w700, color: fg ?? AppColors.muted)),
      );

  Widget _pcsChip(int? pcs, {double size = 10}) =>
      pcs == null ? _chip(tr('set pcs/ctn'), bg: const Color(0x26F59E0B), fg: AppColors.warning, size: size) : _chip('📦 $pcs ${tr('pcs/ctn')}', size: size);

  Widget _otherChip(String unit, double v, {double size = 10}) =>
      _chip('${unit.toUpperCase()} ${v.toStringAsFixed(2)}', bg: const Color(0x26F97316), fg: _orange, size: size);

  Widget _productCard(Map<String, dynamic> p, List<Map<String, dynamic>> raw) {
    final pcs = pcsOf(p), low = lowestOf(raw, pcs), t = _title(p);
    final other = low == null ? null : (low.unit == 'ctn' ? 'pc' : 'ctn');
    final otherV = low == null ? null : convPrice(low.lowest, low.unit, pcs, other!);
    final small = TextStyle(fontSize: 12, color: AppColors.muted);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: AppColors.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: AppColors.border)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: Key('pc-${p['id']}'),
          onTap: () => _open(p),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(children: [
              GestureDetector(onTap: '${p['image_url'] ?? ''}'.isEmpty ? null : () => _quickView(p, raw), child: _thumb(p['image_url'], 44, radius: 11)),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text.rich(
                      TextSpan(children: [
                        TextSpan(text: packName(t.main, pcs)),
                        if (packMismatch('${p['name']}', pcs)) const TextSpan(text: ' ⚠', style: TextStyle(color: AppColors.warning)),
                      ]),
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, height: 1.2)),
                  if (t.sub.isNotEmpty) Text(t.sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  const SizedBox(height: 2),
                  Row(children: [
                    if (low != null) ...[
                      Icon(Lucide.store, size: 12, color: AppColors.muted),
                      const SizedBox(width: 3),
                      Flexible(
                          flex: 3,
                          child: Text(CompanyDirectory.instance.label(low.company),
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: small.copyWith(fontWeight: FontWeight.w600, color: AppColors.foreground))),
                      Text(' · ${_shortDate(low.date)} · ', style: small),
                    ],
                    Flexible(flex: 2, child: _userTag(p['user_id'], name: p['created_by_name'])),
                  ]),
                  const SizedBox(height: 4),
                  Row(children: [
                    Expanded(child: Wrap(spacing: 4, runSpacing: 4, children: [_pcsChip(pcs), if (otherV != null) _otherChip(other!, otherV)])),
                    const SizedBox(width: 6),
                    low == null
                        ? Text(tr('No price records yet.'), style: small.copyWith(fontWeight: FontWeight.w600))
                        : Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: .1), borderRadius: BorderRadius.circular(12)),
                            child: _money(low.lowest, low.unit, 14),
                          ),
                  ]),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  /// "SAR 51.58/ctn"
  Widget _money(num v, String unit, double size) => Text.rich(TextSpan(children: [
        TextSpan(text: 'SAR ', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.primary)),
        TextSpan(text: v.toStringAsFixed(2), style: TextStyle(fontSize: size, fontWeight: FontWeight.w800)),
        TextSpan(text: '/${tr(unit)}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.muted)),
      ]));

  void _photo(String url) => showDialog<void>(
        context: context,
        builder: (d) => Dialog.fullscreen(
          backgroundColor: Colors.black,
          child: Stack(children: [
            Center(child: InteractiveViewer(child: Image.network(url))),
            Positioned(
                top: 8, right: 8, child: IconButton(tooltip: tr('Close'), color: Colors.white, icon: const Icon(Lucide.x), onPressed: () => Navigator.pop(d))),
          ]),
        ),
      );

  /// Tap a product photo in the list: photo, name and the three cheapest companies.
  void _quickView(Map<String, dynamic> p, List<Map<String, dynamic>> raw) {
    final pcs = pcsOf(p), viewed = perCarton(raw, pcs);
    final cos = [...companyView(viewed.where((r) => r['unit_off'] != true), historical: true), ...viewed.where((r) => r['unit_off'] == true)];
    showDialog<void>(
      context: context,
      builder: (c) => Dialog(
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            GestureDetector(
                onTap: () => _photo('${p['image_url']}'),
                child: Container(
                    color: Colors.white,
                    height: 208,
                    child: Image.network('${p['image_url']}',
                        cacheWidth: 900, fit: BoxFit.contain, errorBuilder: (a, b, c) => Icon(Lucide.package, size: 40, color: AppColors.muted)))),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(packName(_title(p).main, pcs), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, height: 1.2)),
                const SizedBox(height: 8),
                Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [_pcsChip(pcs, size: 12), if ('${p['barcode'] ?? ''}'.isNotEmpty) _chip('▥ ${p['barcode']}', size: 12)]),
                const SizedBox(height: 10),
                Text(tr('Lowest recorded price per company'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                const SizedBox(height: 6),
                if (cos.isEmpty) Text(tr('No price records yet.')),
                for (final (i, r) in cos.take(3).indexed)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(children: [
                      _rank(i + 1, i == 0 && r['unit_off'] != true, 24),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(CompanyDirectory.instance.label(companyOf(r)),
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                          Text(_shortDate(r['record_date']), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                        ]),
                      ),
                      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        _money(toNum(r['purchase_price']), r['unit_off'] == true ? 'pc' : 'ctn', 15),
                        if (r['unit_off'] != true && pcs != null)
                          Text('PC ${(toNum(r['purchase_price']) / pcs).toStringAsFixed(2)}',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _orange)),
                      ]),
                    ]),
                  ),
                const SizedBox(height: 10),
                FilledButton(
                  onPressed: () {
                    Navigator.pop(c);
                    _open(p);
                  },
                  child: Text(tr('Open details')),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _rank(int n, bool best, double size) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: best ? const Color(0x1A10B981) : AppColors.soft, borderRadius: BorderRadius.circular(size * .3)),
        child: Text('$n', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: best ? AppColors.success : AppColors.muted)),
      );

  // ---------------- detail ----------------
  Widget _detail() {
    final p = product!;
    final pcs = pcsOf(p);
    return Scaffold(
      backgroundColor: Colors.transparent,
      bottomNavigationBar: canCreate
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
                child: SaveButton.icon(
                  key: const Key('pc-add-record'),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                  onPressed: () async {
                    if (await _recordForm(null)) _reload();
                  },
                  icon: const Icon(Lucide.plus),
                  label: Text(tr('Add Another Company Price'), style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
            )
          : null,
      body: AsyncBody<List<Map<String, dynamic>>>(
        key: ValueKey('${p['id']}|$reload'),
        load: () => fetchAllRows(() => db.from('price_compare_records').select().eq('product_id', p['id']).order('record_date', ascending: false).order('id')),
        builder: (context, raw, _) {
          // Every price per carton; piece prices that cannot be converted are shown, but not compared.
          final viewed = perCarton(raw, pcs)..sort(newestFirst);
          final recs = viewed.where((r) => r['unit_off'] != true).toList(), off = viewed.where((r) => r['unit_off'] == true).toList();
          final sorted = recs;
          final prices = sorted.map((r) => toNum(r['purchase_price']).toDouble()).where((x) => x > 0).toList();
          final lowest = prices.isEmpty ? 0.0 : prices.reduce(min);
          final highest = prices.isEmpty ? 0.0 : prices.reduce(max);
          final saleCtn = p['sale_price'] == null ? null : convPrice(toNum(p['sale_price']), unitOf(p['sale_price_unit']), pcs, 'ctn');
          final currentSell = sorted.isNotEmpty && toNum(sorted.first['selling_price']) > 0 ? toNum(sorted.first['selling_price']) : (saleCtn ?? 0);
          final byPrice = [...recs]..sort(cheapestFirst);
          final companies = companyView(recs, historical: historical);
          final latest = sorted.isEmpty ? null : sorted.first;
          final lowestRow = byPrice.isEmpty ? null : byPrice.first;
          final highestRow = byPrice.isEmpty ? null : byPrice.last;
          final lastUpdated = raw.fold<String>('', (acc, r) => '${r['record_date']}'.compareTo(acc) > 0 ? '${r['record_date']}' : acc);
          final sup = <String, List<Map<String, dynamic>>>{};
          for (final r in recs) {
            sup.putIfAbsent(or(r['supplier_name'], or(r['market_name'], '—')), () => []).add(r);
          }
          final supRows = [
            for (final e in sup.entries)
              () {
                final s = [...e.value]..sort((x, y) => '${y['record_date']}'.compareTo('${x['record_date']}'));
                final ps = e.value.map((r) => toNum(r['purchase_price']).toDouble()).where((x) => x > 0).toList();
                return {
                  'supplier': e.key,
                  'last': toNum(s.first['purchase_price']),
                  'lowest': ps.isEmpty ? 0 : ps.reduce(min),
                  'highest': ps.isEmpty ? 0 : ps.reduce(max),
                  'average': ps.isEmpty ? 0 : ps.reduce((a, b) => a + b) / ps.length,
                  'count': e.value.length,
                  'lastDate': '${s.first['record_date']}',
                };
              }(),
          ]..sort((x, y) =>
              ((x['lowest'] as num) == 0 ? double.infinity : x['lowest'] as num).compareTo((y['lowest'] as num) == 0 ? double.infinity : y['lowest'] as num));
          final asc = [...sorted.reversed];
          final hist = [
            for (var i = 0; i < asc.length; i++)
              () {
                final prev = i == 0 ? toNum(asc[i]['purchase_price']) : toNum(asc[i - 1]['purchase_price']);
                final cur = toNum(asc[i]['purchase_price']);
                return {...asc[i], 'prev': prev, 'delta': cur - prev, 'deltaPct': prev == 0 ? 0 : (cur - prev) / prev * 100};
              }(),
          ].reversed.toList();
          final avg = prices.isEmpty ? 0.0 : prices.reduce((a, b) => a + b) / prices.length;
          final lastPurchase = sorted.length > 1 ? toNum(sorted[1]['purchase_price']) : toNum(latest?['purchase_price']);
          final safe = '${p['name']}'.replaceAll(RegExp(r'[^\w\-]+'), '_');
          final fileBase = 'price-compare-${safe.length > 40 ? safe.substring(0, 40) : safe}-${riyadhToday()}';
          Future<void> pdf() => sharePdf('$fileBase.pdf', [
                pdfHeader('Price Compare Report', subtitle: '${packName('${p['name']}', pcs)} · SAR per carton'),
                pdfSummary([
                  ['Current', 'SAR ${xMoney(latest?['purchase_price'])}'],
                  ['Last', 'SAR ${xMoney(lastPurchase)}'],
                  ['Lowest', 'SAR ${xMoney(lowest)}'],
                  ['Highest', 'SAR ${xMoney(highest)}'],
                  ['Avg', 'SAR ${xMoney(avg)}'],
                  ['Records', '${recs.length}'],
                  ['Current Sell', 'SAR ${xMoney(currentSell)}'],
                ]),
                pw.SizedBox(height: 10),
                ptext('Price Records', size: 12, bold: true),
                pdfTable([
                  'Date',
                  'Market',
                  'Company',
                  'Purchase',
                  'Sell',
                  'Offer',
                  'Δ'
                ], [
                  for (final r in hist)
                    [
                      '${r['record_date']}',
                      '${r['market_name'] ?? '—'}',
                      '${r['supplier_name'] ?? '—'}',
                      xMoney(r['purchase_price']),
                      r['selling_price'] == null ? '—' : xMoney(r['selling_price']),
                      r['offer_price'] == null ? '—' : xMoney(r['offer_price']),
                      xMoney(r['delta'])
                    ],
                ], right: {
                  3,
                  4,
                  5,
                  6
                }),
                pw.SizedBox(height: 10),
                ptext('Companies (sorted by lowest price)', size: 12, bold: true),
                pdfTable([
                  'Company',
                  'Last',
                  'Low',
                  'High',
                  'Avg',
                  'Records',
                  'Last Date'
                ], [
                  for (final x in supRows)
                    [
                      '${x['supplier']}',
                      xMoney(x['last']),
                      xMoney(x['lowest']),
                      xMoney(x['highest']),
                      xMoney(x['average']),
                      '${x['count']}',
                      '${x['lastDate']}'
                    ],
                ], right: {
                  1,
                  2,
                  3,
                  4,
                  5
                }),
              ]);
          Future<void> xlsx() => shareExcel('$fileBase.xlsx', {
                'History': [
                  ['Date', 'Market', 'Company', 'Purchase', 'Selling', 'Offer', 'Previous Purchase', 'Δ SAR', 'Δ %', 'Notes'],
                  for (final r in hist)
                    [
                      r['record_date'],
                      r['market_name'] ?? '—',
                      r['supplier_name'] ?? '—',
                      toNum(r['purchase_price']),
                      r['selling_price'] == null ? '' : toNum(r['selling_price']),
                      r['offer_price'] == null ? '' : toNum(r['offer_price']),
                      r['prev'],
                      r['delta'],
                      double.parse((r['deltaPct'] as num).toStringAsFixed(2)),
                      r['notes'] ?? ''
                    ],
                ],
                'Companies': [
                  ['Company', 'Last Price', 'Lowest Price', 'Highest Price', 'Average Price', 'Records', 'Last Date'],
                  for (final x in supRows)
                    [x['supplier'], x['last'], x['lowest'], x['highest'], double.parse((x['average'] as num).toStringAsFixed(2)), x['count'], x['lastDate']],
                ],
              });
          void wa() {
            String f(num v) => v.toStringAsFixed(2);
            final caption = [
              '*Price Compare — ${packName('${p['name']}', pcs)} (SAR/ctn)*',
              'Current: SAR ${f(toNum(latest?['purchase_price']))}  •  Last: SAR ${f(lastPurchase)}',
              'Low: SAR ${f(lowest)}  •  High: SAR ${f(highest)}  •  Avg: SAR ${f(avg)}',
              'Records: ${recs.length}',
            ].join('\n');
            shareCardImage(
              context,
              ShareCardData(
                title: 'Price Compare',
                subtitle: '${packName('${p['name']}', pcs)} · SAR/ctn',
                subtitleSecondary: localName('${p['name']}') != '${p['name']}' && localName('${p['name']}').isNotEmpty ? localName('${p['name']}') : null,
                amount: 'SAR ${f(lowest)}',
                amountLabel: 'Lowest price',
                date: lastUpdated.isNotEmpty ? '${tr('Updated')} ${_shortDate(lastUpdated)}' : tr('No price records yet.'),
                badge: '${recs.length} ${tr('records')}',
                caption: caption,
                rows: [
                  ShareRow(tr('Current'), 'SAR ${f(toNum(latest?['purchase_price']))}'),
                  ShareRow(tr('Last'), 'SAR ${f(lastPurchase)}'),
                  ShareRow(tr('Highest'), 'SAR ${f(highest)}'),
                  ShareRow(tr('Average'), 'SAR ${f(avg)}'),
                  for (final e in supRows.take(5).toList().asMap().entries)
                    ShareRow('${e.key + 1}. ${CompanyDirectory.instance.label('${e.value['supplier']}')}', 'SAR ${f(e.value['lowest'] as num)}'),
                ],
              ),
            );
          }

          final t = _title(p);
          return ListView(padding: const EdgeInsets.fromLTRB(12, 4, 12, 16), children: [
            Row(children: [
              IconButton(key: const Key('pc-back'), tooltip: tr('Back to products'), icon: const Icon(Lucide.arrowLeft), onPressed: () => _open(null)),
              Expanded(
                  child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(tr('Product Prices'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)))),
              const TutorialButton('price_compare'),
              _menu(p, recs: recs, pdf: pdf, xlsx: xlsx, wa: wa),
            ]),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(24), border: Border.all(color: AppColors.border)),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                GestureDetector(
                  onTap: p['image_url'] == null ? null : () => _photo('${p['image_url']}'),
                  child: _thumb(p['image_url'], 76, radius: 16, icon: 28),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(packName(t.main, pcs),
                        maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, height: 1.2)),
                    if (packMismatch('${p['name']}', pcs))
                      Text('⚠ ${tr('The name says another pack size')} ($pcs ${tr('pcs/ctn')})',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.warning)),
                    if (t.sub.isNotEmpty) Text(t.sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                    const SizedBox(height: 8),
                    Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: .1), borderRadius: BorderRadius.circular(8)),
                        child: Text.rich(TextSpan(style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.primary), children: [
                          TextSpan(text: '${tr('Sale')} '),
                          TextSpan(
                              text: currentSell > 0
                                  ? '${sar(currentSell)}/${tr('ctn')}'
                                  : (toNum(p['sale_price']) > 0 ? '${sar(p['sale_price'])}/${tr(unitOf(p['sale_price_unit']))}' : '—'),
                              style: const TextStyle(fontWeight: FontWeight.w800)),
                          if (currentSell > 0 && pcs != null)
                            TextSpan(
                                text: '  PC ${(currentSell / pcs).toStringAsFixed(2)}',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _orange)),
                        ])),
                      ),
                      _userTag(p['user_id'], name: p['created_by_name']),
                    ]),
                    const SizedBox(height: 6),
                    Row(children: [
                      Flexible(
                          child: Text(lastUpdated.isNotEmpty ? '${tr('Updated')} ${_shortDate(lastUpdated)}' : tr('No price records yet.'),
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted))),
                      if ('${p['barcode'] ?? ''}'.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Icon(Lucide.tag, size: 12, color: AppColors.muted),
                        const SizedBox(width: 3),
                        Flexible(
                            child:
                                Text('${p['barcode']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted))),
                      ],
                      const Spacer(),
                      if (canEdit)
                        InkWell(
                          key: const Key('pc-edit-full'),
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => _editProduct(p),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: .1), borderRadius: BorderRadius.circular(8)),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              Icon(Lucide.pencil, size: 13, color: AppColors.primary),
                              const SizedBox(width: 4),
                              Text(tr('Edit Full Product'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.primary)),
                            ]),
                          ),
                        ),
                    ]),
                  ]),
                ),
              ]),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: GestureDetector(
                onTap: pcs == null && canEdit ? () => _editProduct(p) : null,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                      color: pcs == null ? const Color(0x26F59E0B) : AppColors.primary.withValues(alpha: .1), borderRadius: BorderRadius.circular(12)),
                  child: Text(pcs == null ? tr('Set pcs / ctn') : '📦 $pcs ${tr('pcs/ctn')}',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pcs == null ? AppColors.warning : AppColors.primary)),
                ),
              ),
            ),
            if (off.isNotEmpty)
              Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(tr('Set pieces per carton to include per-piece prices in comparisons, exports and shares.'),
                      style: const TextStyle(fontSize: 13, color: AppColors.warning))),
            const SizedBox(height: 12),
            Container(
              decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(24), border: Border.all(color: AppColors.border)),
              child: IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _priceStat('Lowest', lowest, pcs,
                      lowestRow == null ? '—' : CompanyDirectory.instance.label(or(lowestRow['supplier_name'], or(lowestRow['market_name'], ''))),
                      icon: Lucide.arrowDown, color: AppColors.success),
                  VerticalDivider(width: 1, color: AppColors.border),
                  _priceStat('Latest', toNum(latest?['purchase_price']), pcs, latest == null ? '—' : _shortDate(latest['record_date'])),
                  VerticalDivider(width: 1, color: AppColors.border),
                  _priceStat('Highest', highest, pcs,
                      highestRow == null ? '—' : CompanyDirectory.instance.label(or(highestRow['supplier_name'], or(highestRow['market_name'], ''))),
                      icon: Lucide.arrowUp, color: AppColors.danger),
                ]),
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(16)),
              child: Row(children: [
                for (final m in const [(false, 'Latest Prices'), (true, 'Historical Lowest')])
                  Expanded(
                    child: GestureDetector(
                      key: Key(m.$1 ? 'pc-historical' : 'pc-latest'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => setState(() => historical = m.$1),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        alignment: Alignment.center,
                        decoration:
                            historical == m.$1 ? BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(12), boxShadow: softShadow()) : null,
                        child: Text(tr(m.$2),
                            maxLines: 1, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: historical == m.$1 ? null : AppColors.muted)),
                      ),
                    ),
                  ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(child: Text(tr('Companies'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700))),
                Text(tr(historical ? 'All-time low first' : 'Best current price first'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ]),
            ),
            if (viewed.isEmpty)
              Container(
                padding: const EdgeInsets.all(32),
                decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(24), border: Border.all(color: AppColors.border)),
                child: Column(children: [
                  Icon(Lucide.image, size: 32, color: AppColors.muted.withValues(alpha: .5)),
                  const SizedBox(height: 8),
                  Text(tr('No price records yet.'), style: TextStyle(fontSize: 13, color: AppColors.muted)),
                ]),
              )
            else
              Container(
                decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(24), border: Border.all(color: AppColors.border)),
                clipBehavior: Clip.antiAlias,
                child: Column(children: [
                  for (final (i, r) in [...companies, ...off].indexed) ...[
                    if (i > 0) Divider(height: 1, color: AppColors.border),
                    _companyRow(r, i + 1, companies.isEmpty ? 0 : toNum(companies.first['purchase_price']), pcs, raw),
                  ],
                ]),
              ),
          ]);
        },
      ),
    );
  }

  Widget _priceStat(String label, num value, int? pcs, String sub, {IconData? icon, Color? color}) => Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              if (icon != null) Icon(icon, size: 12, color: AppColors.muted),
              Flexible(
                  child: Text(tr(label),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.muted))),
            ]),
            const SizedBox(height: 4),
            Text(value != 0 ? value.toStringAsFixed(2) : '—',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: color)),
            const SizedBox(height: 2),
            if (value != 0 && pcs != null)
              Text('PC ${(value / pcs).toStringAsFixed(2)}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _orange)),
            Text(sub.isEmpty ? '—' : sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
          ]),
        ),
      );

  Widget _companyRow(Map<String, dynamic> r, int rank, num best, int? pcs, List<Map<String, dynamic>> raw) {
    final price = toNum(r['purchase_price']), entered = toNum(r['entered_price']);
    final off = r['unit_off'] == true, unit = '${r['price_unit']}';
    final isBest = !off && (rank == 1 || price == best);
    final piece = off ? null : convPrice(price, 'ctn', pcs, 'pc');
    final past = off ? const <Map<String, dynamic>>[] : (raw.where((x) => companyOf(x) == companyOf(r) && x['id'] != r['id']).toList()..sort(newestFirst));
    final open = _past.contains(companyOf(r));
    final editor = r['updated_by'] == null ? '' : (people['${r['updated_by']}'] ?? '');
    final img = '${r['image_url'] ?? ''}';
    final isPdf = RegExp(r'\.pdf($|\?)', caseSensitive: false).hasMatch(img);
    return Padding(
      key: Key('pc-rec-${r['id']}'),
      padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 32,
            height: 32,
            margin: const EdgeInsets.only(top: 2),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: isBest ? const Color(0x1A10B981) : AppColors.soft, borderRadius: BorderRadius.circular(12)),
            child: Text('$rank', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: isBest ? AppColors.success : AppColors.muted)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              CompanyName(or(r['supplier_name'], or(r['market_name'], ''))),
              _userTag(r['user_id']),
              const SizedBox(height: 4),
              Row(children: [
                Text(_shortDate(r['record_date']), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                if ('${r['invoice_no'] ?? ''}'.isNotEmpty)
                  Flexible(
                      child: Text(' · Inv ${r['invoice_no']}',
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
                offlineTagFor(r, padding: const EdgeInsets.only(left: 6)),
                if (editor.isNotEmpty) ...[
                  Container(
                      width: 3,
                      height: 3,
                      margin: const EdgeInsets.symmetric(horizontal: 6),
                      decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.muted.withValues(alpha: .5))),
                  const Icon(Lucide.pencil, size: 12, color: AppColors.warning),
                  const SizedBox(width: 3),
                  Flexible(
                      child: Text('$editor${r['updated_at'] != null ? ' · ${_riyadhClock(r['updated_at'])}' : ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.warning))),
                ],
              ]),
              if ('${r['notes'] ?? ''}'.isNotEmpty)
                Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('${r['notes']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted))),
              if (img.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: GestureDetector(
                    onTap: () => showSheet(context, (c) => Padding(padding: const EdgeInsets.all(12), child: MemoView(img))),
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(8), border: Border.all(color: AppColors.border)),
                      clipBehavior: Clip.antiAlias,
                      child: isPdf ? Icon(Lucide.file, size: 18, color: AppColors.muted) : MemoThumb(img),
                    ),
                  ),
                ),
            ]),
          ),
          const SizedBox(width: 8),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text.rich(TextSpan(children: [
              TextSpan(text: 'SAR ', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.muted)),
              TextSpan(text: price.toStringAsFixed(2), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              TextSpan(text: '/${tr(off ? unit : 'ctn')}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.muted)),
            ])),
            if (!off)
              Text('PC ${piece?.toStringAsFixed(2) ?? '—'}',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: piece == null ? AppColors.muted : _orange)),
            const SizedBox(height: 4),
            if (!off)
              isBest
                  ? Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(color: const Color(0x1A10B981), borderRadius: BorderRadius.circular(99)),
                      child: Text(tr('Best price'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.success)),
                    )
                  : Text('+${(price - best).toStringAsFixed(2)}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.danger)),
          ]),
          if (canEdit || canDel)
            PopupMenuButton<String>(
              icon: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(12)),
                child: const Icon(Lucide.ellipsisVertical, size: 22),
              ),
              padding: EdgeInsets.zero,
              onSelected: (k) async {
                if (k == 'edit' && await _recordForm(raw.firstWhere((x) => x['id'] == r['id']))) _reload();
                if (k == 'del') await _deleteRecord(r);
              },
              itemBuilder: (_) => [
                if (canEdit) menuItem('edit', Lucide.pencil, 'Edit'),
                if (canDel) menuItem('del', Lucide.trash2, 'Delete', danger: true),
              ],
            )
          else
            const SizedBox(width: 8),
        ]),
        Padding(
          padding: const EdgeInsets.only(left: 44),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(color: const Color(0x1A0EA5E9), borderRadius: BorderRadius.circular(8)),
            child: Text(
                '${tr(unit == 'pc' ? 'entered per piece' : 'entered per carton')}: ${entered.toStringAsFixed(2)}${off ? ' · ${tr('set pcs/ctn to compare')}' : ''}',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF0369A1))),
          ),
        ),
        if (past.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 44, right: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Align(
                alignment: Alignment.centerLeft,
                child: InkWell(
                  key: Key('pc-past-$rank'),
                  onTap: () => setState(() => open ? _past.remove(companyOf(r)) : _past.add(companyOf(r))),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text('${open ? '▴ ${tr('Hide earlier purchases')}' : '▾ ${tr('Show earlier purchases')}'} (${past.length})',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.primary)),
                  ),
                ),
              ),
              if (open)
                for (final h in past)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(children: [
                      Expanded(
                          child: Text('${_shortDate(h['record_date'])}${'${h['invoice_no'] ?? ''}'.isEmpty ? '' : ' · Inv ${h['invoice_no']}'}',
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted))),
                      Text('SAR ${toNum(h['purchase_price']).toStringAsFixed(2)}/${tr(unitOf(h['price_unit']))}',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                    ]),
                  ),
            ]),
          ),
      ]),
    );
  }

  Future<void> _deleteRecord(Map<String, dynamic> r) async {
    if (!await confirm(context, 'Delete this price record?', message: 'It goes to the Recycle Bin, an admin can bring it back.', danger: true, ok: 'Delete')) {
      return;
    }
    try {
      if (!mounted || !await requireDeleteReason(context, 'price_compare_records', '${r['id']}', 'price_compare')) return;
      await mustChange(db.from('price_compare_records').delete().eq('id', r['id']));
      toast('Record deleted');
      _reload();
    } catch (e) {
      showActionError(e);
    }
  }

  Future<void> _deleteProduct(Map<String, dynamic> p) async {
    if (!await confirm(context, 'Delete this product?',
        message: 'Its prices go too. An admin can bring everything back from the Recycle Bin.', danger: true, ok: 'Delete')) {
      return;
    }
    try {
      if (!mounted || !await requireDeleteReason(context, 'price_compare_products', '${p['id']}', 'price_compare')) return;
      await mustChange(db.from('price_compare_products').delete().eq('id', p['id']));
      toast('Product deleted');
      _dropFromLanding(p['id']);
      _open(null);
      _reload();
    } catch (e) {
      showActionError(e);
    }
  }

  Future<bool> _recordForm(Map<String, dynamic>? record) async => await pushSheet<bool>(context, (_) => _RecordForm(product!, record)) == true;

  Future<Map<String, dynamic>?> _productForm({Map<String, dynamic>? editing, String initial = ''}) =>
      pushSheet<Map<String, dynamic>>(context, (_) => _ProductForm(editing, canDelete: canDel, initial: initial));

  void _dropFromLanding(dynamic id) {
    final l = _lastLanding;
    if (l == null) return;
    _lastLanding = [(l[0] as List).where((x) => x['id'] != id).toList(), l[1]];
  }

  /// Edit Full Product: saved → show the product again; deleted → back to the list at once.
  Future<void> _editProduct(Map<String, dynamic> p) async {
    final np = await _productForm(editing: p);
    if (np == null) return;
    if (np['_deleted'] == true) {
      _dropFromLanding(p['id']);
      _open(null);
      _reload();
      return;
    }
    product = np;
    _reload();
  }
}
