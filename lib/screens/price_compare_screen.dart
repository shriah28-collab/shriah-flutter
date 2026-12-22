// Port of src/routes/_app/price-compare.tsx + components/price-compare/* + lib/price-compare/queries.ts (web 2026-12-13: cleaner list and
// product page, Company wording, companies from Purchase Tax, Add Another Company Price, editor + time, Back closes the product).
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FileOptions;

import '../core/calc.dart';
import '../core/company_dir.dart';
import '../core/export_kit.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/rules.dart';
import '../core/session.dart';
import '../core/log.dart';
import '../core/theme.dart';
import '../ui/attachments.dart';
import '../ui/scanner.dart';
import '../ui/share_card.dart';
import '../ui/tutorial.dart';
import '../ui/widgets.dart';
import 'employees/wallet.dart' show addDaysYmd;
import 'purchase_tax_screen.dart' show supplierForm;
import '../ui/offline_bar.dart';
import 'price_compare_import.dart';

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

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "2026-12-12" → "12 Dec".
String _shortDate(dynamic ymdv) {
  final v = '${ymdv ?? ''}';
  if (v.length < 10) return v.isEmpty ? '—' : v;
  final m = int.tryParse(v.substring(5, 7)) ?? 0;
  return '${v.substring(8, 10)} ${m >= 1 && m <= 12 ? _months[m - 1] : v.substring(5, 7)}';
}

/// ISO time → "11 Dec 4:20 PM" in Saudi time.
String _riyadhClock(dynamic iso) {
  final t = DateTime.tryParse('${iso ?? ''}')?.toUtc().add(const Duration(hours: 3));
  if (t == null) return '';
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '${t.day.toString().padLeft(2, '0')} ${_months[t.month - 1]} $h:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'AM' : 'PM'}';
}

/// Price Compare company names (old records) + Purchase Tax companies (listSuppliers).
Future<List<String>> pcCompanyNames() async {
  final set = <String>{};
  for (final r in rows(await db.from('price_compare_records').select('supplier_name').not('supplier_name', 'is', null).limit(2000))) {
    if ('${r['supplier_name'] ?? ''}'.isNotEmpty) set.add('${r['supplier_name']}');
  }
  try {
    for (final n in (await db.rpc('price_compare_company_names') as List? ?? [])) {
      final name = n is String ? n : (n is Map ? n['price_compare_company_names'] : null);
      if (name != null && '$name'.isNotEmpty) set.add('$name');
    }
  } catch (e, st) {
    logError('price compare company names', e, st);
  }
  return set.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
}

class _PriceCompareScreenState extends State<PriceCompareScreen> {
  final a = AppSession.instance.access!;
  SdPerms? sd;
  EntryRules? rules;
  Map<String, dynamic>? product;
  String query = '';
  String? category;
  int reload = 0;
  /// Last loaded product list, kept on screen while the list reloads (no "No price records" flash).
  List<dynamic>? _lastLanding;
  String preset = 'all', cf = '', ct = '', supplier = '';
  Map<String, String> people = {};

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

  bool _rule(String k) => rules == null || rules!.admin || rules!.module('price_compare')[k] != false;
  bool get canCreate => a.can('price_compare.create') && _rule('can_add');
  bool get canEdit => a.can('price_compare.edit') && _rule('can_edit');
  bool get canDel => a.can('price_compare.delete') && _rule('can_delete');

  void _open(Map<String, dynamic>? p) => setState(() {
        product = p;
        preset = 'all';
        supplier = '';
        cf = '';
        ct = '';
      });

