part of 'price_compare_screen.dart';

/// Add / Edit Product with its company prices (web product-form-dialog.tsx).
class _ProductForm extends StatefulWidget {
  final Map<String, dynamic>? editing;
  final bool canDelete;
  final String initial;
  const _ProductForm(this.editing, {this.canDelete = false, this.initial = ''});
  @override
  State<_ProductForm> createState() => _ProductFormState();
}

class _ProductFormState extends State<_ProductForm> {
  final request = uuidV4();
  Map<String, dynamic>? get e => widget.editing;
  late final bool _isCode = RegExp(r'^\d{6,}$').hasMatch(widget.initial);
  late final name = TextEditingController(text: '${e?['name'] ?? (_isCode ? '' : widget.initial)}');
  late final barcode = TextEditingController(text: '${e?['barcode'] ?? (_isCode ? widget.initial : '')}');
  late final pcs = TextEditingController(text: e == null ? '' : '${pcsOf(e!) ?? ''}');
  late final salePrice = TextEditingController(text: e?['sale_price'] == null ? '' : '${e!['sale_price']}');
  late String unit = unitOf(e?['sale_price_unit']);
  late String? image = e?['image_url']?.toString();
  final List<_Block> blocks = [];
  String start = '';
  List<String> names = [];
  bool saving = false, uploading = false, loading = false;
  Object? loadError;

  // Draft: what was typed is kept on this phone (per user) until it is saved or discarded.
  late final String _draftKey = 'pc-draft:v1:${AppSession.instance.user?.id}:${e?['id'] ?? 'new'}';
  Timer? _autosave;
  String _kept = '';

  int? get _pcs => int.tryParse(pcs.text.trim());
  String get _stamp => '${name.text}|${barcode.text}|${pcs.text}|${salePrice.text}|$unit|$image#${blocks.map((b) => b.stamp).join('#')}';

  @override
  void initState() {
    super.initState();
    pcCompanyNames().then((v) => safeSet(() => names = v), onError: (Object e, StackTrace st) => logError('pc names', e, st));
    if (e == null) {
      blocks.add(_Block());
      start = _stamp;
      WidgetsBinding.instance.addPostFrameCallback((_) => _offerDraft());
    } else {
      _load();
    }
    _autosave = Timer.periodic(const Duration(seconds: 2), (_) => _keepDraft());
  }

  Future<void> _keepDraft() async {
    if (saving || loading || start.isEmpty || _asking || _stamp == start || _stamp == _kept) return;
    _kept = _stamp;
    try {
      await (await SharedPreferences.getInstance()).setString(
          _draftKey,
          jsonEncode({
            'at': DateTime.now().millisecondsSinceEpoch,
            'name': name.text,
            'barcode': barcode.text,
            'pcs': pcs.text,
            'sale': salePrice.text,
            'unit': unit,
            'image': image,
            'blocks': [for (final b in blocks) b.draft],
          }));
    } catch (err, st) {
      logError('pc draft', err, st); // the form still works, only the draft is not kept
    }
  }

  Future<void> _dropDraft() async {
    _kept = _stamp;
    await (await SharedPreferences.getInstance()).remove(_draftKey);
  }

  bool _asking = false;

