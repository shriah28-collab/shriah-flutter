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

class ProductsScreen extends StatefulWidget {
  const ProductsScreen({super.key});
  @override
  State<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends State<ProductsScreen> {
  final _k = GlobalKey<AsyncBodyState>();
  String q = '', status = 'active', cat = 'all';

  Future<(List<Map<String, dynamic>>, List<Map<String, dynamic>>)> _load() async {
    final r = await Future.wait<dynamic>([
      fetchAllRows(() => db.from('shop_products_safe').select().eq('is_deleted', false).order('sort_order').order('name').order('id')),
      db.from('shop_categories').select().order('sort_order'),
    ]);
    return (rows(r[0]), rows(r[1]));
  }

  @override
  Widget build(BuildContext context) {
    final a = AppSession.instance.access!;
    final canEdit = a.isAdmin || a.isManager || a.can('wholesale.more_menu.products');
    return Scaffold(
      floatingActionButton: canEdit
          ? FloatingActionButton(heroTag: null, 
              key: const Key('prod-add'),
              onPressed: () async {
                final d = _k.currentState;
                final data = await _load();
                if (!context.mounted) return;
                if (await productForm(context, data.$1, data.$2)) d?.reload();
              },
              child: const Icon(Lucide.plus),
            )
          : null,
      body: AsyncBody<(List<Map<String, dynamic>>, List<Map<String, dynamic>>)>(
        key: _k,
        load: _load,
        builder: (context, d, reload) {
          final (all, cats) = d;
          final t = q.toLowerCase();
          final list = all.where((p) {
            final active = p['is_active'] != false;
            if (status == 'active' && !active) return false;
            if (status == 'inactive' && active) return false;
            if (status == 'low' && !(toNum(p['stock']) <= 0 || (toNum(p['min_stock']) > 0 && toNum(p['stock']) <= toNum(p['min_stock'])))) return false;
            if (cat != 'all' && p['category_id'] != cat && !((p['category_ids'] as List?)?.contains(cat) ?? false)) return false;
            return t.isEmpty || '${p['name']} ${p['name_ar'] ?? ''} ${p['item_code'] ?? ''} ${p['barcode'] ?? ''}'.toLowerCase().contains(t);
          }).toList();
          return Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: Row(children: [
                Expanded(child: TextField(decoration: InputDecoration(isDense: true, prefixIcon: const Icon(Lucide.search), hintText: tr('Search products, barcode…')), onChanged: (v) => setState(() => q = v.trim()))),
                if (canEdit)
                  PopupMenuButton<String>(
                    key: const Key('prod-menu'),
                    onSelected: (v) {
                      final names = {for (final c in cats) '${c['id']}': '${c['name']}'};
                      if (v == 'print') Navigator.push(context, MaterialPageRoute(builder: (_) => PrintProductListScreen(list, names)));
                      if (v == 'excel') exportProductsExcel(list, names);
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(value: 'print', child: Text(tr('Print Product List'))),
                      PopupMenuItem(value: 'excel', child: Text(tr('Export Products (Excel)'))),
                    ],
                  ),
              ]),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.all(8),
              child: Row(children: [
                for (final s in const [['active', 'Active'], ['inactive', 'Inactive'], ['low', 'Low stock'], ['all', 'All']])
                  Padding(padding: const EdgeInsets.only(right: 6), child: ChoicePill(label: Text(tr(s[1])), selected: status == s[0], onSelected: (_) => setState(() => status = s[0]))),
                DropdownButton<String>(
                  value: cat,
                  items: [
                    DropdownMenuItem(value: 'all', child: Text(tr('All categories'))),
                    for (final c in cats) DropdownMenuItem(value: '${c['id']}', child: Text('${c['name']}')),
                  ],
                  onChanged: (v) => setState(() => cat = v ?? 'all'),
                ),
              ]),
            ),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Align(alignment: Alignment.centerLeft, child: Text('${list.length} ${tr('products')}', style: TextStyle(color: AppColors.muted, fontSize: 12)))),
            Expanded(
              child: list.isEmpty
                  ? EmptyState('No products')
                  : ListView.builder(
                      padding: const EdgeInsets.only(bottom: 80),
                      itemCount: list.length,
                      itemBuilder: (c, i) {
                        final p = list[i];
                        final st = toNum(p['stock']);
                        return ListTile(
                          key: Key('prod-row-$i'),
                          leading: SizedBox(
                            width: 48,
                            height: 48,
                            child: p['image_url'] == null
                                ? const Icon(Lucide.package)
                                : ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.network('${p['image_url']}', fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Lucide.imageOff))),
                          ),
                          title: Text('${p['name']}', maxLines: 2, overflow: TextOverflow.ellipsis),
                          subtitle: Text('${sar(p['price'])}${p['purchase_price'] != null ? ' · ${tr('Buy')} ${num2(p['purchase_price'])}' : ''}${p['item_code'] != null ? ' · ${p['item_code']}' : ''}'),
                          trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                            Text(num2(st), style: TextStyle(fontWeight: FontWeight.w700, color: st <= 0 ? AppColors.danger : null)),
                            Text(tr('stock'), style: TextStyle(fontSize: 10, color: AppColors.muted)),
                          ]),
                          onTap: !canEdit
                              ? null
                              : () async {
                                  if (await productForm(context, all, cats, editing: p)) reload();
                                },
                        );
                      },
                    ),
            ),
          ]);
        },
      ),
    );
  }
}