  @override
  Widget build(BuildContext context) {
    if (sd == null) return const Loading();
    if (!sd!.can('view_purchase_rate')) {
      return EmptyState('Price Compare shows purchase rates, so it is not available for your account.', icon: Icons.lock_outline);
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
      Icon(Icons.person_outline, size: 12, color: AppColors.muted),
      const SizedBox(width: 3),
      Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.muted))),
    ]);
  }

  Future<void> _addCompany() async {
    if (await supplierForm(context, needsReason: false)) CompanyDirectory.instance.load(force: true);
  }

  Widget _menu(Map<String, dynamic>? p, {List<Map<String, dynamic>> recs = const [], Future<void> Function()? pdf, Future<void> Function()? xlsx, VoidCallback? wa}) {
    final has = p != null && recs.isNotEmpty && (rules?.canExport ?? true);
    return PopupMenuButton<String>(
      key: const Key('pc-menu'),
      icon: const Icon(Icons.more_vert),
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
            if (imported == true) setState(() => reload++);
          case 'company':
            await _addCompany();
          case 'refresh':
            setState(() => reload++);
        }
      },
      itemBuilder: (_) => [
        if (p != null) PopupMenuItem(value: 'pdf', enabled: has, child: ListTile(dense: true, leading: const Icon(Icons.picture_as_pdf_outlined), title: Text(tr('Export PDF')))),
        if (p != null) PopupMenuItem(value: 'xlsx', enabled: has, child: ListTile(dense: true, leading: const Icon(Icons.table_chart_outlined), title: Text(tr('Export Excel')))),
        if (p != null) PopupMenuItem(value: 'wa', enabled: has, child: ListTile(dense: true, leading: const Icon(Icons.share_outlined), title: Text(tr('Share on WhatsApp')))),
        if (p != null && canEdit) PopupMenuItem(value: 'edit', child: ListTile(dense: true, leading: const Icon(Icons.edit_outlined), title: Text(tr('Edit Product')))),
        if (p != null && canDel) PopupMenuItem(value: 'del', child: ListTile(dense: true, leading: const Icon(Icons.delete_outline, color: AppColors.danger), title: Text(tr('Delete Product'), style: const TextStyle(color: AppColors.danger)))),
        PopupMenuItem(value: 'import', child: ListTile(dense: true, leading: const Icon(Icons.receipt_long_outlined), title: Text(tr('Import from Invoice')))),
        PopupMenuItem(value: 'company', child: ListTile(dense: true, leading: const Icon(Icons.business_outlined), title: Text(tr('Add Company')))),
        PopupMenuItem(value: 'refresh', child: ListTile(dense: true, leading: const Icon(Icons.refresh), title: Text(tr('Refresh')))),
      ],
    );
  }

  Widget _thumb(dynamic url, double size, {double radius = 14, double icon = 20}) => ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Container(
          width: size,
          height: size,
          color: AppColors.soft,
          child: url != null && '$url'.isNotEmpty
              ? Image.network('$url', fit: BoxFit.cover, errorBuilder: (a, b, c) => Icon(Icons.inventory_2_outlined, size: icon, color: AppColors.muted))
              : Icon(Icons.inventory_2_outlined, size: icon, color: AppColors.muted),
        ),
      );

  // ---------------- landing ----------------
  Widget _landing() => Scaffold(
        backgroundColor: Colors.transparent,
        floatingActionButton: canCreate
            ? FloatingActionButton.extended(
                heroTag: null,
                key: const Key('pc-add-product'),
                onPressed: () async {
                  final p = await _productForm();
                  if (p != null) _open(p);
                },
                icon: const Icon(Icons.add),
                label: Text(tr('Add Product'), style: const TextStyle(fontWeight: FontWeight.w700)),
              )
            : null,
        body: AsyncBody<List<dynamic>>(
          key: ValueKey('$query|$category|$reload'),
          initialData: _lastLanding,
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
            _lastLanding = [products, cats, sums];
            return [products, cats, sums];
          },
          builder: (context, d, _) {
            final products = d[0] as List<Map<String, dynamic>>;
            final cats = d[1] as List<String>;
            final sums = d[2] as Map<String, Map<String, dynamic>>;
            return ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 96), children: [
              Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tr('Price Compare'), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.muted)),
                    Text(tr('Product prices'), style: TextStyle(fontFamily: UiPrefs.instance.displayFont, fontSize: 20, fontWeight: FontWeight.w700)),
                  ]),
                ),
                const TutorialButton('price_compare'),
                _menu(null),
              ]),
              const SizedBox(height: 10),
              TextFormField(
                key: ValueKey('pc-q-$query'),
                initialValue: query,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search, size: 19),
                  hintText: tr('Search by name or barcode…'),
                  suffixIcon: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Material(
                      color: AppColors.primary.withValues(alpha: .1),
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        key: const Key('pc-scan'),
                        borderRadius: BorderRadius.circular(12),
                        onTap: () async {
                          final code = await scanBarcode(context);
                          if (code != null) setState(() => query = code);
                        },
                        child: SizedBox(width: 36, height: 36, child: Icon(Icons.qr_code_scanner, size: 19, color: AppColors.primary)),
                      ),
                    ),
                  ),
                ),
                onFieldSubmitted: (v) => setState(() => query = v),
                onChanged: (v) => query = v,
                textInputAction: TextInputAction.search,
              ),
              if (cats.isNotEmpty) ...[
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(children: [
                    Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: Text(tr('All')), selected: category == null, onSelected: (_) => setState(() => category = null))),
                    for (final c in cats) Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: Text(c), selected: category == c, onSelected: (_) => setState(() => category = c))),
                  ]),
                ),
              ],
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
                child: Row(children: [
                  Expanded(child: Text('${tr(query.trim().isNotEmpty ? 'Results' : (category ?? 'All Products'))} · ${products.length}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700))),
                  Text(tr('Lowest purchase price'), style: TextStyle(fontSize: 11, color: AppColors.muted)),
                ]),
              ),
              if (products.isEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(24), border: Border.all(color: AppColors.border, width: 2)),
                  child: Column(children: [
                    Container(width: 72, height: 72, decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.primary.withValues(alpha: .1)), child: Icon(Icons.inventory_2_outlined, size: 32, color: AppColors.primary)),
                    const SizedBox(height: 12),
                    Text(tr(query.isNotEmpty || category != null ? 'No products found.' : 'No products available.'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                    const SizedBox(height: 4),
                    Text(tr(query.isNotEmpty || category != null ? 'Try a different search or add this product using the + button.' : 'Tap the + button to add your first product.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: AppColors.muted)),
                  ]),
                )
              else
                Container(
                  decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(20), border: Border.all(color: AppColors.border)),
                  clipBehavior: Clip.antiAlias,
                  child: Column(children: [
                    for (var i = 0; i < products.length; i++) ...[
                      if (i > 0) Divider(height: 1, color: AppColors.border),
                      _productRow(products[i], sums['${products[i]['id']}']),
                    ],
                  ]),
                ),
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
      var minPrice = double.infinity;
      final lowestRows = <Map>[];
      for (final r in e.value) {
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
      final lr = lowestRows.isEmpty ? null : lowestRows.first;
      out[e.key] = {'lowest': minPrice.isFinite ? minPrice : 0, 'lowestCompany': lr?['supplier_name'], 'lowestMarket': lr?['market_name'], 'lowestDate': lowestDate};
    }
    return out;
  }

  Widget _productRow(Map<String, dynamic> p, Map<String, dynamic>? s) {
    final lowest = toNum(s?['lowest']);
    final local = localName('${p['name']}');
    final company = or(s?['lowestCompany'], or(s?['lowestMarket'], ''));
    final date = '${s?['lowestDate'] ?? ''}';
    return InkWell(
      key: Key('pc-${p['id']}'),
      onTap: () => _open(p),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          _thumb(p['image_url'], 52),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${p['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              if (local.isNotEmpty && local != '${p['name']}') Text(local, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
              const SizedBox(height: 3),
              Row(children: [
                if (company.isNotEmpty) Flexible(child: Text(CompanyDirectory.instance.label(company), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: AppColors.muted))),
                if (date.isNotEmpty) Padding(padding: const EdgeInsets.only(left: 6), child: Text(_shortDate(date), style: TextStyle(fontSize: 11.5, color: AppColors.muted))),
                const SizedBox(width: 6),
                Flexible(child: _userTag(p['user_id'], name: p['created_by_name'])),
              ]),
            ]),
          ),
          const SizedBox(width: 8),
          lowest > 0
              ? Text.rich(TextSpan(children: [
                  TextSpan(text: 'SAR ', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: AppColors.muted)),
                  TextSpan(text: lowest.toStringAsFixed(2), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                ]))
              : SizedBox(width: 90, child: Text(tr('No price records yet.'), textAlign: TextAlign.right, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.muted))),
        ]),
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
      bottomNavigationBar: canCreate
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
                child: FilledButton.icon(
                  key: const Key('pc-add-record'),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                  onPressed: () async {
                    if (await _recordForm(null)) setState(() => reload++);
                  },
                  icon: const Icon(Icons.add),
                  label: Text(tr('Add Another Company Price'), style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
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
          final latest = sorted.isEmpty ? null : sorted.first;
          final lowestRow = byPrice.isEmpty ? null : byPrice.first;
          final highestRow = byPrice.isEmpty ? null : byPrice.last;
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
          final avg = prices.isEmpty ? 0.0 : prices.reduce((a, b) => a + b) / prices.length;
          final lastPurchase = sorted.length > 1 ? toNum(sorted[1]['purchase_price']) : toNum(latest?['purchase_price']);
          final safe = '${p['name']}'.replaceAll(RegExp(r'[^\w\-]+'), '_');
          final fileBase = 'price-compare-${safe.length > 40 ? safe.substring(0, 40) : safe}-${riyadhToday()}';
          Future<void> pdf() => sharePdf('$fileBase.pdf', [
                pdfHeader('Price Compare Report', subtitle: '${p['name']}'),
                pdfSummary([
                  ['Current', 'SAR ${xMoney(latest?['purchase_price'])}'], ['Last', 'SAR ${xMoney(lastPurchase)}'], ['Lowest', 'SAR ${xMoney(lowest)}'],
                  ['Highest', 'SAR ${xMoney(highest)}'], ['Avg', 'SAR ${xMoney(avg)}'], ['Records', '${recs.length}'], ['Current Sell', 'SAR ${xMoney(currentSell)}'],
                ]),
                pw.SizedBox(height: 10),
                ptext('Price Records', size: 12, bold: true),
                pdfTable(['Date', 'Market', 'Company', 'Purchase', 'Sell', 'Offer', 'Δ'], [
                  for (final r in hist) ['${r['record_date']}', '${r['market_name'] ?? '—'}', '${r['supplier_name'] ?? '—'}', xMoney(r['purchase_price']), r['selling_price'] == null ? '—' : xMoney(r['selling_price']), r['offer_price'] == null ? '—' : xMoney(r['offer_price']), xMoney(r['delta'])],
                ], right: {3, 4, 5, 6}),
                pw.SizedBox(height: 10),
                ptext('Companies (sorted by lowest price)', size: 12, bold: true),
                pdfTable(['Company', 'Last', 'Low', 'High', 'Avg', 'Records', 'Last Date'], [
                  for (final x in supRows) ['${x['supplier']}', xMoney(x['last']), xMoney(x['lowest']), xMoney(x['highest']), xMoney(x['average']), '${x['count']}', '${x['lastDate']}'],
                ], right: {1, 2, 3, 4, 5}),
              ]);
          Future<void> xlsx() => shareExcel('$fileBase.xlsx', {
                'History': [
                  ['Date', 'Market', 'Company', 'Purchase', 'Selling', 'Offer', 'Previous Purchase', 'Δ SAR', 'Δ %', 'Notes'],
                  for (final r in hist)
                    [r['record_date'], r['market_name'] ?? '—', r['supplier_name'] ?? '—', toNum(r['purchase_price']), r['selling_price'] == null ? '' : toNum(r['selling_price']), r['offer_price'] == null ? '' : toNum(r['offer_price']), r['prev'], r['delta'], double.parse((r['deltaPct'] as num).toStringAsFixed(2)), r['notes'] ?? ''],
                ],
                'Companies': [
                  ['Company', 'Last Price', 'Lowest Price', 'Highest Price', 'Average Price', 'Records', 'Last Date'],
                  for (final x in supRows) [x['supplier'], x['last'], x['lowest'], x['highest'], double.parse((x['average'] as num).toStringAsFixed(2)), x['count'], x['lastDate']],
                ],
              });
          void wa() {
            String f(num v) => v.toStringAsFixed(2);
            final caption = [
              '*Price Compare — ${p['name']}*',
              'Current: SAR ${f(toNum(latest?['purchase_price']))}  •  Last: SAR ${f(lastPurchase)}',
              'Low: SAR ${f(lowest)}  •  High: SAR ${f(highest)}  •  Avg: SAR ${f(avg)}',
              'Records: ${recs.length}',
            ].join('\n');
            shareCardImage(
              context,
              ShareCardData(
                title: 'Price Compare',
                subtitle: '${p['name']}',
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

          final filterCount = (preset != 'all' ? 1 : 0) + (supplier.isNotEmpty ? 1 : 0);
          final local = localName('${p['name']}');
          return ListView(padding: const EdgeInsets.fromLTRB(12, 4, 12, 16), children: [
            Row(children: [
              IconButton(key: const Key('pc-back'), tooltip: tr('Back to products'), icon: const Icon(Icons.arrow_back), onPressed: () => _open(null)),
              Expanded(child: Text(tr('Product Prices'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
              const TutorialButton('price_compare'),
              _menu(p, recs: recs, pdf: pdf, xlsx: xlsx, wa: wa),
            ]),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(22), border: Border.all(color: AppColors.border)),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                GestureDetector(
                  onTap: p['image_url'] == null ? null : () => showSheet(context, (c) => Padding(padding: const EdgeInsets.all(12), child: Image.network('${p['image_url']}'))),
                  child: _thumb(p['image_url'], 76, radius: 16, icon: 28),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(local.isEmpty ? '${p['name']}' : local, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, height: 1.2)),
                    if (local.isNotEmpty && local != '${p['name']}') Text('${p['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                    const SizedBox(height: 8),
                    Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: .1), borderRadius: BorderRadius.circular(8)),
                        child: Text.rich(TextSpan(style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.primary), children: [
                          TextSpan(text: '${tr('Sale')} '),
                          TextSpan(text: sar(currentSell != 0 ? currentSell : toNum(p['sale_price'])), style: const TextStyle(fontWeight: FontWeight.w800)),
                        ])),
                      ),
                      _userTag(p['user_id'], name: p['created_by_name']),
                    ]),
                    const SizedBox(height: 6),
                    Row(children: [
                      Flexible(child: Text(lastUpdated.isNotEmpty ? '${tr('Updated')} ${_shortDate(lastUpdated)}' : tr('No price records yet.'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: AppColors.muted))),
                      if ('${p['barcode'] ?? ''}'.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Icon(Icons.sell_outlined, size: 12, color: AppColors.muted),
                        const SizedBox(width: 3),
                        Flexible(child: Text('${p['barcode']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: AppColors.muted))),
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
                              Icon(Icons.edit_outlined, size: 13, color: AppColors.primary),
                              const SizedBox(width: 4),
                              Text(tr('Edit Full Product'), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.primary)),
                            ]),
                          ),
                        ),
                    ]),
                  ]),
                ),
              ]),
            ),
            const SizedBox(height: 12),
            Container(
              decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(20), border: Border.all(color: AppColors.border)),
              child: IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _priceStat('Lowest', lowest, lowestRow == null ? '—' : CompanyDirectory.instance.label(or(lowestRow['supplier_name'], or(lowestRow['market_name'], ''))), icon: Icons.arrow_downward, color: const Color(0xFF059669)),
                  VerticalDivider(width: 1, color: AppColors.border),
                  _priceStat('Latest', toNum(latest?['purchase_price']), latest == null ? '—' : _shortDate(latest['record_date'])),
                  VerticalDivider(width: 1, color: AppColors.border),
                  _priceStat('Highest', highest, highestRow == null ? '—' : CompanyDirectory.instance.label(or(highestRow['supplier_name'], or(highestRow['market_name'], ''))), icon: Icons.arrow_upward, color: const Color(0xFFDC2626)),
                ]),
              ),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(16)),
                  child: Row(children: [
                    for (final o in const [['today', 'Today'], ['week', 'Week'], ['month', 'Month'], ['custom', 'Custom'], ['all', 'All']])
                      Expanded(
                        child: GestureDetector(
                          onTap: () => setState(() => preset = o[0]),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(color: preset == o[0] ? AppColors.card : null, borderRadius: BorderRadius.circular(12), boxShadow: preset == o[0] ? softShadow() : null),
                            child: Text(tr(o[1]), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: preset == o[0] ? null : AppColors.muted)),
                          ),
                        ),
                      ),
                  ]),
                ),
              ),
              const SizedBox(width: 8),
              Badge(
                isLabelVisible: filterCount > 0,
                label: Text('$filterCount'),
                child: Material(
                  color: supplier.isNotEmpty ? AppColors.primary.withValues(alpha: .1) : AppColors.card,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: supplier.isNotEmpty ? AppColors.primary : AppColors.border)),
                  child: InkWell(
                    key: const Key('pc-filters'),
                    borderRadius: BorderRadius.circular(16),
                    onTap: _filters,
                    child: SizedBox(width: 44, height: 44, child: Icon(Icons.tune, size: 18, color: supplier.isNotEmpty ? AppColors.primary : null)),
                  ),
                ),
              ),
            ]),
            if (preset == 'custom') ...[
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: OutlinedButton(onPressed: () async { final x = await pickDate(context, DateTime.now()); if (x != null) setState(() => cf = ymd(x)); }, child: Text(cf.isEmpty ? tr('From') : cf))),
                const SizedBox(width: 8),
                Expanded(child: OutlinedButton(onPressed: () async { final x = await pickDate(context, DateTime.now()); if (x != null) setState(() => ct = ymd(x)); }, child: Text(ct.isEmpty ? tr('To') : ct))),
              ]),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(child: Text(tr('Companies'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700))),
                Text(tr('Cheapest first'), style: TextStyle(fontSize: 11, color: AppColors.muted)),
              ]),
            ),
            if (byPrice.isEmpty)
              Container(
                padding: const EdgeInsets.all(32),
                decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(20), border: Border.all(color: AppColors.border)),
                child: Column(children: [
                  Icon(Icons.image_outlined, size: 32, color: AppColors.muted.withValues(alpha: .5)),
                  const SizedBox(height: 8),
                  Text(tr('No price records yet.'), style: TextStyle(fontSize: 13, color: AppColors.muted)),
                ]),
              )
            else
              Container(
                decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(20), border: Border.all(color: AppColors.border)),
                clipBehavior: Clip.antiAlias,
                child: Column(children: [
                  for (var i = 0; i < byPrice.length; i++) ...[
                    if (i > 0) Divider(height: 1, color: AppColors.border),
                    _companyRow(byPrice[i], i + 1, toNum(byPrice.first['purchase_price'])),
                  ],
                ]),
              ),
          ]);
        },
      ),
    );
  }

  Widget _priceStat(String label, num value, String sub, {IconData? icon, Color? color}) => Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              if (icon != null) Icon(icon, size: 12, color: AppColors.muted),
              Flexible(child: Text(tr(label), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.muted))),
            ]),
            const SizedBox(height: 4),
            Text(value != 0 ? value.toStringAsFixed(2) : '—', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: color)),
            const SizedBox(height: 2),
            Text(sub.isEmpty ? '—' : sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, color: AppColors.muted)),
          ]),
        ),
      );

  Widget _companyRow(Map<String, dynamic> r, int rank, num best) {
    final price = toNum(r['purchase_price']);
    final isBest = rank == 1 || price == best;
    final editor = r['updated_by'] == null ? '' : (people['${r['updated_by']}'] ?? '');
    final img = '${r['image_url'] ?? ''}';
    final isPdf = RegExp(r'\.pdf($|\?)', caseSensitive: false).hasMatch(img);
    return Padding(
      key: Key('pc-rec-${r['id']}'),
      padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 32,
          height: 32,
          margin: const EdgeInsets.only(top: 2),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: isBest ? const Color(0x1A10B981) : AppColors.soft, borderRadius: BorderRadius.circular(10)),
          child: Text('$rank', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: isBest ? const Color(0xFF059669) : AppColors.muted)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            CompanyName(or(r['supplier_name'], or(r['market_name'], '')), trailing: _userTag(r['user_id'])),
            const SizedBox(height: 4),
            Row(children: [
              Text(_shortDate(r['record_date']), style: TextStyle(fontSize: 11.5, color: AppColors.muted)),
              offlineTagFor(r, padding: const EdgeInsets.only(left: 6)),
              if (editor.isNotEmpty) ...[
                Container(width: 3, height: 3, margin: const EdgeInsets.symmetric(horizontal: 6), decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.muted.withValues(alpha: .5))),
                const Icon(Icons.edit, size: 12, color: Color(0xFFB45309)),
                const SizedBox(width: 3),
                Flexible(child: Text('$editor${r['updated_at'] != null ? ' · ${_riyadhClock(r['updated_at'])}' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Color(0xFFB45309)))),
              ],
            ]),
            if ('${r['notes'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text('${r['notes']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: AppColors.muted))),
            if (img.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: GestureDetector(
                  onTap: () => showSheet(context, (c) => Padding(padding: const EdgeInsets.all(12), child: AttachmentView(img, bucket: productImagesBucket))),
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(8), border: Border.all(color: AppColors.border)),
                    clipBehavior: Clip.antiAlias,
                    child: isPdf ? Icon(Icons.insert_drive_file_outlined, size: 18, color: AppColors.muted) : Image.network(img, fit: BoxFit.cover, errorBuilder: (a, b, c) => Icon(Icons.image_outlined, size: 18, color: AppColors.muted)),
                  ),
                ),
              ),
          ]),
        ),
        const SizedBox(width: 8),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text.rich(TextSpan(children: [
            TextSpan(text: 'SAR ', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: AppColors.muted)),
            TextSpan(text: price.toStringAsFixed(2), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          ])),
          const SizedBox(height: 4),
          isBest
              ? Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(color: const Color(0x1A10B981), borderRadius: BorderRadius.circular(999)),
                  child: Text(tr('Best price'), style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFF059669))),
                )
              : Text('+${(price - best).toStringAsFixed(2)}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFFDC2626))),
        ]),
        if (canEdit || canDel)
          PopupMenuButton<String>(
            icon: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(12)),
              child: const Icon(Icons.more_vert, size: 22),
            ),
            padding: EdgeInsets.zero,
            onSelected: (k) async {
              if (k == 'edit' && await _recordForm(r)) setState(() => reload++);
              if (k == 'del') await _deleteRecord(r);
            },
            itemBuilder: (_) => [
              if (canEdit) PopupMenuItem(value: 'edit', child: ListTile(dense: true, leading: const Icon(Icons.edit_outlined), title: Text(tr('Edit')))),
              if (canDel) PopupMenuItem(value: 'del', child: ListTile(dense: true, leading: const Icon(Icons.delete_outline, color: AppColors.danger), title: Text(tr('Delete'), style: const TextStyle(color: AppColors.danger)))),
            ],
          )
        else
          const SizedBox(width: 8),
      ]),
    );
  }

  Future<void> _filters() async {
    final names = await pcCompanyNames().catchError((Object e) => <String>[]);
    if (!mounted) return;
    var v = supplier;
    await showSheet(
      context,
      (c) => StatefulBuilder(
        builder: (c, set) => Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.of(c).viewInsets.bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(tr('Filters'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            Text(tr('Company'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.muted)),
            const SizedBox(height: 6),
            CompanyField(value: v, onChanged: (x) => v = x, placeholder: 'All companies', allowClear: true, extra: names),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () {
                    setState(() {
                      supplier = '';
                      preset = 'all';
                    });
                    Navigator.pop(c);
                  },
                  child: Text(tr('Reset')),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: () {
                    setState(() => supplier = v.trim());
                    Navigator.pop(c);
                  },
                  child: Text(tr('Apply')),
                ),
              ),
            ]),
          ]),
        ),
      ),
    );
  }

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
      _dropFromLanding(p['id']);
      _open(null);
      setState(() => reload++);
    } catch (e) {
      showActionError(e);
    }
  }

  Future<bool> _recordForm(Map<String, dynamic>? record) async =>
      await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => _RecordForm('${product!['id']}', record))) == true;

  Future<Map<String, dynamic>?> _productForm({Map<String, dynamic>? editing}) =>
      Navigator.of(context).push<Map<String, dynamic>>(MaterialPageRoute(builder: (_) => _ProductForm(editing, canDelete: canDel)));

  void _dropFromLanding(dynamic id) {
    final l = _lastLanding;
    if (l == null) return;
    _lastLanding = [(l[0] as List).where((x) => x['id'] != id).toList(), l[1], l[2]];
  }

  /// Edit Full Product: saved → show the product again; deleted → back to the list at once.
  Future<void> _editProduct(Map<String, dynamic> p) async {
    final np = await _productForm(editing: p);
    if (np == null) return;
    if (np['_deleted'] == true) {
      _dropFromLanding(p['id']);
      _open(null);
      setState(() => reload++);
      return;
    }
    setState(() { product = np; reload++; });
  }
}

