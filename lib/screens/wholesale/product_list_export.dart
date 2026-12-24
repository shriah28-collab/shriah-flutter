// Ports of web components/print-product-list-dialog.tsx and product-export-dialog.tsx (lib/product-export.ts).
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:shared_preferences/shared_preferences.dart';

import '../../ui/lucide.dart';
import '../../core/export_kit.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../logic/money.dart';
import '../../ui/widgets.dart';

typedef _Row = Map<String, dynamic>;

/// Same headers and order as the web export: the web importer matches products on these names.
/// Without the right to see purchase prices the column is left out, so an import can never write 0 over them.
Future<void> exportProductsExcel(List<_Row> products, Map<String, String> categories) async {
  final list = products.where((p) => '${p['name'] ?? ''}'.trim().isNotEmpty).toList();
  if (list.isEmpty) return toast('No products available to export.', error: true);
  final cost = list.any((p) => p['purchase_price'] != null);
  try {
    await shareExcel('Products_${riyadhToday()}.xlsx', {
      'Products': [
        [
          'Item Name',
          'Item Code',
          'Barcode',
          'Category',
          'Sale Price',
          if (cost) 'Purchase Price',
          'Other Company Price',
          'Tax %',
          'Current Stock Quantity',
          'Minimum Stock',
          'Item Location',
          'Description',
          'Keywords'
        ],
        for (final p in list)
          [
            p['name'],
            p['item_code'],
            p['barcode'],
            categories['${p['category_id']}'],
            toNum(p['price']),
            if (cost) toNum(p['purchase_price']),
            p['compare_price'] == null ? null : toNum(p['compare_price']),
            p['tax_rate'] == null ? 15 : toNum(p['tax_rate']),
            toNum(p['stock']),
            toNum(p['min_stock']),
            p['location'],
            p['description'],
            (p['search_keywords'] as List?)?.join(', '),
          ],
      ],
    });
  } catch (e) {
    toastError(e);
  }
}

String _date(dynamic v) => v == null ? '—' : fmtDate('$v'.split('T').first);
String _text(dynamic v) => or(v, '—');

/// id, label, width weight, right aligned, value
final _fields = <(String, String, double, bool, String Function(_Row p, Map<String, String> cats))>[
  ('name', 'Product Name', 1.7, false, (p, _) => _text(p['name'])),
  ('name_ar', 'Arabic Name', 1.7, false, (p, _) => _text(p['name_ar'])),
  ('barcode', 'Barcode', 1, false, (p, _) => _text(p['barcode'])),
  ('sku', 'SKU', 1, false, (p, _) => _text(p['item_code'])),
  ('category', 'Category', 1, false, (p, c) => _text(c['${p['category_id']}'])),
  ('purchase_price', 'Purchase Price', .95, true, (p, _) => p['purchase_price'] == null ? '—' : xMoney(p['purchase_price'])),
  ('sale_price', 'Sale Rate', .95, true, (p, _) => xMoney(p['price'])),
  ('stock', 'Current Stock', .7, true, (p, _) => '${toNum(p['stock'])}'),
  ('min_stock', 'Min Stock', .7, true, (p, _) => '${toNum(p['min_stock'])}'),
  ('stock_value', 'Stock Value', .95, true, (p, _) => p['purchase_price'] == null ? '—' : xMoney(stockValue(p['stock'], p['purchase_price']))),
  ('location', 'Location', 1, false, (p, _) => _text(p['location'])),
  ('notes', 'Notes', 1.45, false, (p, _) => _text(p['description'])),
  ('created_at', 'Created', 1, false, (p, _) => _date(p['created_at'])),
  ('updated_at', 'Updated', 1, false, (p, _) => _date(p['updated_at'])),
];

class PrintProductListScreen extends StatefulWidget {
  final List<_Row> products;
  final Map<String, String> categories;
  const PrintProductListScreen(this.products, this.categories, {super.key});
  @override
  State<PrintProductListScreen> createState() => _PrintProductListScreenState();
}

