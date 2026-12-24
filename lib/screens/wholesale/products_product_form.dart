part of 'products_screen.dart';

class _ProductForm extends StatefulWidget {
  final List<_Row> all, cats;
  final _Row? editing;
  final String name;
  const _ProductForm(this.all, this.cats, this.editing, this.name);
  @override
  State<_ProductForm> createState() => _ProductFormState();
}

class _ProductFormState extends State<_ProductForm> {
  static const _fields = [
    'name',
    'name_bn',
    'name_ar',
    'item_code',
    'price',
    'purchase_price',
    'compare_price',
    'tax_rate',
    'stock',
    'min_stock',
    'description'
  ];
  static const _maxImages = 6;
  final c = {for (final f in _fields) f: TextEditingController()};
  _Row? e;
  List<String> images = []; // the first one is the main picture
  Set<String> catIds = {};
  bool active = true, visible = true, featured = false, showStock = true, saving = false, uploading = false;

  @override
  void initState() {
    super.initState();
    _fill(widget.editing);
    if (widget.editing == null) c['name']!.text = widget.name;
  }

  @override
  void dispose() {
    for (final x in c.values) {
      x.dispose();
    }
    super.dispose();
  }

  void _fill(_Row? p) {
    e = p;
    for (final f in _fields) {
      final v = p?[f];
      c[f]!.text = v == null
          ? (f == 'tax_rate' ? '15' : '')
          : v is num
              ? _n(v)
              : '$v';
    }
    images = [
      for (final u in [p?['image_url'], ...(p?['gallery_image_urls'] as List? ?? [])])
        if ('${u ?? ''}'.isNotEmpty) '$u'
    ];
    catIds = {
      if (p?['category_id'] != null) '${p!['category_id']}',
      for (final x in (p?['category_ids'] as List? ?? []))
        if (x != null) '$x'
    };
    active = p == null || _active(p);
    visible = p?['is_visible'] != false;
    featured = p?['is_featured'] == true;
    showStock = p?['show_stock'] != false;
  }

  Future<void> _addImage(String from) async {
    try {
      final f = await pickAttachmentFrom(from);
      if (f == null) return;
      safeSet(() => uploading = true);
      final u = await uploadProductFile(f);
      safeSet(() => images.add(u));
      toast('Image added');
    } catch (err) {
      toastError(err);
    }
    safeSet(() => uploading = false);
  }

  _Row? _sameAs() {
    String l(dynamic v) => '${v ?? ''}'.trim().toLowerCase();
    final n = l(c['name']!.text), code = l(c['item_code']!.text), old = l(e?['barcode']);
    for (final x in widget.all) {
      if (e != null && x['id'] == e!['id']) continue;
      final codes = {l(x['item_code']), l(x['barcode'])}..remove('');
      if (l(x['name']) == n || codes.contains(code) || codes.contains(old)) return x;
    }
    return null;
  }

  Future<void> _scan() async {
    final code = await scanBarcode(context);
    if (code == null || !mounted) return;
    final same = widget.all.where((x) => x['id'] != e?['id'] && ('${x['item_code']}' == code || '${x['barcode']}' == code)).firstOrNull;
    if (same == null) {
      safeSet(() => c['item_code']!.text = code);
      return toast('${tr('Product barcode set')}: $code');
    }
    if (await confirm(context, 'Barcode already exists',
        message: '${tr('The barcode')} $code ${tr('is already assigned to')} ${same['name']}. ${tr('Duplicates are not allowed.')}',
        ok: 'Open existing product')) {
      safeSet(() => _fill(same));
    }
  }

  Future<void> _save() async {
    String? t(String f) => c[f]!.text.trim().isEmpty ? null : c[f]!.text.trim();
    const names = {
      'price': 'Sale price',
      'compare_price': 'Old price',
      'purchase_price': 'Purchase price',
      'tax_rate': 'VAT %',
      'stock': 'Stock',
      'min_stock': 'Minimum stock'
    };
    double n(String f, [double def = 0]) => needNum(c[f]!.text, tr(names[f] ?? f), empty: def, negative: f == 'stock');
    if (t('name') == null) return toast('Name required', error: true);
    final same = _sameAs();
    if (same != null) {
      toast('This product already exists. Edit the existing one instead.', error: true);
      return setState(() => _fill(same));
    }
    final Map<String, dynamic> payload;
    final double stock;
    try {
      stock = n('stock');
      payload = {
        'name': t('name'), 'name_bn': t('name_bn'), 'name_ar': t('name_ar'), 'description': t('description'),
        'image_url': images.firstOrNull, 'gallery_image_urls': images.skip(1).toList(), 'item_code': t('item_code'),
        'price': n('price'), 'compare_price': t('compare_price') == null ? null : n('compare_price'),
        // Hidden from people who may not see buying prices: then it stays as it is.
        if (e == null || e!['purchase_price'] != null) 'purchase_price': n('purchase_price'),
        'tax_rate': n('tax_rate', 15), 'tax_inclusive': true, 'min_stock': n('min_stock'),
        'category_id': catIds.firstOrNull, 'category_ids': catIds.toList(),
        'is_visible': visible, 'is_active': active, 'is_featured': featured, 'show_stock': showStock,
      };
    } on InputError catch (err) {
      return toastError(err);
    }
    setState(() => saving = true);
    try {
      if (e == null) {
        await db.from('shop_products').insert({...payload, 'stock': stock});
      } else {
        final changed = changedOnly(e!, payload), delta = stock - toNum(e!['stock']);
        if (changed.isNotEmpty) await db.from('shop_products').update(changed).eq('id', e!['id']).select('id').single();
        // Sales made while this form was open stay counted: only the difference typed here is added.
        if (delta != 0) await db.rpc('adjust_product_stock', params: {'_product': e!['id'], '_delta': delta, '_reason': 'Product form'});
      }
      toast('Saved');
      if (mounted) Navigator.pop(context, true);
    } catch (err) {
      showActionError(err);
      safeSet(() => saving = false);
    }
  }