/// Add Another Company Price / Edit Company Price (web record-form-dialog.tsx): Company, Purchase Price, Memo Date, Memo.
class _RecordForm extends StatefulWidget {
  final String productId;
  final Map<String, dynamic>? record;
  const _RecordForm(this.productId, this.record);
  @override
  State<_RecordForm> createState() => _RecordFormState();
}

class _RecordFormState extends State<_RecordForm> {
  Map<String, dynamic>? get r => widget.record;
  late String company = '${r?['supplier_name'] ?? ''}';
  late String date = r?['record_date']?.toString() ?? riyadhToday();
  late final price = TextEditingController(text: r == null || toNum(r!['purchase_price']) == 0 ? '' : '${r!['purchase_price']}');
  late String? memo = r?['image_url']?.toString();
  List<String> names = [];
  bool saving = false, uploading = false;

  @override
  void initState() {
    super.initState();
    pcCompanyNames().then((v) => safeSet(() => names = v), onError: (Object e, StackTrace st) => logError('pc names', e, st));
  }

  Future<void> _save() async {
    if (company.trim().isEmpty) return toast('Company name is required', error: true);
    if ((double.tryParse(price.text) ?? 0) <= 0) return toast('Purchase price is required', error: true);
    if (date.isEmpty) return toast('Invoice date is required', error: true);
    setState(() => saving = true);
    // Fields not shown here (market, selling, offer, notes) are kept as they were on old records.
    final payload = {
      'product_id': widget.productId, 'record_date': date,
      'market_name': r?['market_name'], 'supplier_name': company.trim(),
      'purchase_price': double.tryParse(price.text) ?? 0,
      'selling_price': r?['selling_price'], 'offer_price': r?['offer_price'], 'notes': r?['notes'],
      'image_url': (memo ?? '').isEmpty ? null : memo,
    };
    try {
      if (r != null) {
        await db.from('price_compare_records').update(payload).eq('id', r!['id']).select().single();
      } else {
        await db.from('price_compare_records').insert({...payload, 'user_id': AppSession.instance.user!.id}).select().single();
      }
      toast(r != null ? 'Company price updated' : 'Company price added');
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

  @override
  Widget build(BuildContext context) {
    final isPdf = RegExp(r'\.pdf(\?|$)', caseSensitive: false).hasMatch(memo ?? '');
    return Scaffold(
      appBar: AppBar(title: Text(tr(r != null ? 'Edit Company Price' : 'Add Another Company Price'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        FieldLabel('Company Name *'),
        CompanyField(
          fieldKey: const Key('pr-supplier'),
          value: company,
          onChanged: (v) => company = v,
          extra: names,
          onAddNew: () async {
            if (await supplierForm(context, needsReason: false)) {
              await CompanyDirectory.instance.load(force: true);
            }
          },
        ),
        const SizedBox(height: 4),
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              FieldLabel('Purchase Price *'),
              TextField(key: const Key('pr-price'), controller: price, keyboardType: const TextInputType.numberWithOptions(decimal: true), inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))], decoration: const InputDecoration(hintText: '0.00')),
            ]),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              FieldLabel('Invoice Date *'),
              OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: () async {
                  final x = await pickDate(context, DateTime.tryParse(date) ?? DateTime.now());
                  if (x != null) setState(() => date = ymd(x));
                },
                child: Text(fmtDate(date)),
              ),
            ]),
          ),
        ]),
        FieldLabel('Memo (Image or PDF)'),
        if ((memo ?? '').isNotEmpty)
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
            child: Row(children: [
              GestureDetector(
                onTap: () => showSheet(context, (c) => Padding(padding: const EdgeInsets.all(12), child: AttachmentView(memo!, bucket: productImagesBucket))),
                child: Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(8)),
                  clipBehavior: Clip.antiAlias,
                  child: isPdf ? Icon(Icons.description_outlined, color: AppColors.muted) : Image.network(memo!, fit: BoxFit.cover, errorBuilder: (a, b, c) => Icon(Icons.image_outlined, color: AppColors.muted)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(child: Text(tr(isPdf ? 'View PDF' : 'Attached'), style: TextStyle(fontSize: 12, color: AppColors.muted))),
              IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => memo = null)),
            ]),
          )
        else
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: uploading
                ? null
                : () async {
                    final f = await pickAttachment(context);
                    if (f == null) return;
                    setState(() => uploading = true);
                    try {
                      final u = await uploadProductFile(f);
                      safeSet(() => memo = u);
                    } catch (e) {
                      toastError(e);
                    }
                    safeSet(() => uploading = false);
                  },
            child: Container(
              height: 80,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border, width: 2)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                uploading ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : Icon(Icons.photo_camera_outlined, size: 18, color: AppColors.muted),
                const SizedBox(width: 8),
                Text(tr(uploading ? 'Uploading…' : 'Attach image or PDF'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
              ]),
            ),
          ),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Expanded(child: OutlinedButton(onPressed: saving ? null : () => Navigator.pop(context, false), child: Text(tr('Cancel')))),
            const SizedBox(width: 8),
            Expanded(child: FilledButton(key: const Key('pr-save'), onPressed: saving || uploading ? null : _save, child: Text(tr(saving ? 'Saving…' : (r != null ? 'Update' : 'Save'))))),
          ]),
        ),
      ),
    );
  }
}

