part of 'products_screen.dart';

// ---------------- Categories ----------------
class CategoriesScreen extends StatefulWidget {
  const CategoriesScreen({super.key});
  @override
  State<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends State<CategoriesScreen> {
  final _k = GlobalKey<AsyncBodyState>();
  String q = '', inside = '', stock = 'all';
  String? open;
  bool busy = false;

  Future<(List<_Row>, List<_Row>)> _load() async {
    final r = await Future.wait<dynamic>([
      db.from('shop_categories').select().order('sort_order'),
      fetchAllRows(() => db
          .from('shop_products_safe')
          .select('id,name,name_bn,name_ar,item_code,barcode,stock,min_stock,price,purchase_price,category_id,category_ids')
          .eq('is_deleted', false)
          .order('name')
          .order('id')),
    ]);
    return (rows(r[0]), rows(r[1]));
  }

  Future<void> _run(Future<void> Function() job, [String? done]) async {
    if (busy) return;
    busy = true;
    try {
      await job();
      if (done != null) toast(done);
    } catch (e) {
      showActionError(e);
    }
    busy = false;
    await _k.currentState?.reload();
  }

  Future<void> _swap(List<Map> all, Map a, Map b) => _run(() async {
        final ids = [for (final c in all) '${c['id']}'], i = ids.indexOf('${a['id']}'), j = ids.indexOf('${b['id']}');
        ids[i] = '${b['id']}';
        ids[j] = '${a['id']}';
        await db.rpc('set_category_order', params: {'_ids': ids});
      });

  Future<void> _edit(_Row? c, int count) async {
    if (await showDialog<bool>(context: context, builder: (_) => _CategoryForm(c, count)) == true) _k.currentState?.reload();
  }

  Widget _search(String hint, ValueChanged<String> f) => TextField(
      key: ValueKey(hint),
      decoration: InputDecoration(prefixIcon: const Icon(Lucide.search, size: 16), hintText: tr(hint)),
      onChanged: (v) => setState(() => f(v.trim().toLowerCase())));

  Widget _btn(IconData i, VoidCallback? f, {Color? color, String? tip}) => IconButton(
        tooltip: tip == null ? null : tr(tip),
        onPressed: f,
        icon: Icon(i, size: 17, color: f == null ? null : color),
        style: IconButton.styleFrom(
            minimumSize: const Size(36, 40), fixedSize: const Size(36, 40), padding: EdgeInsets.zero, tapTargetSize: MaterialTapTargetSize.shrinkWrap),
      );

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: open == null,
        onPopInvokedWithResult: (done, _) {
          if (!done) setState(() => open = null);
        },
        child: AsyncBody<(List<_Row>, List<_Row>)>(
          key: _k,
          load: _load,
          builder: (context, d, reload) {
            final (cats, products) = d;
            final cat = cats.where((c) => '${c['id']}' == open).firstOrNull;
            return cat == null ? _list(cats, products) : _inside(cat, cats.length, products);
          },
        ),
      );