  /// A draft from an earlier, unfinished form (up to 7 days old): continue it or throw it away.
  Future<void> _offerDraft() async {
    _asking = true;
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_draftKey);
      if (raw == null) return;
      final d = jsonDecode(raw) as Map;
      final list = (d['blocks'] as List? ?? const []).cast<Map>();
      final typed = ['name', 'barcode', 'sale'].any((k) => '${d[k] ?? ''}'.trim().isNotEmpty) ||
          list.any((b) => '${b['company'] ?? ''}${b['price'] ?? ''}'.trim().isNotEmpty);
      if (!typed || DateTime.now().millisecondsSinceEpoch - toNum(d['at']) > const Duration(days: 7).inMilliseconds) return await _dropDraft();
      if (!mounted) return;
      final v = await askSheet(
          context, 'Unfinished product', const [('go', 'Resume Previous Draft', false), ('new', 'Start New', false), ('drop', 'Discard Draft', true)],
          message: or(d['name'], '').isEmpty ? null : '${d['name']}');
      if (v == null) return;
      if (v != 'go') {
        await _dropDraft();
        if (v == 'drop' && mounted) Navigator.pop(context);
        return;
      }
      safeSet(() {
        name.text = '${d['name'] ?? ''}';
        barcode.text = '${d['barcode'] ?? ''}';
        pcs.text = '${d['pcs'] ?? ''}';
        salePrice.text = '${d['sale'] ?? ''}';
        unit = unitOf(d['unit']);
        image = d['image']?.toString();
        // Prices saved since then stay as they are on the server; the draft only fills in its own rows.
        for (final b in list) {
          final mine = b['id'] == null ? null : blocks.where((x) => '${x.old?['id']}' == '${b['id']}').firstOrNull;
          if (b['id'] != null) {
            mine?.fill(b);
          } else {
            final empty = blocks.where((x) => x.old == null && x.isEmpty).firstOrNull;
            (empty ?? (blocks..add(_Block())).last).fill(b);
          }
        }
      });
    } catch (err, st) {
      logError('pc draft', err, st);
    } finally {
      _asking = false;
    }
  }

  /// Saved prices must be on screen before anything can be saved.
  Future<void> _load() async {
    safeSet(() {
      loading = true;
      loadError = null;
    });
    try {
      final r =
          await fetchAllRows(() => db.from('price_compare_records').select().eq('product_id', e!['id']).order('record_date', ascending: false).order('id'));
      blocks.addAll(r.map(_Block.new));
      if (blocks.isEmpty) blocks.add(_Block());
      start = _stamp;
      unawaited(_offerDraft());
    } catch (err) {
      loadError = err;
    }
    safeSet(() => loading = false);
  }

  @override
  void dispose() {
    _autosave?.cancel();
    _wait?.cancel();
    for (final c in [name, barcode, pcs, salePrice]) {
      c.dispose();
    }
    for (final b in blocks) {
      b.dispose();
    }
    super.dispose();
  }

  // Products with a name like the one being typed (new product only), so the same product is not added twice.
  List<Map<String, dynamic>> same = [];
  Timer? _wait;
  void _suggest() {
    _wait?.cancel();
    if (e != null) return;
    _wait = Timer(const Duration(milliseconds: 350), () async {
      final q = name.text.trim().replaceAll(RegExp(r'[%_,()*\\]'), ' ').trim();
      if (q.length < 2) return safeSet(() => same = []);
      try {
        final r = rows(await db.from('price_compare_products').select().ilike('name', '%${q.replaceAll(RegExp(r'\s+'), '%')}%').order('name').limit(5));
        if (mounted && q.length <= name.text.trim().length) safeSet(() => same = r);
      } catch (err, st) {
        logError('pc suggest', err, st); // only a help line, the form works without it
      }
    });
  }

  bool get busy => saving || uploading || blocks.any((b) => b.uploading);

  Future<void> _close() async {
    if (busy) return;
    if (_stamp != start && start.isNotEmpty) {
      final v = await askSheet(
          context, 'Unsaved Changes', const [('stay', 'Continue Editing', false), ('keep', 'Save Draft & Close', false), ('drop', 'Discard Changes', true)]);
      if (v == 'keep') {
        await _keepDraft();
        toast('Draft saved');
      } else if (v == 'drop') {
        await _dropDraft();
      } else {
        return;
      }
    }
    if (mounted) Navigator.pop(context);
  }

  /// Delete the product from the edit screen; pops with a marker so the list goes back at once.
  Future<void> _delete() async {
    final id = e?['id'];
    if (id == null) return;
    if (!await confirm(context, 'Delete this product?',
        message: 'Its prices go too. An admin can bring everything back from the Recycle Bin.', danger: true, ok: 'Delete')) {
      return;
    }
    try {
      if (!mounted || !await requireDeleteReason(context, 'price_compare_products', '$id', 'price_compare')) return;
      await mustChange(db.from('price_compare_products').delete().eq('id', id));
      toast('Product deleted');
      if (mounted) Navigator.pop(context, {'_deleted': true});
    } catch (err) {
      showActionError(err);
    }
  }

  Future<void> _photo(String from) async {
    try {
      final f = await pickAttachmentFrom(from);
      if (f == null) return;
      safeSet(() => uploading = true);
      final u = await uploadProductFile(f);
      safeSet(() => image = u);
      final clean = await cleanProductPhoto(u);
      safeSet(() => image = clean);
    } catch (err) {
      toastError(err);
    }
    safeSet(() => uploading = false);
  }

  Future<void> _save() async {
    final n = name.text.trim();
    if (n.isEmpty) return toast('Product name is required', error: true);
    if (pcs.text.trim().isNotEmpty && (_pcs ?? 0) < 1) return toast('Pieces per carton must be a positive whole number', error: true);
    final sale = salePrice.text.trim().isEmpty ? null : parseNum(salePrice.text.trim());
    if (salePrice.text.trim().isNotEmpty && sale == null) return toast('Invalid sale price', error: true);
    final changes = <Map<String, dynamic>>[];
    for (final b in blocks) {
      if (b.deleted) {
        if (b.old != null) changes.add({'id': b.old!['id'], 'action': 'delete'});
        continue;
      }
      if (b.old == null && b.isEmpty) continue;
      final v = b.values(b.company, withInvoice: false);
      final patch = b.old == null ? {...v, 'price_unit': unit} : _changed(b.old!, v);
      if (patch.isEmpty) continue;
      if (b.company.trim().isEmpty && or(b.old?['market_name'], '').isEmpty) return toast('Company name is required for each purchase', error: true);
      if (b.amount <= 0) return toast('Purchase price is required for each purchase', error: true);
      changes.add({if (b.old != null) 'id': b.old!['id'], ...patch});
    }
    setState(() => saving = true);
    try {
      final now = <String, dynamic>{
        'name': n,
        'barcode': barcode.text.trim().isEmpty ? null : barcode.text.trim(),
        'image_url': or(image, '').isEmpty ? null : image,
        'sale_price': sale,
        'sale_price_unit': unit,
        'pcs_per_ctn': _pcs,
      };
      final saved = await _saveProductPrices(request, e?['id']?.toString(), e == null ? now : _changed(e!, now), changes);
      await _dropDraft();
      toast(e != null ? 'Product updated' : 'Product added');
      if (mounted) Navigator.pop(context, saved);
      return;
    } catch (err) {
      showActionError(err);
    }
    safeSet(() => saving = false);
  }

  Widget _col(String label, Widget child) => Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [FieldLabel(label), child]));

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _close();
        },
        child: Scaffold(
          appBar: SheetBar(title: Text(tr(e != null ? 'Edit Product' : 'Add Product'))),
          body: loading
              ? const Loading()
              : loadError != null
                  ? Center(
                      child: OutlinedButton(
                          onPressed: _load, child: Text(tr('Could not load the product and its prices. Please retry.'), textAlign: TextAlign.center)))
                  : _form(context),
          bottomNavigationBar: FooterBar([
            OutlinedButton(onPressed: saving ? null : _close, child: Text(tr('Cancel'))),
            FilledButton(
              key: const Key('pp-save'),
              onPressed: busy || loading || loadError != null ? null : _save,
              child: Text(tr(saving ? 'Saving…' : (e != null ? 'Update Product' : 'Save Product'))),
            ),
          ]),
        ),
      );

  Widget _form(BuildContext context) {
    void refresh() => safeSet(() {});
    final shown = blocks.where((b) => !b.deleted).toList();
    final guess = pcs.text.trim().isEmpty ? packFromName(name.text) : null;
    final photo = or(image, '');
    return ListView(padding: const EdgeInsets.all(16), children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Stack(clipBehavior: Clip.none, children: [
          Container(
            width: 78,
            height: 78,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
            child: uploading
                ? const Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)))
                : photo.isEmpty
                    ? Icon(Lucide.imagePlus, color: AppColors.muted)
                    : Image.network(photo, cacheWidth: 300, fit: BoxFit.cover, errorBuilder: (a, b, c) => Icon(Lucide.package, color: AppColors.muted)),
          ),
          if (photo.isNotEmpty)
            Positioned(
              top: -8,
              right: -8,
              child: GestureDetector(
                onTap: () => setState(() => image = null),
                child: const CircleAvatar(radius: 13, backgroundColor: Colors.black87, child: Icon(Lucide.x, size: 15, color: Colors.white)),
              ),
            ),
        ]),
        const SizedBox(width: 12),
        _col(
          'Product name *',
          TextField(
            key: const Key('pp-name'),
            controller: name,
            minLines: 1,
            maxLines: 3,
            decoration: InputDecoration(hintText: tr('Search or type new name'), prefixIcon: Icon(Lucide.search, size: 15, color: AppColors.muted)),
            onChanged: (_) {
              refresh();
              _suggest();
            },
          ),
        ),
      ]),
      const SizedBox(height: 10),
      if (same.isNotEmpty) ...[
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 2),
                child: Text(tr('Already in the list — tap to open it'), style: TextStyle(fontSize: 12, color: AppColors.muted))),
            for (final p in same)
              InkWell(
                onTap: () async {
                  await _dropDraft();
                  if (context.mounted) Navigator.pop(context, {'_open': p});
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  child: Row(children: [
                    Container(
                      width: 32,
                      height: 32,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(8)),
                      child: or(p['image_url'], '').isEmpty
                          ? Icon(Lucide.package, size: 15, color: AppColors.muted)
                          : Image.network('${p['image_url']}',
                              cacheWidth: 150, fit: BoxFit.cover, errorBuilder: (a, b, c) => Icon(Lucide.package, size: 15, color: AppColors.muted)),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${p['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14)),
                        Text(or(p['barcode'], or(p['brand'], tr('Existing product'))),
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                      ]),
                    ),
                  ]),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 10),
      ],
      Row(children: [
        Expanded(
            child: OutlinedButton.icon(
                onPressed: uploading ? null : () => _photo('camera'), icon: const Icon(Lucide.camera, size: 17), label: Text(tr('Camera')))),
        const SizedBox(width: 8),
        Expanded(
            child: OutlinedButton.icon(
                onPressed: uploading ? null : () => _photo('gallery'), icon: const Icon(Lucide.image, size: 17), label: Text(tr('Gallery')))),
      ]),
      FieldLabel('Barcode'),
      Row(children: [
        Expanded(child: TextField(key: const Key('pp-barcode'), controller: barcode, decoration: InputDecoration(hintText: tr('Scan or type')))),
        const SizedBox(width: 8),
        IconButton.filledTonal(
          tooltip: tr('Scan Barcode'),
          icon: const Icon(Lucide.scanLine),
          onPressed: () async {
            final code = await scanBarcode(context);
            if (code != null) safeSet(() => barcode.text = code);
          },
        ),
      ]),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _col(
            'Pcs in 1 carton',
            TextField(
              key: const Key('pp-pcs'),
              controller: pcs,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(hintText: tr('e.g. 24')),
              onChanged: (_) => refresh(),
            )),
        const SizedBox(width: 10),
        _col(
            'Prices per',
            SegmentTabs(items: [
              ['ctn', 'Carton'],
              ['pc', 'Piece']
            ], value: unit, onChanged: (v) => setState(() => unit = v))),
      ]),
      if (guess != null)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
              onPressed: () => setState(() => pcs.text = '$guess'),
              child: Text('${tr('From the name')}: $guess ${tr('pcs/ctn')} — ${tr('Use')}', style: const TextStyle(fontSize: 12))),
        ),
      FieldLabel('${tr('Sale price')} / ${tr(unit == 'pc' ? 'piece' : 'carton')}'),
      TextField(
        key: const Key('pp-sale'),
        controller: salePrice,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: _priceInput,
        decoration: const InputDecoration(hintText: '0.00'),
        onChanged: (_) => refresh(),
      ),
      _convHint(salePrice.text, unit, _pcs),
      const SizedBox(height: 14),
      Row(children: [
        Expanded(child: Text(tr('Company prices'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800))),
        Text('${shown.length}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.muted)),
      ]),
      for (final (i, b) in shown.indexed)
        () {
          final u = b.old == null ? unit : unitOf(b.old!['price_unit']);
          return Panel(
            key: ObjectKey(b),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(
                    child: CompanyField(
                        fieldKey: Key('pp-company-$i'),
                        value: b.company,
                        onChanged: (v) => b.company = v,
                        extra: names,
                        onAddNew: () => _addNewCompany(context))),
                if (b.old == null ? shown.length > 1 : widget.canDelete)
                  IconButton(
                      tooltip: tr('Remove'), icon: const Icon(Lucide.trash2, color: AppColors.danger), onPressed: () => setState(() => b.deleted = true)),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: TextField(
                    key: Key('pp-price-$i'),
                    controller: b.price,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: _priceInput,
                    decoration: InputDecoration(hintText: '${tr('Buy')} / ${tr(u == 'pc' ? 'piece' : 'carton')}'),
                    onChanged: (_) => refresh(),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(child: _dateButton(context, b, refresh)),
              ]),
              _convHint(b.price.text, u, _pcs),
              const SizedBox(height: 8),
              _MemoField(b, refresh),
            ]),
          );
        }(),
      OutlinedButton.icon(
          key: const Key('pp-add-company'),
          onPressed: () => setState(() => blocks.add(_Block())),
          icon: const Icon(Lucide.plus, size: 18),
          label: Text(tr('Add another company'))),
      if (e != null && widget.canDelete) ...[
        const SizedBox(height: 14),
        OutlinedButton.icon(
          key: const Key('pp-delete'),
          style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger, minimumSize: const Size.fromHeight(48)),
          onPressed: busy ? null : _delete,
          icon: const Icon(Lucide.trash2),
          label: Text(tr('Delete Product')),
        ),
      ],
    ]);
  }
}
