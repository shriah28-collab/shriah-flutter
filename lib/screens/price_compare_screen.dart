// Port of src/routes/_app/price-compare.tsx + components/price-compare/* + lib/price-compare/queries.ts
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FileOptions;

import '../core/calc.dart';
import '../core/export_kit.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/rules.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/attachments.dart';
import '../ui/scanner.dart';
import '../ui/tutorial.dart';
import '../ui/widgets.dart';
import 'employees/wallet.dart' show addDaysYmd;
import 'package:url_launcher/url_launcher.dart';

const _pcCols = 'id,name,barcode,category,brand,unit,notes,image_url,sale_price,user_id,created_by_name,created_by_role,created_at';
const productImagesBucket = 'shop-product-images';

/// uploadProductImage / uploadAttachmentFile (public bucket shop-product-images).
Future<String> uploadProductFile(PickedFile f) async {
  final ext = f.ext == 'pdf' ? 'pdf' : 'jpg';
  final path = '${DateTime.now().millisecondsSinceEpoch}-${Random().nextInt(1 << 30).toRadixString(36)}.$ext';
  await db.storage.from(productImagesBucket).uploadBinary(path, f.bytes, fileOptions: FileOptions(contentType: ext == 'pdf' ? 'application/pdf' : 'image/jpeg', cacheControl: '31536000'));
  return db.storage.from(productImagesBucket).getPublicUrl(path);
}

class PriceCompareScreen extends StatefulWidget {
  const PriceCompareScreen({super.key});
  @override
  State<PriceCompareScreen> createState() => _PriceCompareScreenState();
}

class _PriceCompareScreenState extends State<PriceCompareScreen> {
  final a = AppSession.instance.access!;
  SdPerms? sd;
  EntryRules? rules;
  Map<String, dynamic>? product;
  String query = '';
  String? category;
  int reload = 0;
  String preset = 'all', cf = '', ct = '', supplier = '';

  @override
  void initState() {
    super.initState();
    Future.wait<dynamic>([salesDeliveryPerms(), myEntryRules()]).then((r) => safeSet(() {
          sd = r[0] as SdPerms;
          rules = r[1] as EntryRules;
        }));
  }

  bool _rule(String k) => rules == null || rules!.admin || rules!.module('price_compare')[k] != false;
  bool get canCreate => a.can('price_compare.create') && _rule('can_add');
  bool get canEdit => a.can('price_compare.edit') && _rule('can_edit');
  bool get canDel => a.can('price_compare.delete') && _rule('can_delete');

  @override
  Widget build(BuildContext context) {
    if (sd == null) return const Loading();
    if (!sd!.can('view_purchase_rate')) {
      return EmptyState('Price Compare shows purchase rates, so it is not available for your account.', icon: Icons.lock_outline);
    }
    return product == null ? _landing() : _detail();
  }