Future<bool> productForm(BuildContext context, List<Map<String, dynamic>> all, List<Map<String, dynamic>> cats, {Map<String, dynamic>? editing}) async {
  final e = editing ?? {};
  TextEditingController c(String k, [String def = '']) => TextEditingController(text: e[k] == null ? def : '${e[k]}');
  final name = c('name'), nameAr = c('name_ar'), nameBn = c('name_bn'), desc = c('description');
  final code = c('item_code'), barcode = c('barcode');
  final price = c('price'), compare = c('compare_price'), cost = c('purchase_price'), tax = c('tax_rate', '15');
  final stock = c('stock', '0'), minStock = c('min_stock', '0'), sort = c('sort_order', '0');
  String? imageUrl = e['image_url']?.toString();
  final catIds = <String>{...((e['category_ids'] as List?) ?? []).map((x) => '$x'), if (e['category_id'] != null) '${e['category_id']}'};
  var visible = e['is_visible'] != false, active = e['is_active'] != false, featured = e['is_featured'] == true, showStock = e['show_stock'] != false;

  final ok = await pushSheet<bool>(context, (ctx) => StatefulBuilder(builder: (ctx, set) {
      Widget num(TextEditingController x, String l, {Key? key}) => Labeled(tr(l), child: TextField(key: key, controller: x, keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true), decoration: InputDecoration()));
      Future<void> save() async {
        final n = name.text.trim();
        if (n.isEmpty) return toast('Name required', error: true);
        final lc = n.toLowerCase(), cc = code.text.trim().toLowerCase(), bc = barcode.text.trim().toLowerCase();
        final dup = all.where((x) {
          if (editing != null && x['id'] == editing['id']) return false;
          final xn = '${x['name'] ?? ''}'.trim().toLowerCase(), xc = '${x['item_code'] ?? ''}'.trim().toLowerCase(), xb = '${x['barcode'] ?? ''}'.trim().toLowerCase();
          return xn == lc || (cc.isNotEmpty && (xc == cc || xb == cc)) || (bc.isNotEmpty && (xb == bc || xc == bc));
        }).firstOrNull;
        if (dup != null) {
          if (!await confirm(ctx, 'Possible duplicate', message: '${tr('A similar product already exists')}: ${dup['name']}', ok: 'Save anyway')) return;
        }
        String? t(TextEditingController x) => x.text.trim().isEmpty ? null : x.text.trim();
        final payload = {
          'name': n, 'name_bn': t(nameBn), 'name_ar': t(nameAr), 'description': t(desc), 'image_url': imageUrl,
          'gallery_image_urls': (e['gallery_image_urls'] as List?) ?? [],
          'item_code': t(code), 'barcode': t(barcode),
          'price': double.tryParse(price.text) ?? 0, 'compare_price': t(compare) == null ? null : double.tryParse(compare.text),
          'purchase_price': double.tryParse(cost.text) ?? 0, 'tax_rate': double.tryParse(tax.text) ?? 15, 'tax_inclusive': true,
          'stock': double.tryParse(stock.text) ?? 0, 'min_stock': double.tryParse(minStock.text) ?? 0,
          'category_id': catIds.isEmpty ? null : catIds.first, 'category_ids': catIds.toList(),
          'is_visible': visible, 'is_active': active, 'is_featured': featured, 'show_stock': showStock, 'sort_order': int.tryParse(sort.text) ?? 0,
        };
        try {
          if (editing == null) {
            await db.from('shop_products').insert(payload);
          } else {
            await db.from('shop_products').update(payload).eq('id', editing['id']);
          }
          toast(editing == null ? 'Product added' : 'Product updated');
          if (ctx.mounted) Navigator.pop(ctx, true);
        } catch (err) {
          showActionError(err);
        }
      }

      return Scaffold(
        appBar: SheetBar(title: Text(tr(editing == null ? 'Add product' : 'Edit product')), actions: [
          if (editing != null && AppSession.instance.access!.isAdmin)
            IconButton(
              icon: const Icon(Lucide.trash2),
              onPressed: () async {
                if (!await confirm(ctx, 'Move to Recycle Bin?', danger: true)) return;
                try {
                  await softDelete('shop_products', '${editing['id']}');
                  toast('Moved to Recycle Bin');
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } catch (err) {
                  showActionError(err);
                }
              },
            ),
        ]),
        body: ListView(padding: const EdgeInsets.all(14), children: [
          Center(
            child: InkWell(
              onTap: () async {
                final f = await pickAttachment(ctx, allowPdf: false);
                if (f == null) return;
                try {
                  final u = await uploadProductFile(f);
                  set(() => imageUrl = u);
                } catch (err) {
                  toastError(err);
                }
              },
              child: Container(
                width: 110,
                height: 110,
                decoration: BoxDecoration(border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(14)),
                child: imageUrl == null ? const Icon(Lucide.camera, size: 32) : ClipRRect(borderRadius: BorderRadius.circular(14), child: Image.network(imageUrl!, fit: BoxFit.cover)),
              ),
            ),
          ),
          Labeled(tr('Name *'), child: TextField(key: const Key('prod-name'), controller: name, decoration: InputDecoration())),
          Labeled(tr('Arabic name'), child: TextField(controller: nameAr, decoration: InputDecoration())),
          Labeled(tr('Bangla name'), child: TextField(controller: nameBn, decoration: InputDecoration())),
          Row(children: [Expanded(child: Labeled(tr('Item code'), child: TextField(controller: code, decoration: InputDecoration()))), const SizedBox(width: 8), Expanded(
                  child: Labeled(tr('Barcode'), child: TextField(
                    controller: barcode,
                    decoration: InputDecoration(
                      suffixIcon: IconButton(icon: const Icon(Lucide.scanLine), onPressed: () async { final c = await scanBarcode(context); if (c != null) barcode.text = c; }),
                    ),
                  )),
                )]),
          Row(children: [Expanded(child: num(price, 'Sale price', key: const Key('prod-price'))), const SizedBox(width: 8), Expanded(child: num(cost, 'Purchase price'))]),
          Row(children: [Expanded(child: num(compare, 'Compare price')), const SizedBox(width: 8), Expanded(child: num(tax, 'Tax rate %'))]),
          Row(children: [Expanded(child: num(stock, 'Stock')), const SizedBox(width: 8), Expanded(child: num(minStock, 'Min stock'))]),
          num(sort, 'Sort order'),
          Labeled(tr('Description'), child: TextField(controller: desc, maxLines: 3, decoration: InputDecoration())),
          const SizedBox(height: 8),
          FieldLabel('Categories'),
          Wrap(spacing: 6, children: [
            for (final cg in cats)
              ChoicePill(label: Text('${cg['name']}'), selected: catIds.contains('${cg['id']}'), onSelected: (v) => set(() => v ? catIds.add('${cg['id']}') : catIds.remove('${cg['id']}'))),
          ]),
          SwitchListTile(title: Text(tr('Active')), value: active, onChanged: (v) => set(() => active = v)),
          SwitchListTile(title: Text(tr('Visible on website')), value: visible, onChanged: (v) => set(() => visible = v)),
          SwitchListTile(title: Text(tr('Featured')), value: featured, onChanged: (v) => set(() => featured = v)),
          SwitchListTile(title: Text(tr('Show stock')), value: showStock, onChanged: (v) => set(() => showStock = v)),
          if (editing != null) TextButton(onPressed: () => showEditHistory(ctx, 'shop_products', '${editing['id']}'), child: Text(tr('Edit history'))),
        ]),
        bottomNavigationBar: SafeArea(child: Padding(padding: const EdgeInsets.all(12), child: FilledButton(key: const Key('prod-save'), onPressed: save, child: Text(tr('Save'))))),
      );
    }));
  return ok == true;
}