class _PrintProductListScreenState extends State<PrintProductListScreen> {
  static const _key = 'wh_print_product_list_v1';
  Set<String> fields = {'name', 'barcode', 'category', 'purchase_price', 'sale_price', 'stock'};
  String paper = 'A4';
  bool landscape = false, outOfStock = true, busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final raw = (await SharedPreferences.getInstance()).getString(_key);
    if (raw == null) return;
    final j = jsonDecode(raw) as Map<String, dynamic>;
    safeSet(() {
      fields = {for (final f in j['fields'] as List) '$f'};
      paper = '${j['paper']}';
      landscape = j['landscape'] == true;
      outOfStock = j['outOfStock'] != false;
    });
  }

  void _set(VoidCallback f) {
    setState(f);
    SharedPreferences.getInstance().then((p) => p.setString(
        _key,
        jsonEncode({
          'fields': [...fields],
          'paper': paper,
          'landscape': landscape,
          'outOfStock': outOfStock
        })));
  }

  List<_Row> get list => outOfStock ? widget.products : widget.products.where((p) => toNum(p['stock']) > 0).toList();

  Future<void> _print() async {
    setState(() => busy = true);
    try {
      final cols = _fields.where((f) => fields.contains(f.$1)).toList(), rows = list;
      final base = switch (paper) { 'A5' => PdfPageFormat.a5, 'Letter' => PdfPageFormat.letter, _ => PdfPageFormat.a4 };
      final file = await buildPdf(
        'Wholesale_Product_List_${riyadhToday()}.pdf',
        [
          pw.Center(child: ptext('Azzouz WholeSale', size: 18, bold: true)),
          pw.Center(child: ptext('Wholesale Product List', size: 12, bold: true)),
          pw.SizedBox(height: 4),
          pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
            ptext('Total Products: ${rows.length}', size: 9),
            ptext('Printed: ${fmtDateTime(DateTime.now().toUtc().toIso8601String())}', size: 9),
          ]),
          pw.SizedBox(height: 6),
          // In parts: one table of thousands of rows is too slow to lay out.
          for (var i = 0; i < rows.length; i += 200)
            pdfTable(
              [for (final f in cols) f.$2],
              [
                for (final p in rows.skip(i).take(200)) [for (final f in cols) f.$5(p, widget.categories)]
              ],
              right: {
                for (final (n, f) in cols.indexed)
                  if (f.$4) n
              },
              widths: {for (final (n, f) in cols.indexed) n: f.$3},
              size: cols.length <= 5 ? 9.5 : (cols.length <= 8 ? 8.5 : 7),
            ),
        ],
        format: landscape ? base.landscape : base,
        footer: 'Total Products: ${rows.length} · Generated by ShRiAh ERP',
      );
      await shareFile(file, text: 'Wholesale Product List');
    } catch (e) {
      toastError(e);
    }
    safeSet(() => busy = false);
  }

  Widget _title(String s) =>
      Padding(padding: const EdgeInsets.fromLTRB(0, 16, 0, 8), child: Text(tr(s), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)));

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: SheetBar(title: Text(tr('Print Product List'))),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Text('${list.length} / ${widget.products.length} ${tr('products')}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
          SwitchRow(title: Text(tr('Include Out of Stock Products')), value: outOfStock, onChanged: (v) => _set(() => outOfStock = v)),
          Row(children: [
            Expanded(child: _title('Fields to Print')),
            TextButton(onPressed: () => _set(() => fields = {for (final f in _fields) f.$1}), child: Text(tr('Select All'))),
            TextButton(onPressed: () => _set(() => fields = {}), child: Text(tr('Clear All'))),
          ]),
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (final f in _fields)
              ChoicePill(label: Text(tr(f.$2)), selected: fields.contains(f.$1), onSelected: (on) => _set(() => on ? fields.add(f.$1) : fields.remove(f.$1))),
          ]),
          _title('Paper Size'),
          SegmentedButton<String>(
            segments: [
              for (final p in const ['A4', 'A5', 'Letter']) ButtonSegment(value: p, label: Text(p))
            ],
            selected: {paper},
            onSelectionChanged: (v) => _set(() => paper = v.first),
          ),
          _title('Orientation'),
          SegmentedButton<bool>(
            segments: [ButtonSegment(value: false, label: Text(tr('Portrait'))), ButtonSegment(value: true, label: Text(tr('Landscape')))],
            selected: {landscape},
            onSelectionChanged: (v) => _set(() => landscape = v.first),
          ),
          if (fields.length >= 7 && !landscape)
            Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(tr('Tip: Landscape is better for this many columns.'), style: const TextStyle(fontSize: 12, color: AppColors.warning))),
        ]),
        bottomNavigationBar: FormFooter(FilledButton.icon(
          key: const Key('ppl-print'),
          onPressed: busy || fields.isEmpty || list.isEmpty ? null : _print,
          icon: const Icon(Lucide.printer),
          label: Text('${tr(busy ? 'Preparing…' : 'Print / Share PDF')} (${list.length})'),
        )),
      );
}