  // ---------------- landing ----------------
  Widget _landing() => Scaffold(
        backgroundColor: Colors.transparent,
        floatingActionButton: canCreate
            ? FloatingActionButton(heroTag: null, 
                key: const Key('pc-add-product'),
                onPressed: () async {
                  final p = await _productForm();
                  if (p != null) setState(() => product = p);
                },
                child: const Icon(Icons.add),
              )
            : null,
        body: AsyncBody<List<dynamic>>(
          key: ValueKey('$query|$category|$reload'),
          load: () async {
            var q = db.from('price_compare_products').select(_pcCols);
            final term = query.trim();
            if (term.isNotEmpty) q = q.or('name.ilike.%$term%,barcode.ilike.%$term%,brand.ilike.%$term%');
            if (category != null) q = q.eq('category', category!);
            final products = rows(await q.order('name', ascending: true).range(0, 199));
            final cats = rows(await db.from('price_compare_products').select('category').not('category', 'is', null).limit(2000))
                .map((r) => '${r['category']}').where((c) => c.isNotEmpty).toSet().toList()
              ..sort();
            final sums = await _summaries(products.map((p) => '${p['id']}').toList());
            return [products, cats, sums];
          },
          builder: (context, d, _) {
            final products = d[0] as List<Map<String, dynamic>>;
            final cats = d[1] as List<String>;
            final sums = d[2] as Map<String, Map<String, dynamic>>;
            return ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 90), children: [
              Panel(
                padding: const EdgeInsets.fromLTRB(14, 10, 10, 14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Expanded(child: Text(tr('Price Compare').toUpperCase(), style: TextStyle(fontSize: 11, letterSpacing: 1, fontWeight: FontWeight.w600, color: AppColors.muted))),
                    const TutorialButton('price_compare'),
                  ]),
                  Text(tr('Find & compare product prices'), style: TextStyle(fontFamily: UiPrefs.instance.displayFont, fontSize: 17, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 10),
                  TextFormField(
                    key: ValueKey('pc-q-$query'),
                    initialValue: query,
                    decoration: InputDecoration(prefixIcon: const Icon(Icons.search, size: 19), hintText: tr('Search by name or barcode...')),
                    onFieldSubmitted: (v) => setState(() => query = v),
                    onChanged: (v) {
                      query = v;
                    },
                    textInputAction: TextInputAction.search,
                  ),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const Key('pc-scan'),
                        onPressed: () async {
                          final code = await scanBarcode(context);
                          if (code != null) setState(() => query = code);
                        },
                        icon: const Icon(Icons.qr_code_scanner, size: 18),
                        label: Text(tr('Scan Barcode')),
                      ),
                    ),
                    if (canCreate) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: GradientButton('Add Product', icon: Icons.add, height: 46, onPressed: () async {
                          final p = await _productForm();
                          if (p != null) setState(() => product = p);
                        }),
                      ),
                    ],
                  ]),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(2, 12, 2, 2),
                child: Row(children: [
                  Expanded(child: Text(tr('All Products'), style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600))),
                  Text('${products.length} ${tr('items')}', style: TextStyle(fontSize: 11.5, color: AppColors.muted)),
                ]),
              ),
              const SizedBox(height: 6),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: Text(tr('All')), selected: category == null, onSelected: (_) => setState(() => category = null))),
                  for (final c in cats) Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: Text(c), selected: category == c, onSelected: (_) => setState(() => category = c))),
                ]),
              ),
              const SizedBox(height: 6),
              if (products.isEmpty)
                Container(
                  margin: const EdgeInsets.only(top: 6),
                  padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
                  child: CustomPaint(
                    painter: null,
                    child: Column(children: [
                      Container(width: 56, height: 56, decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.soft), child: Icon(Icons.inventory_2_outlined, color: AppColors.primary)),
                      const SizedBox(height: 10),
                      Text(tr(query.isEmpty ? 'No products available.' : 'No products match your search.'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
                      if (query.isEmpty) Text(tr('Tap the + button to add your first product.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: AppColors.muted)),
                    ]),
                  ),
                ),
              for (final p in products) _productCard(p, sums['${p['id']}']),
            ]);
          },
        ),
      );

  Future<Map<String, Map<String, dynamic>>> _summaries(List<String> ids) async {
    final out = <String, Map<String, dynamic>>{};
    if (ids.isEmpty) return out;
    final data = rows(await db.from('price_compare_records').select('product_id,purchase_price,supplier_name,market_name,record_date,user_id').inFilter('product_id', ids));
    final by = <String, List<Map<String, dynamic>>>{};
    for (final r in data) {
      by.putIfAbsent('${r['product_id']}', () => []).add(r);
    }
    for (final e in by.entries) {
      final rowsL = e.value;
      final prices = rowsL.map((r) => toNum(r['purchase_price']).toDouble()).where((p) => p > 0).toList();
      final suppliers = <String>{};
      var lastDate = '';
      var minPrice = double.infinity;
      final lowestRows = <Map>[];
      for (final r in rowsL) {
        final key = or(r['supplier_name'], or(r['market_name'], ''));
        if (key.isNotEmpty) suppliers.add(key);
        final rd = '${r['record_date'] ?? ''}';
        if (rd.compareTo(lastDate) > 0) lastDate = rd;
        final p = toNum(r['purchase_price']).toDouble();
        if (p > 0 && p < minPrice) {
          minPrice = p;
          lowestRows
            ..clear()
            ..add(r);
        } else if (p > 0 && p == minPrice) {
          lowestRows.add(r);
        }
      }
      var lowestDate = '';
      for (final r in lowestRows) {
        if ('${r['record_date']}'.compareTo(lowestDate) > 0) lowestDate = '${r['record_date']}';
      }
      final lr = lowestRows.firstOrNull;
      out[e.key] = {
        'lowest': prices.isEmpty ? 0 : prices.reduce(min),
        'companies': suppliers.length,
        'lastDate': lastDate,
        'records': rowsL.length,
        'lowestCompany': lr?['supplier_name'],
        'lowestMarket': lr?['market_name'],
        'lowestDate': lowestDate,
      };
    }
    return out;
  }

  Widget _productCard(Map<String, dynamic> p, Map<String, dynamic>? s) {
    final lowest = toNum(s?['lowest']);
    return Card(
      margin: const EdgeInsets.only(bottom: 6),
      child: ListTile(
        key: Key('pc-${p['id']}'),
        leading: p['image_url'] != null
            ? ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.network('${p['image_url']}', width: 48, height: 48, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Icons.inventory_2_outlined)))
            : const CircleAvatar(child: Icon(Icons.inventory_2_outlined)),
        title: Text('${p['name']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(lowest > 0
            ? '${or(s?['lowestCompany'], or(s?['lowestMarket'], '—'))} · ${or(s?['lowestDate'], '—')}'
            : tr('No price records yet.')),
        trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(tr('Lowest'), style: TextStyle(fontSize: 10, color: AppColors.muted)),
          Text(lowest > 0 ? sar(lowest) : '—', style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.success)),
        ]),
        onTap: () => setState(() => product = p),
      ),
    );
  }

  // ---------------- detail ----------------
  ({String? from, String? to}) get bounds {
    final today = riyadhToday();
    return switch (preset) {
      'today' => (from: today, to: today),
      'week' => (from: addDaysYmd(today, -6), to: today),
      'month' => (from: '${today.substring(0, 7)}-01', to: today),
      'custom' => (from: cf.isEmpty ? null : cf, to: ct.isEmpty ? null : ct),
      _ => (from: null, to: null),
    };
  }

  Widget _detail() {
    final p = product!;
    final b = bounds;
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: (canCreate || canEdit || canDel)
          ? FloatingActionButton(heroTag: null, 
              key: const Key('pc-actions'),
              onPressed: () async {
                final k = await showModalBottomSheet<String>(
                  context: context,
                  builder: (c) => SafeArea(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      if (canCreate) ListTile(leading: const Icon(Icons.add), title: Text(tr('Add Price Record')), onTap: () => Navigator.pop(c, 'add')),
                      if (canEdit) ListTile(leading: const Icon(Icons.edit), title: Text(tr('Edit Product')), onTap: () => Navigator.pop(c, 'edit')),
                      if (canDel) ListTile(leading: const Icon(Icons.delete_outline, color: AppColors.danger), title: Text(tr('Delete Product'), style: const TextStyle(color: AppColors.danger)), onTap: () => Navigator.pop(c, 'del')),
                    ]),
                  ),
                );
                if (k == 'add' && await _recordForm(null)) setState(() => reload++);
                if (k == 'edit') {
                  final np = await _productForm(editing: p);
                  if (np != null) setState(() { product = np; reload++; });
                }
                if (k == 'del') await _deleteProduct(p);
              },
              child: const Icon(Icons.more_horiz),
            )
          : null,
      body: AsyncBody<List<Map<String, dynamic>>>(
        key: ValueKey('${p['id']}|${b.from}|${b.to}|$supplier|$reload'),
        load: () async {
          var q = db.from('price_compare_records').select().eq('product_id', p['id']);
          if (b.from != null) q = q.gte('record_date', b.from!);
          if (b.to != null) q = q.lte('record_date', b.to!);
          if (supplier.isNotEmpty) q = q.ilike('supplier_name', supplier);
          return rows(await q.order('record_date', ascending: false).limit(2000));
        },
        builder: (context, recs, _) {
          final sorted = [...recs]..sort((x, y) => '${y['record_date']}'.compareTo('${x['record_date']}'));
          final prices = sorted.map((r) => toNum(r['purchase_price']).toDouble()).where((x) => x > 0).toList();
          final lowest = prices.isEmpty ? 0.0 : prices.reduce(min);
          final highest = prices.isEmpty ? 0.0 : prices.reduce(max);
          final currentSell = sorted.isEmpty ? 0 : toNum(sorted.first['selling_price']);
          final byPrice = [...recs]..sort((x, y) => toNum(x['purchase_price']).compareTo(toNum(y['purchase_price'])));
          final latest = sorted.firstOrNull;
          final lastUpdated = recs.fold<String>('', (acc, r) => '${r['record_date']}'.compareTo(acc) > 0 ? '${r['record_date']}' : acc);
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
                  'records': s,
                };
              }(),
          ]..sort((x, y) => ((x['lowest'] as num) == 0 ? double.infinity : x['lowest'] as num).compareTo((y['lowest'] as num) == 0 ? double.infinity : y['lowest'] as num));
          final asc = [...sorted.reversed];
          final hist = [
            for (var i = 0; i < asc.length; i++)
              () {
                final prev = i == 0 ? toNum(asc[i]['purchase_price']) : toNum(asc[i - 1]['purchase_price']);
                final cur = toNum(asc[i]['purchase_price']);
                return {...asc[i], 'prev': prev, 'delta': cur - prev, 'deltaPct': prev == 0 ? 0 : (cur - prev) / prev * 100};
              }(),
          ].reversed.toList();
          final safe = '${p['name']}'.replaceAll(RegExp(r'[^\w\-]+'), '_');
          Future<void> pdf() => sharePdf('price-compare-${safe.length > 40 ? safe.substring(0, 40) : safe}-${riyadhToday()}.pdf', [
                pdfHeader('Price Compare Report', subtitle: '${p['name']}'),
                pdfSummary([
                  ['Current purchase', 'SAR ${xMoney(latest?['purchase_price'])}'], ['Lowest', 'SAR ${xMoney(lowest)}'], ['Highest', 'SAR ${xMoney(highest)}'],
                  ['Average', 'SAR ${xMoney(prices.isEmpty ? 0 : prices.reduce((a, b) => a + b) / prices.length)}'], ['Records', '${recs.length}'], ['Current Sell', 'SAR ${xMoney(currentSell)}'],
                ]),
                pw.SizedBox(height: 10),
                ptext('Price Records', size: 12, bold: true),
                pdfTable(['Date', 'Market', 'Supplier', 'Purchase', 'Sell', 'Offer', 'Δ'], [
                  for (final r in hist) ['${r['record_date']}', '${r['market_name'] ?? '—'}', '${r['supplier_name'] ?? '—'}', xMoney(r['purchase_price']), r['selling_price'] == null ? '' : xMoney(r['selling_price']), r['offer_price'] == null ? '' : xMoney(r['offer_price']), xMoney(r['delta'])],
                ], right: {3, 4, 5, 6}),
                pw.SizedBox(height: 10),
                ptext('Suppliers', size: 12, bold: true),
                pdfTable(['Supplier', 'Last', 'Lowest', 'Highest', 'Average', 'Records', 'Last Date'], [
                  for (final x in supRows) ['${x['supplier']}', xMoney(x['last']), xMoney(x['lowest']), xMoney(x['highest']), xMoney(x['average']), '${x['count']}', '${x['lastDate']}'],
                ], right: {1, 2, 3, 4, 5}),
              ]);
          Future<void> xlsx() => shareExcel('price-compare-${safe.length > 40 ? safe.substring(0, 40) : safe}-${riyadhToday()}.xlsx', {
                'History': [
                  ['Date', 'Market', 'Supplier', 'Purchase', 'Selling', 'Offer', 'Previous Purchase', 'Δ SAR', 'Δ %', 'Notes'],
                  for (final r in hist)
                    [r['record_date'], r['market_name'] ?? '—', r['supplier_name'] ?? '—', toNum(r['purchase_price']), r['selling_price'] == null ? '' : toNum(r['selling_price']), r['offer_price'] == null ? '' : toNum(r['offer_price']), r['prev'], r['delta'], double.parse((r['deltaPct'] as num).toStringAsFixed(2)), r['notes'] ?? ''],
                ],
                'Suppliers': [
                  ['Supplier', 'Last Price', 'Lowest Price', 'Highest Price', 'Average Price', 'Records', 'Last Date'],
                  for (final x in supRows) [x['supplier'], x['last'], x['lowest'], x['highest'], double.parse((x['average'] as num).toStringAsFixed(2)), x['count'], x['lastDate']],
                ],
              });
          return ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 90), children: [
            if (recs.isNotEmpty && (rules?.canExport ?? true))
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                TextButton.icon(onPressed: () => pdf().catchError((e) => toastError(e)), icon: const Icon(Icons.picture_as_pdf_outlined, size: 18), label: Text(tr('Export PDF'))),
                TextButton.icon(onPressed: () => xlsx().catchError((e) => toastError(e)), icon: const Icon(Icons.table_chart_outlined, size: 18), label: Text(tr('Excel'))),
                IconButton(
                  key: const Key('pc-whatsapp'),
                  tooltip: tr('Share on WhatsApp'),
                  icon: const Icon(Icons.chat_outlined, color: Color(0xFF16A34A)),
                  onPressed: () {
                    String f(num v) => v.toStringAsFixed(2);
                    final avg = prices.isEmpty ? 0 : prices.reduce((a, b) => a + b) / prices.length;
                    final last = sorted.length > 1 ? toNum(sorted[1]['purchase_price']) : toNum(latest?['purchase_price']);
                    final top = supRows.take(5).toList().asMap().entries.map((e) => '${e.key + 1}. ${e.value['supplier']} — SAR ${f(e.value['lowest'] as num)} (avg ${f(e.value['average'] as num)})').join('\n');
                    final text = [
                      '*Price Compare — ${p['name']}*',
                      'Current: SAR ${f(toNum(latest?['purchase_price']))}  •  Last: SAR ${f(last)}',
                      'Low: SAR ${f(lowest)}  •  High: SAR ${f(highest)}  •  Avg: SAR ${f(avg)}',
                      'Records: ${recs.length}',
                      '',
                      '*Best Suppliers:*',
                      top.isEmpty ? '(no data)' : top,
                    ].join('\n');
                    launchUrl(Uri.parse('https://wa.me/?text=${Uri.encodeComponent(text)}'), mode: LaunchMode.externalApplication);
                  },
                ),
              ]),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Row(children: [
                  if (p['image_url'] != null)
                    ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.network('${p['image_url']}', width: 56, height: 56, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Icons.inventory_2_outlined)))
                  else
                    const CircleAvatar(radius: 26, child: Icon(Icons.inventory_2_outlined)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${p['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text([if (p['barcode'] != null) '${p['barcode']}', if (p['brand'] != null) '${p['brand']}'].join(' · '), style: TextStyle(fontSize: 11, color: AppColors.muted)),
                      Text(lastUpdated.isNotEmpty ? '${tr('Updated')} $lastUpdated' : tr('No records yet'), style: TextStyle(fontSize: 11, color: AppColors.muted)),
                    ]),
                  ),
                  TextButton(onPressed: () => setState(() => product = null), child: Text(tr('Change'))),
                ]),
              ),
            ),
            const SizedBox(height: 6),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final o in const [['today', 'Today'], ['week', 'Weekly'], ['month', 'Monthly'], ['custom', 'Custom'], ['all', 'All']])
                  Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: Text(tr(o[1])), selected: preset == o[0], onSelected: (_) => setState(() => preset = o[0]))),
                ActionChip(
                  avatar: const Icon(Icons.tune, size: 16),
                  label: Text(supplier.isEmpty ? tr('Filters') : supplier),
                  onPressed: () async {
                    final list = rows(await db.from('price_compare_records').select('supplier_name').not('supplier_name', 'is', null).limit(2000)).map((r) => '${r['supplier_name']}').toSet().toList()..sort();
                    if (!mounted) return;
                    final v = await showModalBottomSheet<String>(
                      context: this.context,
                      builder: (c) => SafeArea(
                        child: ListView(shrinkWrap: true, children: [
                          ListTile(title: Text(tr('All suppliers')), onTap: () => Navigator.pop(c, '')),
                          for (final s in list) ListTile(title: Text(s), onTap: () => Navigator.pop(c, s)),
                        ]),
                      ),
                    );
                    if (v != null) setState(() => supplier = v);
                  },
                ),
              ]),
            ),
            if (preset == 'custom')
              Row(children: [
                Expanded(child: OutlinedButton(onPressed: () async { final x = await pickDate(context, DateTime.now()); if (x != null) setState(() => cf = ymd(x)); }, child: Text(cf.isEmpty ? tr('From') : cf))),
                const SizedBox(width: 8),
                Expanded(child: OutlinedButton(onPressed: () async { final x = await pickDate(context, DateTime.now()); if (x != null) setState(() => ct = ymd(x)); }, child: Text(ct.isEmpty ? tr('To') : ct))),
              ]),
            const SizedBox(height: 6),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 6,
              mainAxisSpacing: 6,
              childAspectRatio: 1.7,
              children: [
                StatTile('Sale Price', currentSell != 0 ? currentSell : toNum(p['sale_price'])),
                _recStat('Latest Purchase', latest),
                _recStat('Lowest Purchase', byPrice.firstOrNull, color: AppColors.success, fallback: lowest),
                _recStat('Highest Purchase', byPrice.lastOrNull, color: AppColors.danger, fallback: highest),
              ],
            ),
            const SizedBox(height: 8),
            Row(children: [
              Text(tr('Suppliers'), style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(width: 6),
              Text(tr('Cheapest first'), style: TextStyle(fontSize: 11, color: AppColors.muted)),
            ]),
            if (recs.isEmpty) ...[
              EmptyState('No price records yet.'),
              if (canCreate) FilledButton(onPressed: () async { if (await _recordForm(null)) setState(() => reload++); }, child: Text(tr('Add Price Record'))),
            ],
            for (final s in supRows)
              Card(
                margin: const EdgeInsets.only(bottom: 6),
                child: ExpansionTile(
                  title: Text('${s['supplier']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text('${tr('Last')} ${sar(s['last'])} · ${tr('Avg')} ${num2(s['average'])} · ${s['count']} ${tr('records')}'),
                  trailing: Text(sar(s['lowest']), style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.success)),
                  children: [
                    for (final r in s['records'] as List<Map<String, dynamic>>)
                      ListTile(
                        dense: true,
                        leading: r['image_url'] != null
                            ? IconButton(icon: const Icon(Icons.receipt_long), onPressed: () => showSheet(context, (c) => Padding(padding: const EdgeInsets.all(12), child: AttachmentView('${r['image_url']}', bucket: productImagesBucket))))
                            : null,
                        title: Text('${r['record_date']} · ${sar(r['purchase_price'])}'),
                        subtitle: Text([
                          if (r['selling_price'] != null) '${tr('Sell')} ${num2(r['selling_price'])}',
                          if (r['offer_price'] != null) '${tr('Offer')} ${num2(r['offer_price'])}',
                          if ('${r['notes'] ?? ''}'.isNotEmpty) '${r['notes']}',
                        ].join(' · ')),
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          if (canEdit) IconButton(icon: const Icon(Icons.edit, size: 18), onPressed: () async { if (await _recordForm(r)) setState(() => reload++); }),
                          if (canDel) IconButton(icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.danger), onPressed: () => _deleteRecord(r)),
                        ]),
                      ),
                  ],
                ),
              ),
          ]);
        },
      ),
    );
  }

  Widget _recStat(String label, Map<String, dynamic>? r, {Color? color, double? fallback}) => Card(
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr(label), style: TextStyle(fontSize: 11, color: AppColors.muted)),
            Text(sar(r == null ? (fallback ?? 0) : r['purchase_price']), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: color)),
            if (r != null) Text('${or(r['supplier_name'], or(r['market_name'], '—'))} · ${r['record_date']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10, color: AppColors.muted)),
          ]),
        ),
      );

  Future<void> _deleteRecord(Map<String, dynamic> r) async {
    if (!await confirm(context, 'Delete this price record?', message: 'This action cannot be undone.', danger: true, ok: 'Delete')) return;
    try {
      if (!mounted || !await requireDeleteReason(context, 'price_compare_records', '${r['id']}', 'price_compare')) return;
      await db.from('price_compare_records').delete().eq('id', r['id']);
      toast('Record deleted');
      setState(() => reload++);
    } catch (e) {
      showActionError(e);
    }
  }

  Future<void> _deleteProduct(Map<String, dynamic> p) async {
    if (!await confirm(context, 'Delete this product?', message: 'All price records for this product will also be removed. This action cannot be undone.', danger: true, ok: 'Delete')) return;
    try {
      if (!mounted || !await requireDeleteReason(context, 'price_compare_products', '${p['id']}', 'price_compare')) return;
      await db.from('price_compare_products').delete().eq('id', p['id']);
      toast('Product deleted');
      setState(() => product = null);
    } catch (e) {
      showActionError(e);
    }
  }

  Future<bool> _recordForm(Map<String, dynamic>? record) async =>
      await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => _RecordForm('${product!['id']}', record))) == true;

  Future<Map<String, dynamic>?> _productForm({Map<String, dynamic>? editing}) =>
      Navigator.of(context).push<Map<String, dynamic>>(MaterialPageRoute(builder: (_) => _ProductForm(editing)));
}

