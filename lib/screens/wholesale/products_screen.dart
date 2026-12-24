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

part 'products_product_form.dart';
part 'products_categories.dart';
part 'products_suppliers.dart';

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
        message: 'They will be moved to the Recycle Bin. You can restore them later.', ok: 'Move to Recycle Bin', danger: true)) {
      return;
    }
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
            if (q.isNotEmpty) {
              list = [
                for (var s = 4; s > 0; s--)
                  for (final x in scored)
                    if (x.$2 == s) x.$1
              ];
            }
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