  Widget _images() {
    final main = images.firstOrNull, full = images.length >= _maxImages || uploading;
    Widget b(IconData i, String l, VoidCallback? f) => Expanded(
        child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 38), padding: EdgeInsets.zero),
            onPressed: f,
            icon: Icon(i, size: 15),
            label: Text(tr(l), style: const TextStyle(fontSize: 13))));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        height: 176,
        clipBehavior: Clip.antiAlias,
        decoration:
            BoxDecoration(color: AppColors.soft.withValues(alpha: .35), borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
        child: Stack(fit: StackFit.expand, children: [
          if (main != null)
            Image.network(main, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Icon(Lucide.imageOff, color: AppColors.muted))
          else
            Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(Lucide.imagePlus, size: 27, color: AppColors.muted),
              const SizedBox(height: 4),
              Text(tr('No image yet'), style: TextStyle(fontSize: 12, color: AppColors.muted))
            ]),
          if (main != null)
            Positioned(
                left: 8,
                top: 8,
                child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(color: AppColors.background.withValues(alpha: .85), borderRadius: BorderRadius.circular(99)),
                    child: Text('★ ${tr('Main')}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)))),
          if (uploading) ColoredBox(color: AppColors.background.withValues(alpha: .7), child: const Loading()),
        ]),
      ),
      if (images.isNotEmpty) ...[
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (i, u) in images.indexed)
            Stack(children: [
              GestureDetector(
                onTap: i == 0
                    ? null
                    : () => setState(() => images
                      ..removeAt(i)
                      ..insert(0, u)),
                child: Container(
                    decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12), border: Border.all(color: i == 0 ? AppColors.primary : AppColors.border, width: 2)),
                    child: _picture(u, 60)),
              ),
              Positioned(
                  right: 3,
                  top: 3,
                  child: GestureDetector(
                      onTap: () => setState(() => images.removeAt(i)),
                      child: const CircleAvatar(radius: 10, backgroundColor: Colors.white, child: Icon(Lucide.x, size: 12, color: _rose)))),
            ]),
        ]),
      ],
      const SizedBox(height: 8),
      Row(children: [
        b(Lucide.camera, 'Camera', full ? null : () => _addImage('camera')),
        const SizedBox(width: 8),
        b(Lucide.upload, 'Gallery', full ? null : () => _addImage('gallery'))
      ]),
      const SizedBox(height: 4),
      Text('${images.length}/$_maxImages ${tr('images')} · ${tr('Tap a thumbnail to set as main.')}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
    ]);
  }

  /// Products with a similar name, so the same one is not entered twice.
  Widget _similar() {
    final q = c['name']!.text.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
    if (e != null || q.length < 4) return const SizedBox();
    final l = widget.all.where((p) => '${p['name']}'.toLowerCase().contains(q)).take(5).toList();
    if (l.isEmpty) {
      return Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('✅ ${tr('A new product can be created.')}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: _green)));
    }
    return Container(
      margin: const EdgeInsets.only(top: 4),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
      child: Material(
        color: AppColors.card,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
              color: const Color(0x1FF59E0B),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Text('⚠️ ${tr('Possible existing products — tap to edit instead')}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.warning))),
          for (final p in l)
            InkWell(
              onTap: () {
                setState(() => _fill(p));
                toast('This product already exists, so it was opened.');
              },
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Row(children: [
                  _picture(p['image_url']?.toString(), 40, radius: 8),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${p['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                      Text(
                          '${p['item_code'] == null ? tr('No barcode') : '#${p['item_code']}'} • ${tr('Stock')}: ${_n(p['stock'])}${_active(p) ? '' : ' • ${tr('Inactive')}'}',
                          style: TextStyle(fontSize: 12, color: AppColors.muted)),
                    ]),
                  ),
                ]),
              ),
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(width: 12);
    Widget text(String label, String f, {Key? key, String? hint, bool number = false, bool rtl = false, int lines = 1, bool redraw = false}) => Labeled(
          tr(label),
          child: TextField(
            key: key,
            controller: c[f],
            minLines: lines,
            maxLines: lines == 1 ? 1 : 5,
            textDirection: rtl ? TextDirection.rtl : null,
            keyboardType: number ? const TextInputType.numberWithOptions(decimal: true, signed: true) : null,
            inputFormatters: number ? (f == 'stock' ? signedInput : numInput) : null,
            onChanged: redraw ? (_) => setState(() {}) : null,
            decoration: InputDecoration(hintText: hint == null ? null : tr(hint)),
          ),
        );
    Widget line(List<Widget> l) => Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (final (i, w) in l.indexed) ...[if (i > 0) gap, Expanded(child: w)]
        ]);
    return Scaffold(
      appBar: SheetBar(
        title: Text(tr(e == null ? 'New product' : 'Edit product')),
        actions: [
          if (e != null)
            IconButton(
                tooltip: tr('Edit history'),
                visualDensity: VisualDensity.compact,
                icon: Icon(Lucide.history, size: 17, color: AppColors.muted),
                onPressed: () => showEditHistory(context, 'shop_products', '${e!['id']}'))
        ],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 20), children: [
        Labeled(tr('Product images'), child: _images()),
        text('Product name (English) *', 'name', key: const Key('prod-name'), redraw: true),
        _similar(),
        line([text('Name (Bengali)', 'name_bn'), text('Name (Arabic)', 'name_ar', rtl: true)]),
        Labeled(
          tr('Product Barcode'),
          child: Row(children: [
            Expanded(
                child: TextField(
                    key: const Key('prod-code'), controller: c['item_code'], decoration: InputDecoration(hintText: tr('Scan or type barcode / SKU')))),
            const SizedBox(width: 6),
            OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size(46, 46), padding: EdgeInsets.zero),
                onPressed: _scan,
                child: const Icon(Lucide.scanLine, size: 17)),
          ]),
        ),
        line([
          text('Sale price (SAR, VAT incl.)', 'price', key: const Key('prod-price'), number: true),
          if (e == null || e!['purchase_price'] != null) text('Purchase price (SAR)', 'purchase_price', number: true)
        ]),
        text('Other Company Price (SAR) — optional, shown to customers as strike-through', 'compare_price',
            number: true, hint: 'Leave empty to hide comparison'),
        line([text('Tax %', 'tax_rate', number: true), text('Stock', 'stock', number: true), text('Min stock', 'min_stock', number: true)]),
        Labeled(
          tr('Categories (select one or more)'),
          child: Container(
            constraints: const BoxConstraints(maxHeight: 160),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(8),
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                if (widget.cats.isEmpty) Text(tr('No categories yet.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                for (final g in widget.cats) _catPill('${g['name']}', '${g['id']}'),
              ]),
            ),
          ),
        ),
        text('Description', 'description', lines: 2),
        const SizedBox(height: 4),
        SwitchRow(title: Text(tr('Active (shown in search)')), value: active, onChanged: (v) => setState(() => active = v)),
        SwitchRow(title: Text(tr('Website visible')), value: visible, onChanged: (v) => setState(() => visible = v)),
        SwitchRow(title: Text(tr('Featured')), value: featured, onChanged: (v) => setState(() => featured = v)),
        SwitchRow(title: Text(tr('Show stock')), value: showStock, onChanged: (v) => setState(() => showStock = v)),
        Container(
          margin: const EdgeInsets.only(top: 12),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(color: AppColors.soft.withValues(alpha: .4), borderRadius: BorderRadius.circular(12)),
          child: Text(tr('Sale price is the final price customers pay — 15% VAT is already included. If you enter SAR 15, the customer sees SAR 15.'),
              style: TextStyle(fontSize: 12, color: AppColors.muted)),
        ),
      ]),
      bottomNavigationBar: _FormButtons(saveKey: const Key('prod-save'), saving: saving || uploading, onSave: _save),
    );
  }

  Widget _catPill(String name, String id) {
    final on = catIds.contains(id);
    return GestureDetector(
      onTap: () => setState(() => on ? catIds.remove(id) : catIds.add(id)),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
            color: on ? AppColors.primary : AppColors.card,
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: on ? AppColors.primary : AppColors.border)),
        child: Text(name, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: on ? Colors.white : null)),
      ),
    );
  }
}

/// Cancel and Save under a tall form.
class _FormButtons extends StatelessWidget {
  final Key? saveKey;
  final bool saving;
  final String label;
  final VoidCallback? onSave;
  const _FormButtons({this.saveKey, required this.saving, required this.onSave, this.label = 'Save'});
  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.fromLTRB(20, 12, 20, 12 + MediaQuery.paddingOf(context).bottom),
        decoration: BoxDecoration(border: Border(top: BorderSide(color: AppColors.border))),
        child: Row(children: [
          Expanded(child: OutlinedButton(onPressed: () => Navigator.maybePop(context), child: Text(tr('Cancel')))),
          const SizedBox(width: 10),
          Expanded(child: FilledButton(key: saveKey, onPressed: saving ? null : onSave, child: Text(tr(saving ? 'Saving…' : label)))),
        ]),
      );
}