class _RecordForm extends StatefulWidget {
  final String productId;
  final Map<String, dynamic>? record;
  const _RecordForm(this.productId, this.record);
  @override
  State<_RecordForm> createState() => _RecordFormState();
}

class _RecordFormState extends State<_RecordForm> {
  late String date = widget.record?['record_date']?.toString() ?? riyadhToday();
  late final market = TextEditingController(text: '${widget.record?['market_name'] ?? ''}');
  late final supplierC = TextEditingController(text: '${widget.record?['supplier_name'] ?? ''}');
  late final price = TextEditingController(text: widget.record == null ? '' : '${widget.record!['purchase_price']}');
  late final sell = TextEditingController(text: '${widget.record?['selling_price'] ?? ''}');
  late final offer = TextEditingController(text: '${widget.record?['offer_price'] ?? ''}');
  late final notes = TextEditingController(text: '${widget.record?['notes'] ?? ''}');
  late String? image = widget.record?['image_url']?.toString();
  bool saving = false;

  Future<void> _save() async {
    if ((double.tryParse(price.text) ?? 0) <= 0) return toast('Purchase price is required', error: true);
    setState(() => saving = true);
    final payload = {
      'product_id': widget.productId, 'record_date': date,
      'market_name': market.text.trim().isEmpty ? null : market.text.trim(),
      'supplier_name': supplierC.text.trim().isEmpty ? null : supplierC.text.trim(),
      'purchase_price': double.tryParse(price.text) ?? 0,
      'selling_price': sell.text.trim().isEmpty ? null : double.tryParse(sell.text),
      'offer_price': offer.text.trim().isEmpty ? null : double.tryParse(offer.text),
      'notes': notes.text.trim().isEmpty ? null : notes.text.trim(),
      'image_url': image,
    };
    try {
      if (widget.record != null) {
        await db.from('price_compare_records').update(payload).eq('id', widget.record!['id']).select().single();
      } else {
        await db.from('price_compare_records').insert({...payload, 'user_id': AppSession.instance.user!.id}).select().single();
      }
      toast(widget.record != null ? 'Record updated' : 'Record added');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (handleEntryRuleError(e)) {
        if (mounted) Navigator.pop(context, false);
      } else {
        toastError(e);
      }
    }
    if (mounted) setState(() => saving = false);
  }

