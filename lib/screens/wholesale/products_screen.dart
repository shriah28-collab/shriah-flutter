// Ports of store-admin/products-tab.tsx, categories-tab.tsx and party-manager.tsx (suppliers).
import 'package:flutter/material.dart';

import '../../ui/lucide.dart';
import '../../core/calc.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/rules.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../ui/attachments.dart';
import '../../ui/scanner.dart';
import '../../ui/widgets.dart';
import '../price_compare_screen.dart' show uploadProductFile;
import 'product_list_export.dart';
import '../../core/num_input.dart';
import '../../ui/kept_pages.dart';

typedef _Row = Map<String, dynamic>;

const _green = AppColors.success,
    _rose = AppColors.danger,
    _amber = AppColors.warning,
    _orange = Color(0xFFEA580C),
    _blue = Color(0xFF2563EB),
    _violet = Color(0xFF7C3AED);

bool _active(Map p) => p['is_active'] != false;

/// in, low, zero or negative.
String _stockState(Map p) {
  final st = toNum(p['stock']), min = toNum(p['min_stock']);
  return st < 0
      ? 'negative'
      : st == 0
          ? 'zero'
          : min > 0 && st <= min
              ? 'low'
              : 'in';
}

const _stockLabels = {
  'in': ('In stock', AppColors.success),
  'low': ('Low', AppColors.warning),
  'zero': ('Zero', Color(0xFFC2410C)),
  'negative': ('Negative', AppColors.danger)
};

Map<String, int> _stockCounts(Iterable<Map> l) {
  final m = {for (final k in _stockLabels.keys) k: 0};
  for (final p in l) {
    m[_stockState(p)] = m[_stockState(p)]! + 1;
  }
  return m;
}

bool _inCategory(Map p, String id) => '${p['category_id']}' == id || ((p['category_ids'] as List?)?.any((x) => '$x' == id) ?? false);
bool _hits(Map p, String q) => [p['name'], p['name_bn'], p['name_ar'], p['item_code'], p['barcode']].any((v) => '${v ?? ''}'.toLowerCase().contains(q));

/// Pieces and prices without a needless ".00".
String _n(dynamic v) {
  final n = toNum(v);
  return n % 1 == 0 ? n.toStringAsFixed(0) : '$n';
}

Widget _picture(String? url, double size, {double radius = 10}) => ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Container(
        width: size,
        height: size,
        color: AppColors.soft,
        child: (url ?? '').isEmpty
            ? null
            : Image.network(url!,
                fit: BoxFit.cover,
                cacheWidth: (size * 3).round(),
                errorBuilder: (_, __, ___) => Icon(Lucide.imageOff, size: size * .35, color: AppColors.muted)),
      ),
    );

class ProductsScreen extends StatefulWidget {
  /// The product to show (from the search).
  static String? openSearch;
  const ProductsScreen({super.key});
  @override
  State<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends State<ProductsScreen> {
  final _k = GlobalKey<AsyncBodyState>();
  final search = TextEditingController();
  String status = 'active', stock = 'all';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    PageShown.of(context);
    final q = ProductsScreen.openSearch;
    ProductsScreen.openSearch = null;
    if (q == null) return;
    search.text = q;
    status = 'all';
    stock = 'all';
  }

  bool selecting = false;
  Set<String> picked = {};