  Widget _list(List<_Row> cats, List<_Row> products) {
    final counts = <String, int>{};
    for (final p in products) {
      for (final id in {
        if (p['category_id'] != null) '${p['category_id']}',
        for (final x in (p['category_ids'] as List? ?? []))
          if (x != null) '$x'
      }) {
        counts[id] = (counts[id] ?? 0) + 1;
      }
    }
    final list = cats.where((c) => '${c['name']} ${c['name_bn'] ?? ''} ${c['name_ar'] ?? ''}'.toLowerCase().contains(q)).toList();
    return ListView(padding: const EdgeInsets.fromLTRB(14, 10, 14, 90), children: [
      Row(children: [
        Expanded(child: Text('${cats.length} ${tr('categories')}', style: TextStyle(fontSize: 12, color: AppColors.muted))),
        FilledButton.icon(
            key: const Key('cat-add'), onPressed: () => _edit(null, cats.length), icon: const Icon(Lucide.plus, size: 16), label: Text(tr('New category'))),
      ]),
      const SizedBox(height: 10),
      _search('Search categories…', (v) => q = v),
      Panel(
        margin: const EdgeInsets.only(top: 12),
        padding: EdgeInsets.zero,
        child: Column(children: [
          if (list.isEmpty)
            Padding(padding: const EdgeInsets.all(24), child: Text(tr('No categories.'), style: TextStyle(fontSize: 14, color: AppColors.muted))),
          for (final (i, c) in list.indexed) ...[
            if (i > 0) Divider(height: 1, color: AppColors.border),
            InkWell(
              key: Key('cat-row-$i'),
              onTap: () => setState(() {
                open = '${c['id']}';
                inside = '';
                stock = 'all';
              }),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 11, 6, 11),
                child: Row(children: [
                  '${c['icon'] ?? ''}'.startsWith('http')
                      ? _picture('${c['icon']}', 40)
                      : Container(
                          width: 40,
                          height: 40,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: .08), borderRadius: BorderRadius.circular(12)),
                          child: '${c['icon'] ?? ''}'.isEmpty
                              ? Icon(Lucide.tag, size: 16, color: AppColors.primary.withValues(alpha: .6))
                              : Text('${c['icon']}', maxLines: 1)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${c['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                      Text('${counts['${c['id']}'] ?? 0} ${tr('products')}${_active(c) ? '' : ' · ${tr('Hidden')}'}',
                          style: TextStyle(fontSize: 12, color: AppColors.muted)),
                    ]),
                  ),
                  _btn(Lucide.chevronUp, i == 0 || q.isNotEmpty ? null : () => _swap(list, c, list[i - 1]), tip: 'Move up'),
                  _btn(Lucide.chevronDown, i == list.length - 1 || q.isNotEmpty ? null : () => _swap(list, c, list[i + 1]), tip: 'Move down'),
                  _btn(Lucide.pencil, () => _edit(c, cats.length), tip: 'Edit'),
                  _btn(Lucide.trash2, () async {
                    if (!await confirm(context, '${tr('Delete')} "${c['name']}"?', ok: 'Delete', danger: true)) return;
                    await _run(() async => await mustChange(db.from('shop_categories').delete().eq('id', c['id'])), 'Deleted');
                  }, color: _rose, tip: 'Delete'),
                ]),
              ),
            ),
          ],
        ]),
      ),
    ]);
  }

  Widget _inside(_Row cat, int total, List<_Row> products) {
    final id = '${cat['id']}';
    final mine = products.where((p) => _inCategory(p, id)).toList(), counts = _stockCounts(mine);
    final list = mine.where((p) => (inside.isEmpty || _hits(p, inside)) && (stock == 'all' || _stockState(p) == stock)).toList();
    Set<String> idsOf(Map p) => {
          for (final x in (p['category_ids'] as List? ?? []))
            if (x != null) '$x',
          if (p['category_id'] != null) '${p['category_id']}'
        };
    return Stack(children: [
      ListView(padding: const EdgeInsets.fromLTRB(14, 6, 14, 100), children: [
        Row(children: [
          TextButton.icon(onPressed: () => setState(() => open = null), icon: const Icon(Lucide.chevronLeft, size: 16), label: Text(tr('Categories'))),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${cat['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              Text('${mine.length} ${tr('products')}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
            ]),
          ),
          _btn(Lucide.pencil, () => _edit(cat, total), tip: 'Edit'),
        ]),
        const SizedBox(height: 8),
        _search('Search products in this category…', (v) => inside = v),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            CountChip('All', mine.length, on: stock == 'all', onTap: () => setState(() => stock = 'all')),
            for (final e in _stockLabels.entries)
              CountChip(e.value.$1, counts[e.key]!, on: stock == e.key, tone: e.value.$2, onTap: () => setState(() => stock = e.key)),
          ]),
        ),
        Panel(
          margin: const EdgeInsets.only(top: 12),
          padding: EdgeInsets.zero,
          child: Column(children: [
            if (list.isEmpty)
              Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(tr(mine.isEmpty ? 'No products in this category yet. Tap + to add some.' : 'No products match.'),
                      textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: AppColors.muted))),
            for (final (i, p) in list.indexed) ...[
              if (i > 0) Divider(height: 1, color: AppColors.border),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 11, 6, 11),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${p['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                      Text.rich(TextSpan(style: TextStyle(fontSize: 12, color: AppColors.muted), children: [
                        TextSpan(text: '${tr('Stock')}: '),
                        TextSpan(text: _n(p['stock']), style: TextStyle(fontWeight: FontWeight.w700, color: _stockLabels[_stockState(p)]!.$2)),
                        if (p['purchase_price'] != null) TextSpan(text: ' | ${tr('Purchase')}: ${sar(p['purchase_price'])}'),
                        TextSpan(text: ' | ${tr('Sale')}: ${sar(p['price'])}'),
                      ])),
                    ]),
                  ),
                  _btn(Lucide.x, () async {
                    if (!await confirm(context, '${tr('Remove from category')}?',
                        message: '${p['name']} → ${cat['name']}', ok: 'Remove', tone: ConfirmTone.warning)) {
                      return;
                    }
                    final left = idsOf(p)..remove(id);
                    await _run(
                        () async => await mustChange(db
                            .from('shop_products')
                            .update({'category_ids': left.toList(), 'category_id': '${p['category_id']}' == id ? left.firstOrNull : p['category_id']}).eq(
                                'id', p['id'])),
                        'Removed from category');
                  }, tip: 'Remove from category'),
                ]),
              ),
            ],
          ]),
        ),
      ]),
      Positioned(
        right: 18,
        bottom: 20,
        child: AddFab(
            key: const Key('cat-products-add'),
            tooltip: tr('Add products'),
            onPressed: () async {
              final add = await pushSheet<Set<String>>(context, (_) => _ProductPicker('${cat['name']}', products.where((p) => !_inCategory(p, id)).toList()));
              if (add == null || add.isEmpty) return;
              await _run(() async {
                for (final p in products.where((p) => add.contains('${p['id']}'))) {
                  await mustChange(db.from('shop_products').update({
                    'category_ids': [...idsOf(p), id],
                    if (p['category_id'] == null) 'category_id': id
                  }).eq('id', p['id']));
                }
              }, '${add.length} ${tr('product(s) added')}');
            }),
      ),
    ]);
  }
}