  Widget _num(String l, TextEditingController c, {Key? key}) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        FieldLabel(l),
        TextField(key: key, controller: c, keyboardType: const TextInputType.numberWithOptions(decimal: true), inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))]),
      ]);

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr(widget.record != null ? 'Edit record' : 'Add Price Record'))),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          FieldLabel('Date'),
          OutlinedButton(onPressed: () async { final x = await pickDate(context, DateTime.parse(date)); if (x != null) setState(() => date = ymd(x)); }, child: Text(fmtDate(date))),
          FieldLabel('Market'),
          TextField(controller: market),
          FieldLabel('Supplier'),
          TextField(key: const Key('pr-supplier'), controller: supplierC),
          Row(children: [
            Expanded(child: _num('Purchase price', price, key: const Key('pr-price'))),
            const SizedBox(width: 8),
            Expanded(child: _num('Selling price', sell)),
            const SizedBox(width: 8),
            Expanded(child: _num('Offer price', offer)),
          ]),
          FieldLabel('Notes'),
          TextField(controller: notes, minLines: 2, maxLines: 4),
          FieldLabel('Photo'),
          OutlinedButton.icon(
            icon: const Icon(Icons.photo_camera_outlined),
            label: Text(image == null ? tr('Add photo') : tr('Change photo')),
            onPressed: () async {
              final f = await pickAttachment(context, allowPdf: false);
              if (f == null) return;
              try {
                final u = await uploadProductFile(f);
                setState(() => image = u);
                toast('Photo uploaded');
              } catch (e) {
                toastError(e);
              }
            },
          ),
          if (image != null) Padding(padding: const EdgeInsets.only(top: 8), child: Image.network(image!, height: 160)),
        ]),
        bottomNavigationBar: SafeArea(child: Padding(padding: const EdgeInsets.all(12), child: FilledButton(key: const Key('pr-save'), onPressed: saving ? null : _save, child: Text(tr(saving ? 'Saving…' : 'Save'))))),
      );
}