// ---------------- Categories ----------------
class CategoriesScreen extends StatelessWidget {
  const CategoriesScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final k = GlobalKey<AsyncBodyState>();
    return Scaffold(
      floatingActionButton: FloatingActionButton(heroTag: null, 
        onPressed: () async {
          if (await _catForm(context)) k.currentState?.reload();
        },
        child: const Icon(Lucide.plus),
      ),
      body: AsyncBody<(List<Map<String, dynamic>>, Map<String, int>)>(
        key: k,
        load: () async {
          final r = await Future.wait<dynamic>([
            db.from('shop_categories').select().order('sort_order'),
            db.from('shop_products_safe').select('category_id,category_ids').eq('is_deleted', false),
          ]);
          final counts = <String, int>{};
          for (final p in rows(r[1])) {
            final ids = {...((p['category_ids'] as List?) ?? []).map((x) => '$x'), if (p['category_id'] != null) '${p['category_id']}'};
            for (final id in ids) {
              counts[id] = (counts[id] ?? 0) + 1;
            }
          }
          return (rows(r[0]), counts);
        },
        builder: (context, d, reload) {
          final (list, counts) = d;
          if (list.isEmpty) return EmptyState('No categories');
          return ListView(padding: const EdgeInsets.only(bottom: 80), children: [
            for (var i = 0; i < list.length; i++)
              ListTile(
                title: Text('${list[i]['name']}', style: TextStyle(color: list[i]['is_active'] == false ? AppColors.muted : null)),
                subtitle: Text('${counts['${list[i]['id']}'] ?? 0} ${tr('products')}${list[i]['is_active'] == false ? ' · ${tr('Inactive')}' : ''}'),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (i > 0) IconButton(icon: const Icon(Lucide.arrowUp, size: 18), onPressed: () async {
                    await _swap(list[i], list[i - 1]);
                    reload();
                  }),
                  if (i < list.length - 1) IconButton(icon: const Icon(Lucide.arrowDown, size: 18), onPressed: () async {
                    await _swap(list[i], list[i + 1]);
                    reload();
                  }),
                ]),
                onTap: () async {
                  if (await _catForm(context, editing: list[i])) reload();
                },
              ),
          ]);
        },
      ),
    );
  }

  Future<void> _swap(Map a, Map b) async {
    try {
      await db.from('shop_categories').update({'sort_order': b['sort_order']}).eq('id', a['id']);
      await db.from('shop_categories').update({'sort_order': a['sort_order']}).eq('id', b['id']);
    } catch (e) {
      toastError(e);
    }
  }

  Future<bool> _catForm(BuildContext context, {Map<String, dynamic>? editing}) async {
    final e = editing ?? {};
    final name = TextEditingController(text: '${e['name'] ?? ''}'), ar = TextEditingController(text: '${e['name_ar'] ?? ''}'), bn = TextEditingController(text: '${e['name_bn'] ?? ''}');
    final icon = TextEditingController(text: '${e['icon'] ?? ''}'), slug = TextEditingController(text: '${e['slug'] ?? ''}'), sort = TextEditingController(text: '${e['sort_order'] ?? 0}');
    var active = e['is_active'] != false;
    final r = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => SheetDialog(
          title: Text(tr(editing == null ? 'Add category' : 'Edit category')),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Labeled(tr('Name *'), child: TextField(controller: name, decoration: InputDecoration())),
              Labeled(tr('Arabic name'), child: TextField(controller: ar, decoration: InputDecoration())),
              Labeled(tr('Bangla name'), child: TextField(controller: bn, decoration: InputDecoration())),
              Labeled(tr('Icon'), child: TextField(controller: icon, decoration: InputDecoration())),
              Labeled('Slug', child: TextField(controller: slug, decoration: InputDecoration())),
              Labeled(tr('Sort order'), child: TextField(controller: sort, keyboardType: TextInputType.number, decoration: InputDecoration())),
              SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr('Active')), value: active, onChanged: (v) => set(() => active = v)),
            ]),
          ),
          actions: [
            if (editing != null)
              TextButton(
                style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                onPressed: () async {
                  if (!await confirm(c, 'Delete category?', danger: true)) return;
                  try {
                    await db.from('shop_categories').delete().eq('id', editing['id']);
                    toast('Category deleted');
                    if (c.mounted) Navigator.pop(c, true);
                  } catch (err) {
                    toastError(err);
                  }
                },
                child: Text(tr('Delete')),
              ),
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel'))),
            FilledButton(
              onPressed: () async {
                if (name.text.trim().isEmpty) return toast('Name required', error: true);
                String? t(TextEditingController x) => x.text.trim().isEmpty ? null : x.text.trim();
                final payload = {'name': name.text.trim(), 'name_bn': t(bn), 'name_ar': t(ar), 'icon': t(icon), 'sort_order': int.tryParse(sort.text) ?? 0, 'is_active': active, 'slug': t(slug)?.toLowerCase()};
                try {
                  if (editing == null) {
                    await db.from('shop_categories').insert(payload);
                  } else {
                    await db.from('shop_categories').update(payload).eq('id', editing['id']);
                  }
                  toast('Saved');
                  if (c.mounted) Navigator.pop(c, true);
                } catch (err) {
                  toastError(err);
                }
              },
              child: Text(tr('Save')),
            ),
          ],
        ),
      ),
    );
    return r == true;
  }
}