  bool get canEdit {
    final a = AppSession.instance.access!;
    return a.isAdmin || a.isManager || a.can('wholesale.more_menu.products');
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<(List<_Row>, List<_Row>)> _load() async {
    final r = await Future.wait<dynamic>([
      fetchAllRows(() => db.from('shop_products_safe').select().eq('is_deleted', false).order('sort_order').order('name').order('id')),
      db.from('shop_categories').select().order('sort_order'),
    ]);
    return (rows(r[0]), rows(r[1]));
  }

  void _reload() => _k.currentState?.reload();

  /// Best match first: whole word, start, word inside, anywhere.
  int _score(Map p, String q, Map<String, String> cats) {
    var best = 0;
    for (final f in [p['name'], p['name_bn'], p['name_ar'], p['item_code'], p['barcode'], cats['${p['category_id']}']]) {
      final v = '${f ?? ''}'.toLowerCase();
      final s = v.isEmpty
          ? 0
          : v == q
              ? 4
              : v.startsWith(q)
                  ? 3
                  : v.contains(' $q')
                      ? 2
                      : v.contains(q)
                          ? 1
                          : 0;
      if (s > best) best = s;
    }
    return best;
  }

  Future<void> _visible(_Row p, VoidCallback redraw) async {
    try {
      await mustChange(db.from('shop_products').update({'is_visible': p['is_visible'] == false}).eq('id', p['id']));
      p['is_visible'] = p['is_visible'] == false;
      redraw();
    } catch (e) {
      showActionError(e);
    }
  }

  Future<void> _delete(_Row p) async {
    if (!await confirm(context, 'Delete Product?',
        message: 'This product will move to Recycle Bin. You can restore it later.',
        ok: 'Delete Product',
        danger: true,
        details: [
          ('Product', '${p['name']}'),
          ('Stock', _n(p['stock'])),
          ('Sale', sar(p['price'])),
          if (p['purchase_price'] != null) ('Purchase', sar(p['purchase_price'])),
        ])) {
      return;
    }
    try {
      await softDelete('shop_products', '${p['id']}');
      toast('Moved to Recycle Bin');
      _reload();
    } catch (e) {
      showActionError(e);
    }
  }

  Future<void> _deletePicked() async {
    final ids = [...picked];
    if (!await confirm(context, '${tr('Delete')} ${ids.length} ${tr('product(s)?')}',
        message: 'They will be moved to the Recycle Bin. You can restore them later.', ok: 'Move to Recycle Bin', danger: true)) return;
    var done = 0;
    try {
      for (final id in ids) {
        await softDelete('shop_products', id);
        done++;
      }
      toast('$done ${tr('product(s) moved to Recycle Bin')}');
    } catch (e) {
      showActionError(e);
    }
    safeSet(() {
      selecting = false;
      picked = {};
    });
    _reload();
  }

  Widget _tiny(String t, Color c, {bool outline = false}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(
            color: outline ? c.withValues(alpha: .1) : c,
            borderRadius: BorderRadius.circular(99),
            border: outline ? Border.all(color: c.withValues(alpha: .4)) : null),
        child: Text(tr(t), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: outline ? c : Colors.white)),
      );