class _ProductPicker extends StatefulWidget {
  final String category;
  final List<_Row> products;
  const _ProductPicker(this.category, this.products);
  @override
  State<_ProductPicker> createState() => _ProductPickerState();
}

class _ProductPickerState extends State<_ProductPicker> {
  String q = '';
  final picked = <String>{};
  @override
  Widget build(BuildContext context) {
    final list = widget.products.where((p) => q.isEmpty || _hits(p, q)).toList();
    return Scaffold(
      appBar: SheetBar(title: Text('${tr('Add products to')} ${widget.category}', maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: Column(children: [
        Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
                decoration: InputDecoration(prefixIcon: const Icon(Lucide.search, size: 16), hintText: tr('Search products…')),
                onChanged: (v) => setState(() => q = v.trim().toLowerCase()))),
        Expanded(
          child: list.isEmpty
              ? EmptyState(widget.products.isEmpty ? 'All products are already in this category.' : 'No matches.')
              : ListView.builder(
                  itemCount: list.length,
                  itemBuilder: (c, i) {
                    final p = list[i], id = '${p['id']}', on = picked.contains(id);
                    return InkWell(
                      onTap: () => setState(() => on ? picked.remove(id) : picked.add(id)),
                      child: Container(
                        color: on ? AppColors.primary.withValues(alpha: .1) : null,
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                        child: Row(children: [
                          Checkbox(value: on, onChanged: (_) => setState(() => on ? picked.remove(id) : picked.add(id))),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('${p['name']}',
                                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                              Text('${tr('Stock')}: ${_n(p['stock'])} · ${tr('Sale')}: ${sar(p['price'])}',
                                  style: TextStyle(fontSize: 12, color: AppColors.muted)),
                            ]),
                          ),
                        ]),
                      ),
                    );
                  },
                ),
        ),
      ]),
      bottomNavigationBar: _FormButtons(
          saving: false, label: picked.isEmpty ? 'Add' : '${tr('Add')} ${picked.length}', onSave: picked.isEmpty ? null : () => Navigator.pop(context, picked)),
    );
  }
}

class _CategoryForm extends StatefulWidget {
  final _Row? old;
  final int count;
  const _CategoryForm(this.old, this.count);
  @override
  State<_CategoryForm> createState() => _CategoryFormState();
}