// ---------------- Suppliers (PartyManager) ----------------
class SuppliersScreen extends StatefulWidget {
  const SuppliersScreen({super.key});
  @override
  State<SuppliersScreen> createState() => _SuppliersScreenState();
}

class _SuppliersScreenState extends State<SuppliersScreen> {
  final _k = GlobalKey<AsyncBodyState>();
  String type = 'supplier', q = '';
  static const _labels = {'customer': 'Customer', 'supplier': 'Supplier', 'mixed': 'Customer + Supplier'};

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: FloatingActionButton(heroTag: null, 
        key: const Key('party-add'),
        onPressed: () async {
          if (await _form()) _k.currentState?.reload();
        },
        child: const Icon(Lucide.plus),
      ),
      body: AsyncBody<List<Map<String, dynamic>>>(
        key: _k,
        load: () async => rows(await db.from('parties').select().eq('is_deleted', false).order('name')),
        builder: (context, all, reload) {
          final t = q.toLowerCase();
          final list = all.where((p) => (type == 'all' || p['party_type'] == type) && (t.isEmpty || '${p['name']} ${p['phone'] ?? ''}'.toLowerCase().contains(t))).toList();
          return Column(children: [
            Padding(padding: const EdgeInsets.fromLTRB(12, 10, 12, 0), child: TextField(decoration: InputDecoration(isDense: true, prefixIcon: const Icon(Lucide.search), hintText: tr('Search')), onChanged: (v) => setState(() => q = v.trim()))),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.all(8),
              child: Row(children: [
                for (final s in const ['all', 'supplier', 'customer', 'mixed'])
                  Padding(padding: const EdgeInsets.only(right: 6), child: ChoicePill(label: Text(tr(s == 'all' ? 'All' : _labels[s]!)), selected: type == s, onSelected: (_) => setState(() => type = s))),
              ]),
            ),
            Expanded(
              child: list.isEmpty
                  ? EmptyState('No parties')
                  : ListView(padding: const EdgeInsets.only(bottom: 80), children: [
                      for (final p in list)
                        ListTile(
                          title: Text('${p['name']}'),
                          subtitle: Text([tr(_labels[p['party_type']] ?? ''), if (p['phone'] != null) '${p['phone']}', if (p['address'] != null) '${p['address']}'].join(' · ')),
                          trailing: toNum(p['opening_payable']) > 0 ? Text(sar(p['opening_payable']), style: const TextStyle(color: AppColors.danger)) : null,
                          onTap: () async {
                            if (await _form(editing: p)) reload();
                          },
                        ),
                    ]),
            ),
          ]);
        },
      ),
    );
  }

  Future<bool> _form({Map<String, dynamic>? editing}) async {
    final e = editing ?? {};
    TextEditingController c(String k, [String d = '']) => TextEditingController(text: e[k] == null ? d : '${e[k]}');
    final name = c('name'), phone = c('phone'), address = c('address'), due = c('opening_due', '0'), adv = c('opening_advance', '0'), pay = c('opening_payable', '0'), notes = c('opening_notes');
    var pt = '${e['party_type'] ?? 'supplier'}';
    final r = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => SheetDialog(
          title: Text(tr(editing == null ? 'Add party' : 'Edit party')),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Labeled(tr('Name *'), child: TextField(key: const Key('party-name'), controller: name, decoration: InputDecoration())),
              Labeled(tr('Type'), child: DropdownButtonFormField<String>(icon: const Icon(Lucide.chevronDown, size: 16), isExpanded: true, 
                initialValue: pt,
                decoration: InputDecoration(),
                items: [for (final x in _labels.entries) DropdownMenuItem(value: x.key, child: Text(tr(x.value)))],
                onChanged: (v) => set(() => pt = v ?? pt),
              )),
              Labeled(tr('Mobile'), child: TextField(controller: phone, keyboardType: TextInputType.phone, decoration: InputDecoration())),
              Labeled(tr('Address'), child: TextField(controller: address, decoration: InputDecoration())),
              Labeled(tr('Opening due'), child: TextField(controller: due, keyboardType: TextInputType.number, decoration: InputDecoration())),
              Labeled(tr('Opening advance'), child: TextField(controller: adv, keyboardType: TextInputType.number, decoration: InputDecoration())),
              Labeled(tr('Opening payable'), child: TextField(controller: pay, keyboardType: TextInputType.number, decoration: InputDecoration())),
              Labeled(tr('Opening notes'), child: TextField(controller: notes, decoration: InputDecoration())),
            ]),
          ),
          actions: [
            if (editing != null && AppSession.instance.access!.isAdmin)
              TextButton(
                style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                onPressed: () async {
                  if (!await confirm(d, 'Delete party?', danger: true)) return;
                  try {
                    await softDelete('parties', '${editing['id']}');
                    if (d.mounted) Navigator.pop(d, true);
                  } catch (err) {
                    showActionError(err);
                  }
                },
                child: Text(tr('Delete')),
              ),
            TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr('Cancel'))),
            FilledButton(
              key: const Key('party-save'),
              onPressed: () async {
                if (name.text.trim().isEmpty) return toast('Name required', error: true);
                String? t(TextEditingController x) => x.text.trim().isEmpty ? null : x.text.trim();
                final payload = {
                  'name': name.text.trim(), 'party_type': pt, 'phone': t(phone), 'address': t(address),
                  'opening_due': double.tryParse(due.text) ?? 0, 'opening_advance': double.tryParse(adv.text) ?? 0, 'opening_payable': double.tryParse(pay.text) ?? 0, 'opening_notes': t(notes),
                };
                try {
                  if (editing == null) {
                    await db.from('parties').insert({...payload, 'created_by': AppSession.instance.user!.id});
                  } else {
                    await db.from('parties').update(payload).eq('id', editing['id']);
                  }
                  toast('Saved');
                  if (d.mounted) Navigator.pop(d, true);
                } catch (err) {
                  toastError(err);
                }
              },
              child: Text(tr('Save')),
            ),
          ],
        ),
      ),
    );
    return r == true;
  }
}