  Widget _card(int i, _Row p, List<_Row> all, List<_Row> cats) {
    final on = picked.contains('${p['id']}');
    void toggle() => setState(() => on ? picked.remove('${p['id']}') : picked.add('${p['id']}'));
    Future<void> edit() async {
      if (await productForm(context, all, cats, editing: p)) _reload();
    }

    Widget part(String l, String v, Color c) => Text.rich(TextSpan(style: const TextStyle(fontSize: 12), children: [
          TextSpan(text: '${tr(l)}: ', style: TextStyle(color: AppColors.muted)),
          TextSpan(text: v, style: TextStyle(fontWeight: FontWeight.w600, color: c))
        ]));
    Widget act(IconData ic, String tip, VoidCallback f, {Color? color}) => IconButton(
          tooltip: tr(tip),
          onPressed: f,
          icon: Icon(ic, size: 15, color: color),
          style: IconButton.styleFrom(
              minimumSize: const Size(36, 40), fixedSize: const Size(36, 40), padding: EdgeInsets.zero, tapTargetSize: MaterialTapTargetSize.shrinkWrap),
        );
    final state = _stockState(p);
    return GestureDetector(
      onLongPress: !canEdit || selecting
          ? null
          : () => setState(() {
                selecting = true;
                picked = {'${p['id']}'};
              }),
      child: Panel(
        key: Key('prod-row-$i'),
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.all(8),
        color: on ? Color.alphaBlend(AppColors.primary.withValues(alpha: .05), AppColors.card) : null,
        borderColor: on ? AppColors.primary : null,
        onTap: selecting
            ? toggle
            : canEdit
                ? edit
                : null,
        child: Row(children: [
          if (selecting) Checkbox(value: on, onChanged: (_) => toggle(), visualDensity: VisualDensity.compact),
          _picture(p['image_url']?.toString(), 48),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${p['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Wrap(spacing: 8, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
                part('Sale', sar(p['price'], decimals: toNum(p['price']) % 1 != 0), _green),
                if (p['purchase_price'] != null) part('Purchase', sar(p['purchase_price'], decimals: toNum(p['purchase_price']) % 1 != 0), _blue),
                part('Stock', _n(p['stock']), _violet),
                if (state == 'negative') _tiny('Negative', _rose),
                if (state == 'zero') _tiny('Out', _orange),
                if (state == 'low') _tiny('Low', _amber),
                if (p['is_visible'] == false) _tiny('Hidden', AppColors.muted, outline: true),
                if (!_active(p)) _tiny('Inactive', _rose, outline: true),
                if (p['is_featured'] == true) _tiny('★', _amber),
              ]),
            ]),
          ),
          if (!selecting && canEdit) ...[
            act(Lucide.pencil, 'Edit', edit),
            act(p['is_visible'] == false ? Lucide.eyeOff : Lucide.eye, p['is_visible'] == false ? 'Show on website' : 'Hide from website',
                () => _visible(p, () => safeSet(() {}))),
            if (AppSession.instance.access!.isAdmin) act(Lucide.trash2, 'Delete', () => _delete(p), color: _rose),
          ],
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: AsyncBody<(List<_Row>, List<_Row>)>(
          key: _k,
          load: _load,
          builder: (context, d, reload) {
            final (all, cats) = d;
            final names = {for (final c in cats) '${c['id']}': '${c['name']}'};
            final q = search.text.trim().toLowerCase();
            final byStatus = all.where((p) => status == 'all' || _active(p) == (status == 'active')).toList();
            final scored = [
              for (final p in byStatus)
                if (stock == 'all' || _stockState(p) == stock) (p, q.isEmpty ? 0 : _score(p, q, names)),
            ];
            var list = [
              for (final x in scored)
                if (q.isEmpty || x.$2 > 0) x.$1
            ];
            if (q.isNotEmpty)
              list = [
                for (var s = 4; s > 0; s--)
                  for (final x in scored)
                    if (x.$2 == s) x.$1
              ];
            final off = all.where((p) => !_active(p)).length, counts = _stockCounts(byStatus);
            final hidden = q.isEmpty || status != 'active' ? const <_Row>[] : all.where((p) => !_active(p) && _hits(p, q)).toList();
            final none = q.isNotEmpty && list.isEmpty && hidden.isEmpty;
            final ids = {for (final p in list) '${p['id']}'};
            Future<void> add([String name = '']) async {
              if (await productForm(context, all, cats, name: name)) reload();
            }

            return Stack(children: [
              Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
                  child: Row(children: [
                    Expanded(
                      child: TextField(
                        key: const Key('prod-search'),
                        controller: search,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Lucide.search, size: 16),
                          hintText: tr('Search name, barcode, SKU…'),
                          suffixIcon: search.text.isEmpty
                              ? null
                              : IconButton(tooltip: tr('Close'), icon: const Icon(Lucide.x, size: 16), onPressed: () => setState(search.clear)),
                        ),
                      ),
                    ),
                    if (selecting) ...[
                      Checkbox(value: ids.isNotEmpty && picked.containsAll(ids), onChanged: (v) => setState(() => picked = v == true ? {...ids} : {})),
                      Text('${picked.length}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                      IconButton(
                        tooltip: tr('Close'),
                        icon: const Icon(Lucide.x, size: 17),
                        onPressed: () => setState(() {
                          selecting = false;
                          picked = {};
                        }),
                      ),
                    ] else if (canEdit) ...[
                      const SizedBox(width: 8),
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
                        child: PopupMenuButton<String>(
                          key: const Key('prod-menu'),
                          tooltip: tr('Product actions'),
                          padding: EdgeInsets.zero,
                          icon: const Icon(Lucide.ellipsisVertical, size: 17),
                          onSelected: (v) {
                            if (v == 'new') add();
                            if (v == 'select') setState(() => selecting = true);
                            if (v == 'print') Navigator.push(context, MaterialPageRoute(builder: (_) => PrintProductListScreen(list, names)));
                            if (v == 'excel') exportProductsExcel(list, names);
                          },
                          itemBuilder: (_) => [
                            menuItem('new', Lucide.plus, 'New product'),
                            if (AppSession.instance.access!.isAdmin) menuItem('select', Lucide.check, 'Select / Bulk'),
                            const PopupMenuDivider(),
                            menuItem('excel', Lucide.download, 'Export Products'),
                            menuItem('print', Lucide.printer, 'Print Product List'),
                          ],
                        ),
                      ),
                    ],
                  ]),
                ),
                if (none && canEdit)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 6),
                    child: InkWell(
                      key: const Key('prod-add-search'),
                      onTap: () => add(search.text.trim()),
                      child: Text.rich(TextSpan(style: TextStyle(fontSize: 12, color: AppColors.muted), children: [
                        TextSpan(text: '${tr('No Match Found')} — '),
                        TextSpan(
                            text: '${tr('Add')} "${search.text.trim()}" ${tr('as new product')}',
                            style: const TextStyle(fontWeight: FontWeight.w600, color: _green))
                      ])),
                    ),
                  ),
                if (hidden.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.fromLTRB(14, 0, 14, 6),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                        color: _rose.withValues(alpha: .05), borderRadius: BorderRadius.circular(12), border: Border.all(color: _rose.withValues(alpha: .3))),
                    child: Row(children: [
                      Expanded(
                          child: Text(
                              '${hidden.length} ${tr('inactive match')}: ${hidden.take(2).map((p) => p['name']).join(', ')}${hidden.length > 2 ? '…' : ''}',
                              style: const TextStyle(fontSize: 12, color: _rose))),
                      TextButton(
                          onPressed: () => setState(() => status = 'inactive'),
                          style: TextButton.styleFrom(minimumSize: const Size(0, 30), foregroundColor: _rose),
                          child: Text(tr('Show'))),
                    ]),
                  ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
                  child: Row(children: [
                    for (final s in [('active', 'Active', all.length - off), ('inactive', 'Inactive', off), ('all', 'All', all.length)])
                      CountChip(s.$2, s.$3, on: status == s.$1, dark: true, onTap: () => setState(() => status = s.$1)),
                    Container(width: 1, height: 22, margin: const EdgeInsetsDirectional.only(end: 6), color: AppColors.border),
                    for (final e in _stockLabels.entries)
                      CountChip(e.value.$1, counts[e.key]!,
                          on: stock == e.key, tone: e.value.$2, onTap: () => setState(() => stock = stock == e.key ? 'all' : e.key)),
                  ]),
                ),
                Expanded(
                  child: list.isEmpty
                      ? (q.isEmpty ? EmptyState('No products yet') : const SizedBox())
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(14, 0, 14, 90),
                          itemCount: list.length + 1,
                          itemBuilder: (c, i) => i == list.length
                              ? Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Text('${tr('All products loaded')} · ${list.length}',
                                      textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: AppColors.muted)))
                              : _card(i, list[i], all, cats),
                        ),
                ),
              ]),
              if (selecting && picked.isNotEmpty)
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 14,
                  child: Panel(
                    margin: EdgeInsets.zero,
                    padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
                    child: Row(children: [
                      Expanded(child: Text('${picked.length} ${tr('selected')}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500))),
                      FilledButton.icon(
                          style: solidButton(AppColors.danger),
                          onPressed: _deletePicked,
                          icon: const Icon(Lucide.trash2, size: 15),
                          label: Text('${tr('Delete')} ${picked.length}')),
                    ]),
                  ),
                ),
            ]);
          },
        ),
      );
}