class _Block {
  String? id;
  String company = '', price = '', memoDate = riyadhToday();
  String? memoUrl;
  bool deleted = false;
}

class _ProductForm extends StatefulWidget {
  final Map<String, dynamic>? editing;
  final bool canDelete;
  const _ProductForm(this.editing, {this.canDelete = false});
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
  List<String> names = [];
  bool saving = false;

  @override
  void initState() {
    super.initState();
    pcCompanyNames().then((v) => safeSet(() => names = v), onError: (Object e, StackTrace st) => logError('pc names', e, st));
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

  /// Delete the product from the edit screen; pops with a marker so the list goes back at once.
  Future<void> _delete() async {
    final id = e?['id'];
    if (id == null) return;
    if (!await confirm(context, 'Delete this product?', message: 'All price records for this product will also be removed. This action cannot be undone.', danger: true, ok: 'Delete')) return;
    try {
      if (!mounted || !await requireDeleteReason(context, 'price_compare_products', '$id', 'price_compare')) return;
      await db.from('price_compare_products').delete().eq('id', id);
      toast('Product deleted');
      if (mounted) Navigator.pop(context, {'_deleted': true});
    } catch (err) {
      showActionError(err);
    }
  }

  Future<void> _save() async {
    final n = name.text.trim();
    if (n.isEmpty) return toast('Product name is required', error: true);
    for (final b in blocks.where((b) => !b.deleted)) {
      if (b.company.trim().isNotEmpty || (double.tryParse(b.price) ?? 0) > 0 || b.memoUrl != null) {
        if (b.company.trim().isEmpty) return toast('Company name is required for each purchase', error: true);
        if ((double.tryParse(b.price) ?? 0) <= 0) return toast('Purchase price is required for each purchase', error: true);
        if (b.memoDate.isEmpty) return toast('Invoice date is required for each purchase', error: true);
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
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        FieldLabel('Company Name'),
                        CompanyField(value: b.company, onChanged: (v) => b.company = v, extra: names, onAddNew: () async {
                          if (await supplierForm(context, needsReason: false)) await CompanyDirectory.instance.load(force: true);
                        }),
                      ]),
                    ),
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
          TextButton.icon(onPressed: () => setState(() => blocks.add(_Block())), icon: const Icon(Icons.add), label: Text(tr('Add Another Company'))),
        ]),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              if (e != null && widget.canDelete) ...[
                OutlinedButton.icon(
                  key: const Key('pp-delete'),
                  style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger, minimumSize: const Size(0, 48)),
                  onPressed: saving ? null : _delete,
                  icon: const Icon(Icons.delete_outline),
                  label: Text(tr('Delete Product')),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(child: FilledButton(key: const Key('pp-save'), onPressed: saving ? null : _save, child: Text(tr(saving ? 'Saving…' : 'Save')))),
            ]),
          ),
        ),
      );
}
