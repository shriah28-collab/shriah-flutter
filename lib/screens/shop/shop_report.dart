// "Generate Report" on the Shop page (src/components/shop-report-share.tsx), as a shareable image.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/calc.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';
import 'shop_data.dart';

class _Row {
  final String name;
  final bool simple;
  double pos = 0, cash = 0, bank = 0, credit = 0, purchase = 0, expense = 0, withdraw = 0, diff = 0;
  _Row(this.name, this.simple);
  double get totalSale => pos + cash + bank + credit;
}

List<_Row> _perShop(ShopData d, List<Map<String, dynamic>> entries, String shopFilter) {
  final map = <String, _Row>{};
  for (final s in (shopFilter == 'all' ? d.shops : d.shops.where((s) => s['id'] == shopFilter))) {
    map['${s['id']}'] = _Row('${s['name']}', isSimpleShop(s));
  }
  for (final e in entries) {
    final r = map.putIfAbsent('${e['shop_id']}', () => _Row(d.shopName('${e['shop_id']}'), isSimpleShop(d.shop('${e['shop_id']}'))));
    r.pos += toNum(e['pos_sale']);
    r.purchase += toNum(e['purchase_amount']);
    r.cash += toNum(e['cash_sale']);
    r.bank += toNum(e['bank_sale']);
    r.credit += toNum(e['credit_sale']);
    r.diff += toNum(e['difference']);
    r.withdraw += toNum(e['withdraw_amount']);
    if (e['entry_type'] == 'expense') r.expense += toNum(e['expense_amount']);
  }
  return map.values.toList();
}

Future<void> showShopReport(BuildContext context, ShopData d, List<Map<String, dynamic>> entries, String shopFilter, String rangeLabel) async {
  final rowsL = _perShop(d, entries, shopFilter);
  double t(double Function(_Row) f) => rowsL.fold(0, (s, r) => s + f(r));
  final scope = shopFilter == 'all' ? 'All Shops' : d.shopName(shopFilter);
  final key = GlobalKey();
  final cards = [
    ['POS Sale', t((r) => r.pos)], ['Cash Sale', t((r) => r.cash)], ['Bank Sale', t((r) => r.bank)], ['Credit Sale', t((r) => r.credit)],
    ['Total Sale', t((r) => r.totalSale)], ['Purchase', t((r) => r.purchase)], ['Expense', t((r) => r.expense)], ['Withdraw', t((r) => r.withdraw)],
    ['Plus / Minus', t((r) => r.diff)],
  ];
  await showSheet(
    context,
    (c) => SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr('Shop Report Preview'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        Text('${tr(scope)} · ${tr(rangeLabel)}', style: const TextStyle(color: AppColors.muted)),
        const SizedBox(height: 8),
        RepaintBoundary(
          key: key,
          child: Container(
            color: Colors.white,
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('ShRiAh Group · ${tr(scope)}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              Text(tr(rangeLabel), style: const TextStyle(color: AppColors.muted, fontSize: 12)),
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final x in cards)
                  Container(
                    width: 104,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(10)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(tr(x[0] as String).toUpperCase(), style: const TextStyle(fontSize: 9, color: AppColors.muted)),
                      Text(num2(x[1]), style: TextStyle(fontWeight: FontWeight.w700, color: x[0] == 'Plus / Minus' ? ((x[1] as double) >= 0 ? AppColors.success : AppColors.danger) : null)),
                    ]),
                  ),
              ]),
              const SizedBox(height: 10),
              for (final r in rowsL)
                Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(color: AppColors.background, borderRadius: BorderRadius.circular(8)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text(r.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                    if (r.simple) ...[
                      KV('Cash In', num2(r.cash)),
                      KV('Expense', num2(r.expense)),
                    ] else ...[
                      KV('POS Sale', num2(r.pos)), KV('Total Sale', num2(r.totalSale)), KV('Purchase', num2(r.purchase)),
                      KV('Expense', num2(r.expense)), KV('Withdraw', num2(r.withdraw)), KV('Plus / Minus', num2(r.diff)),
                    ],
                  ]),
                ),
            ]),
          ),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          icon: const Icon(Icons.share),
          label: Text(tr('Share')),
          onPressed: () async {
            try {
              final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
              final img = await b.toImage(pixelRatio: 2.5);
              final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
              final dir = await getTemporaryDirectory();
              final f = File('${dir.path}/shop_report_${DateTime.now().millisecondsSinceEpoch}.png');
              await f.writeAsBytes(bytes!.buffer.asUint8List());
              await Share.shareXFiles([XFile(f.path, mimeType: 'image/png')], text: '$scope · $rangeLabel');
            } catch (e) {
              toastError(e);
            }
          },
        ),
      ]),
    ),
  );
}