Future<bool> productForm(BuildContext context, List<_Row> all, List<_Row> cats, {_Row? editing, String name = ''}) async =>
    await pushSheet<bool>(context, (_) => _ProductForm(all, cats, editing, name)) == true;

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
        ok: 'Open existing product')) safeSet(() => _fill(same));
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
    if (l.isEmpty)
      return Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('✅ ${tr('A new product can be created.')}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: _green)));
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
                        message: '${p['name']} → ${cat['name']}', ok: 'Remove', tone: ConfirmTone.warning)) return;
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

class SuppliersScreen extends StatefulWidget {
  const SuppliersScreen({super.key});
  @override
  State<SuppliersScreen> createState() => _SuppliersScreenState();
}

class _SuppliersScreenState extends State<SuppliersScreen> {
  final _k = GlobalKey<AsyncBodyState>();
  String type = 'supplier', q = '';

  Future<void> _form([_Row? p]) async {
    if (await showDialog<bool>(context: context, builder: (_) => _PartyForm(p)) == true) _k.currentState?.reload();
  }

  Future<void> _delete(_Row p) async {
    if (!await confirm(context, 'Move party to Recycle Bin?',
        message: 'Linked ledger history is preserved. You can restore this party anytime from the Recycle Bin.',
        ok: 'Move to Bin',
        tone: ConfirmTone.warning,
        icon: Lucide.archiveRestore)) return;
    try {
      await softDelete('parties', '${p['id']}');
      toast('Moved to Recycle Bin');
      _k.currentState?.reload();
    } catch (e) {
      showActionError(e);
    }
  }