class _CategoryFormState extends State<_CategoryForm> {
  late final e = widget.old;
  late final name = TextEditingController(text: '${e?['name'] ?? ''}'),
      ar = TextEditingController(text: '${e?['name_ar'] ?? ''}'),
      bn = TextEditingController(text: '${e?['name_bn'] ?? ''}'),
      sort = TextEditingController(text: '${e?['sort_order'] ?? widget.count}');
  late String icon = '${e?['icon'] ?? ''}', slug = '${e?['slug'] ?? ''}';
  late bool active = e == null || _active(e!);
  bool busy = false;

  @override
  void dispose() {
    for (final x in [name, ar, bn, sort]) {
      x.dispose();
    }
    super.dispose();
  }

  Future<void> _image() async {
    final f = await pickAttachment(context, allowPdf: false);
    if (f == null) return;
    safeSet(() => busy = true);
    try {
      final u = await uploadProductFile(f);
      safeSet(() => icon = u);
    } catch (err) {
      toastError(err);
    }
    safeSet(() => busy = false);
  }

  Future<void> _save() async {
    if (name.text.trim().isEmpty) return toast('Name required', error: true);
    String? t(String x) => x.trim().isEmpty ? null : x.trim();
    final payload = {
      'name': name.text.trim(),
      'name_bn': t(bn.text),
      'name_ar': t(ar.text),
      'icon': t(icon),
      'sort_order': int.tryParse(sort.text) ?? 0,
      'is_active': active,
      'slug': t(slug)?.toLowerCase()
    };
    setState(() => busy = true);
    try {
      if (e == null) {
        await db.from('shop_categories').insert(payload);
      } else {
        await mustChange(db.from('shop_categories').update(payload).eq('id', e!['id']));
      }
      toast('Saved');
      if (mounted) Navigator.pop(context, true);
    } catch (err) {
      showActionError(err);
      safeSet(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const smart = [
      ('', '— None —'),
      ('recommended', '⭐ Recommended (top of home)'),
      ('best-seller', '🔥 Best Seller'),
      ('new-arrival', '🆕 New Arrival'),
      ('offer', '🏷 Offer Items')
    ];
    return SheetDialog(
      title: Text(tr(e == null ? 'New category' : 'Edit category')),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Labeled(
            tr('Category image / icon'),
            child: Row(children: [
              if (icon.startsWith('http'))
                _picture(icon, 56)
              else
                Container(
                    width: 56,
                    height: 56,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(12)),
                    child: icon.isEmpty ? Icon(Lucide.imagePlus, size: 20, color: AppColors.muted) : Text(icon, style: const TextStyle(fontSize: 22))),
              const SizedBox(width: 10),
              Expanded(
                  child: OutlinedButton.icon(
                      onPressed: busy ? null : _image,
                      icon: const Icon(Lucide.upload, size: 15),
                      label: Text(tr(icon.isEmpty ? 'Upload image' : 'Change image')))),
              if (icon.isNotEmpty) IconButton(tooltip: tr('Remove'), icon: const Icon(Lucide.x, size: 17), onPressed: () => setState(() => icon = '')),
            ]),
          ),
          Labeled(tr('Name *'), child: TextField(key: const Key('cat-name'), controller: name)),
          Row(children: [
            Expanded(child: Labeled(tr('Name (Bengali)'), child: TextField(controller: bn))),
            const SizedBox(width: 12),
            Expanded(child: Labeled(tr('Name (Arabic)'), child: TextField(controller: ar, textDirection: TextDirection.rtl)))
          ]),
          Labeled(tr('Sort order'), child: TextField(controller: sort, keyboardType: TextInputType.number)),
          Labeled(tr('Smart section (optional)'),
              child:
                  SelectBox(value: slug, options: [...smart, if (!smart.any((s) => s.$1 == slug)) (slug, slug)], onChanged: (v) => setState(() => slug = v))),
          const SizedBox(height: 4),
          Text(tr('Products assigned here automatically appear in the matching home section on the customer website.'),
              style: TextStyle(fontSize: 12, color: AppColors.muted)),
          SwitchRow(title: Text(tr('Active')), value: active, onChanged: (v) => setState(() => active = v)),
        ]),
      ),
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('Cancel'))),
        FilledButton(key: const Key('cat-save'), onPressed: busy ? null : _save, child: Text(tr(busy ? 'Saving…' : 'Save')))
      ],
    );
  }
}

// ---------------- Suppliers (PartyManager) ----------------
const _partyTypes = {'customer': ('Customer', _green), 'supplier': ('Supplier', _rose), 'mixed': ('Mixed', null)};