class _Block {
  String? id;
  String company = '', price = '', memoDate = riyadhToday();
  String? memoUrl;
  bool deleted = false;
}

class _ProductForm extends StatefulWidget {
  final Map<String, dynamic>? editing;
  const _ProductForm(this.editing);
  @override
  State<_ProductForm> createState() => _ProductFormState();
}

class _ProductFormState extends State<_ProductForm> {
  Map<String, dynamic>? get e => widget.editing;
  late final name = TextEditingController(text: '${e?['name'] ?? ''}');
  late final barcode = TextEditingController(text: '${e?['barcode'] ?? ''}');
  late final category = TextEditingController(text: '${e?['category'] ?? ''}');
  late final brand = TextEditingController(text: '${e?['brand'] ?? ''}');
  late final unit = TextEditingController(text: '${e?['unit'] ?? ''}');
  late final notes = TextEditingController(text: '${e?['notes'] ?? ''}');
  late final salePrice = TextEditingController(text: e?['sale_price'] == null ? '' : '${e!['sale_price']}');
  late String? image = e?['image_url']?.toString();
  final List<_Block> blocks = [];
  bool saving = false;

  @override
  void initState() {
    super.initState();
    if (e != null) {
      db.from('price_compare_records').select().eq('product_id', e!['id']).order('record_date', ascending: false).limit(2000).then((r) => safeSet(() {
            for (final x in rows(r)) {
              blocks.add(_Block()
                ..id = '${x['id']}'
                ..company = or(x['supplier_name'], '')
                ..price = '${x['purchase_price']}'
                ..memoDate = '${x['record_date']}'
                ..memoUrl = x['image_url']?.toString());
            }
          }));
    } else {
      blocks.add(_Block());
    }
  }