  Widget _row(int i, _Row p) {
    final muted = TextStyle(fontSize: 12, color: AppColors.muted);
    final t = _partyTypes[p['party_type']] ?? ('${p['party_type']}', null);
    Widget fact(IconData ic, dynamic v) => Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(ic, size: 12, color: AppColors.muted),
          const SizedBox(width: 4),
          Flexible(child: Text('$v', maxLines: 1, overflow: TextOverflow.ellipsis, style: muted))
        ]);
    return Padding(
      key: Key('party-row-$i'),
      padding: const EdgeInsets.fromLTRB(12, 11, 2, 11),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Flexible(
                  child: Text('${p['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500))),
              const SizedBox(width: 8),
              TonePill(tr(t.$1), t.$2 ?? AppColors.primary, filled: true)
            ]),
            if ('${p['phone'] ?? ''}${p['address'] ?? ''}'.isNotEmpty)
              Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Wrap(spacing: 12, runSpacing: 2, children: [
                    if ('${p['phone'] ?? ''}'.isNotEmpty) fact(Lucide.phone, p['phone']),
                    if ('${p['address'] ?? ''}'.isNotEmpty) fact(Lucide.mapPin, p['address'])
                  ])),
            Wrap(spacing: 12, children: [
              for (final x in [('opening_due', 'Opening Due', _amber), ('opening_advance', 'Advance', _green), ('opening_payable', 'Payable', _rose)])
                if (toNum(p[x.$1]) > 0)
                  Padding(padding: const EdgeInsets.only(top: 3), child: Text('${tr(x.$2)} ${sar(p[x.$1])}', style: TextStyle(fontSize: 12, color: x.$3))),
            ]),
          ]),
        ),
        IconButton(
            tooltip: tr('Edit'), visualDensity: VisualDensity.compact, icon: Icon(Lucide.pencil, size: 16, color: AppColors.muted), onPressed: () => _form(p)),
        if (AppSession.instance.access!.isAdmin)
          IconButton(
              tooltip: tr('Delete'),
              visualDensity: VisualDensity.compact,
              icon: Icon(Lucide.trash2, size: 16, color: AppColors.muted),
              onPressed: () => _delete(p)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => AsyncBody<List<_Row>>(
        key: _k,
        load: () async => rows(await db.from('parties').select().eq('is_deleted', false).order('name')),
        builder: (context, all, reload) {
          final list = all.where((p) => (type == 'all' || p['party_type'] == type) && '${p['name']} ${p['phone'] ?? ''}'.toLowerCase().contains(q)).toList();
          return ListView(padding: const EdgeInsets.fromLTRB(14, 10, 14, 90), children: [
            Panel(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Icon(Lucide.users, size: 16, color: AppColors.primary),
                  const SizedBox(width: 8),
                  Expanded(child: Text(tr('Parties'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
                  FilledButton.icon(
                      key: const Key('party-add'),
                      style: FilledButton.styleFrom(minimumSize: const Size(0, 38)),
                      onPressed: _form,
                      icon: const Icon(Lucide.plus, size: 16),
                      label: Text(tr('Add party'))),
                ]),
                const SizedBox(height: 14),
                TextField(
                    decoration: InputDecoration(prefixIcon: const Icon(Lucide.search, size: 16), hintText: tr('Search by name or phone…')),
                    onChanged: (v) => setState(() => q = v.trim().toLowerCase())),
                const SizedBox(height: 8),
                SelectBox(
                    value: type,
                    options: [('all', 'All types'), for (final e in _partyTypes.entries) (e.key, e.value.$1)],
                    onChanged: (v) => setState(() => type = v)),
                const SizedBox(height: 12),
                if (list.isEmpty)
                  Padding(
                      padding: const EdgeInsets.symmetric(vertical: 28),
                      child: Text(tr('No parties yet.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: AppColors.muted)))
                else
                  Container(
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
                    child: Column(children: [
                      for (final (i, p) in list.indexed) ...[if (i > 0) Divider(height: 1, color: AppColors.border), _row(i, p)]
                    ]),
                  ),
              ]),
            ),
          ]);
        },
      );
}

class _PartyForm extends StatefulWidget {
  final _Row? old;
  const _PartyForm(this.old);
  @override
  State<_PartyForm> createState() => _PartyFormState();
}

class _PartyFormState extends State<_PartyForm> {
  late final c = {
    for (final f in const ['name', 'phone', 'address', 'opening_due', 'opening_advance', 'opening_payable', 'opening_notes'])
      f: TextEditingController(text: '${widget.old?[f] ?? (const ['opening_due', 'opening_advance', 'opening_payable'].contains(f) ? '0' : '')}'),
  };
  late String type = '${widget.old?['party_type'] ?? 'supplier'}';
  bool busy = false;

  @override
  void dispose() {
    for (final x in c.values) {
      x.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    String? t(String f) => c[f]!.text.trim().isEmpty ? null : c[f]!.text.trim();
    double n(String f) => needNum(c[f]!.text, tr('Amount'));
    if (t('name') == null) return toast('Name required', error: true);
    final Map<String, dynamic> payload;
    try {
      payload = {
        'name': t('name'),
        'party_type': type,
        'phone': t('phone'),
        'address': t('address'),
        'opening_due': n('opening_due'),
        'opening_advance': n('opening_advance'),
        'opening_payable': n('opening_payable'),
        'opening_notes': t('opening_notes'),
      };
    } on InputError catch (err) {
      return toastError(err);
    }
    setState(() => busy = true);
    try {
      if (widget.old == null) {
        await db.from('parties').insert({...payload, 'created_by': AppSession.instance.user!.id});
      } else {
        await mustChange(db.from('parties').update(payload).eq('id', widget.old!['id']));
      }
      toast(widget.old == null ? 'Added' : 'Updated');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      showActionError(e);
      safeSet(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget f(String label, String k, {Key? key, String? hint, bool number = false, int lines = 1}) => Labeled(
          tr(label),
          child: TextField(
            key: key,
            controller: c[k],
            minLines: lines,
            maxLines: lines == 1 ? 1 : 4,
            keyboardType: number
                ? const TextInputType.numberWithOptions(decimal: true)
                : k == 'phone'
                    ? TextInputType.phone
                    : null,
            inputFormatters: number ? numInput : null,
            decoration: InputDecoration(hintText: hint),
          ),
        );
    return SheetDialog(
      title: Text(tr(widget.old == null ? 'New party' : 'Edit party')),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          f('Name', 'name', key: const Key('party-name'), hint: 'e.g. Bata Quraish'),
          Labeled(tr('Type'),
              child: SelectBox(value: type, options: [for (final e in _partyTypes.entries) (e.key, e.value.$1)], onChanged: (v) => setState(() => type = v))),
          f('Phone', 'phone', hint: '+966…'),
          f('Address', 'address'),
          BoxCard(title: 'Opening balance', soft: true, children: [
            f('Opening Due', 'opening_due', number: true),
            f('Opening Advance', 'opening_advance', number: true),
            f('Opening Payable', 'opening_payable', number: true),
            f('Opening Notes', 'opening_notes', lines: 2)
          ]),
        ]),
      ),
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('Cancel'))),
        FilledButton(key: const Key('party-save'), onPressed: busy ? null : _save, child: Text(tr(busy ? 'Saving…' : 'Save')))
      ],
    );
  }
}