  Future<void> _save() async {
    final n = name.text.trim();
    if (n.isEmpty) return toast('Product name is required', error: true);
    for (final b in blocks.where((b) => !b.deleted)) {
      if (b.company.trim().isNotEmpty || (double.tryParse(b.price) ?? 0) > 0 || b.memoUrl != null) {
        if (b.company.trim().isEmpty) return toast('Company name is required for each purchase', error: true);
        if ((double.tryParse(b.price) ?? 0) <= 0) return toast('Purchase price is required for each purchase', error: true);
        if (b.memoDate.isEmpty) return toast('Memo date is required for each purchase', error: true);
      }
    }
    setState(() => saving = true);
    try {
      String? t(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
      final payload = {
        'name': n, 'barcode': t(barcode), 'category': t(category), 'brand': t(brand), 'unit': t(unit), 'notes': t(notes),
        'image_url': image, 'sale_price': salePrice.text.trim().isEmpty ? null : double.tryParse(salePrice.text),
      };
      final saved = e != null
          ? await db.from('price_compare_products').update(payload).eq('id', e!['id']).select(_pcCols).single()
          : await db.from('price_compare_products').insert({...payload, 'user_id': AppSession.instance.user!.id}).select(_pcCols).single();
      for (final b in blocks) {
        if (b.deleted) {
          if (b.id != null) await db.from('price_compare_records').delete().eq('id', b.id!);
          continue;
        }
        if (b.company.trim().isEmpty && (double.tryParse(b.price) ?? 0) <= 0 && b.memoUrl == null) continue;
        final rec = {
          'product_id': saved['id'], 'record_date': b.memoDate, 'market_name': null, 'supplier_name': b.company.trim().isEmpty ? null : b.company.trim(),
          'purchase_price': double.tryParse(b.price) ?? 0, 'selling_price': null, 'offer_price': null, 'notes': null, 'image_url': b.memoUrl,
        };
        if (b.id != null) {
          await db.from('price_compare_records').update(rec).eq('id', b.id!);
        } else {
          await db.from('price_compare_records').insert({...rec, 'user_id': AppSession.instance.user!.id});
        }
      }
      toast(e != null ? 'Product updated' : 'Product added');
      if (mounted) Navigator.pop(context, saved);
    } catch (err) {
      showActionError(err);
    }
    if (mounted) setState(() => saving = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr(e != null ? 'Edit Product' : 'Add Product'))),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          FieldLabel('Product name *'),
          TextField(key: const Key('pp-name'), controller: name),
          Text(tr('Include exact name and size; for cartons add pieces per carton (e.g. Pringles Original 40g*12Pcs)'), style: TextStyle(fontSize: 11, color: AppColors.muted)),
          Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [FieldLabel('Barcode'), TextField(controller: barcode)])),
            const SizedBox(width: 8),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [FieldLabel('Sale price'), TextField(controller: salePrice, keyboardType: const TextInputType.numberWithOptions(decimal: true))])),
          ]),
          Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [FieldLabel('Category'), TextField(controller: category)])),
            const SizedBox(width: 8),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [FieldLabel('Brand'), TextField(controller: brand)])),
            const SizedBox(width: 8),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [FieldLabel('Unit'), TextField(controller: unit)])),
          ]),
          FieldLabel('Notes'),
          TextField(controller: notes),
          FieldLabel('Product photo'),
          Row(children: [
            OutlinedButton.icon(
              icon: const Icon(Icons.photo_camera_outlined),
              label: Text(tr(image == null ? 'Add a product photo' : 'Change photo')),
              onPressed: () async {
                final f = await pickAttachment(context, allowPdf: false);
                if (f == null) return;
                try {
                  final u = await uploadProductFile(f);
                  setState(() => image = u);
                } catch (err) {
                  toastError(err);
                }
              },
            ),
            if (image != null) Padding(padding: const EdgeInsets.only(left: 8), child: Image.network(image!, width: 56, height: 56, fit: BoxFit.cover)),
          ]),
          const SizedBox(height: 12),
          Text(tr('Purchases'), style: const TextStyle(fontWeight: FontWeight.w700)),
          for (final b in blocks.where((b) => !b.deleted))
            Card(
              margin: const EdgeInsets.only(top: 6),
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Column(children: [
                  Row(children: [
                    Expanded(child: TextFormField(initialValue: b.company, decoration: InputDecoration(labelText: tr('Company name')), onChanged: (v) => b.company = v)),
                    IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => b.deleted = true)),
                  ]),
                  Row(children: [
                    Expanded(child: TextFormField(initialValue: b.price, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: tr('Purchase price')), onChanged: (v) => b.price = v)),
                    const SizedBox(width: 8),
                    Expanded(child: OutlinedButton(onPressed: () async { final x = await pickDate(context, DateTime.parse(b.memoDate)); if (x != null) setState(() => b.memoDate = ymd(x)); }, child: Text(b.memoDate))),
                  ]),
                  Row(children: [
                    TextButton.icon(
                      icon: const Icon(Icons.receipt_long, size: 18),
                      label: Text(tr(b.memoUrl == null ? 'Add memo' : 'Change memo')),
                      onPressed: () async {
                        final f = await pickAttachment(context);
                        if (f == null) return;
                        try {
                          final u = await uploadProductFile(f);
                          setState(() => b.memoUrl = u);
                        } catch (err) {
                          toastError(err);
                        }
                      },
                    ),
                    if (b.memoUrl != null) const Icon(Icons.check_circle, color: AppColors.success, size: 18),
                  ]),
                ]),
              ),
            ),
          TextButton.icon(onPressed: () => setState(() => blocks.add(_Block())), icon: const Icon(Icons.add), label: Text(tr('Add another purchase'))),
        ]),
        bottomNavigationBar: SafeArea(child: Padding(padding: const EdgeInsets.all(12), child: FilledButton(key: const Key('pp-save'), onPressed: saving ? null : _save, child: Text(tr(saving ? 'Saving…' : 'Save'))))),
      );
}
