// Port of src/routes/_app/low-stock.tsx
import 'package:flutter/material.dart';

import '../ui/lucide.dart';
import '../core/calc.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/widgets.dart';
import 'wholesale/pos_screen.dart' show openPos;
import 'wholesale/products_screen.dart' show productForm;
import '../core/num_input.dart';

class LowStockScreen extends StatefulWidget {
  const LowStockScreen({super.key});
  @override
  State<LowStockScreen> createState() => _LowStockScreenState();
}

class _LowStockScreenState extends State<LowStockScreen> {
  String bucket = 'all', q = '';

  @override
  Widget build(BuildContext context) {
    return AsyncBody<List<Map<String, dynamic>>>(
      load: () async =>
          rows(await db.from('shop_products_safe').select('id,name,image_url,stock,min_stock,price,purchase_price').eq('is_deleted', false).order('stock'))
              .where((p) => toNum(p['stock']) <= 0 || (toNum(p['min_stock']) > 0 && toNum(p['stock']) <= toNum(p['min_stock'])))
              .toList(),
      builder: (context, all, reload) {
        var neg = 0, zero = 0, low = 0;
        for (final p in all) {
          final st = toNum(p['stock']), min = toNum(p['min_stock']);
          if (st < 0) {
            neg++;
          } else if (st == 0) {
            zero++;
          } else if (min > 0 && st <= min) {
            low++;
          }
        }
        final t = q.toLowerCase();
        final list = all.where((p) {
          final st = toNum(p['stock']), min = toNum(p['min_stock']);
          if (bucket == 'negative' && !(st < 0)) return false;
          if (bucket == 'zero' && st != 0) return false;
          if (bucket == 'low' && !(st > 0 && min > 0 && st <= min)) return false;
          return t.isEmpty || '${p['name']}'.toLowerCase().contains(t);
        }).toList();
        return ListView(padding: const EdgeInsets.fromLTRB(14, 10, 14, 24), children: [
          Panel(
            padding: const EdgeInsets.all(8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TextField(
                  decoration: InputDecoration(isDense: true, prefixIcon: const Icon(Lucide.search, size: 18), hintText: tr('Search by product')),
                  onChanged: (v) => setState(() => q = v.trim())),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  for (final b in [
                    ['all', 'All', all.length],
                    ['negative', 'Negative', neg],
                    ['zero', 'Zero', zero],
                    ['low', 'Low', low]
                  ])
                    Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoicePill(
                            label: Text('${tr('${b[1]}')} (${b[2]})'), selected: bucket == b[0], onSelected: (_) => setState(() => bucket = '${b[0]}'))),
                ]),
              ),
            ]),
          ),
          const SizedBox(height: 4),
          if (list.isEmpty) EmptyState('All stock levels look good.'),
          MoreRows(
              count: list.length,
              row: (i) {
                final p = list[i];
                return () {
                  final st = toNum(p['stock']);
                  final cost = toNum(p['purchase_price']) != 0 ? toNum(p['purchase_price']) : toNum(p['price']);
                  const orange = Color(0xFFEA580C);
                  final badge = st < 0 ? 'Negative stock' : (st == 0 ? 'Out of stock' : 'Low stock');
                  Widget kv(String k, String v) => Text.rich(TextSpan(children: [
                        TextSpan(text: '${tr(k)}: ', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                        TextSpan(text: v, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                      ]));
                  return Panel(
                    color: const Color(0xFFFFF7ED),
                    borderColor: orange.withValues(alpha: .35),
                    padding: const EdgeInsets.all(10),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            width: 50,
                            height: 50,
                            color: AppColors.soft,
                            child: '${p['image_url'] ?? ''}'.startsWith('http')
                                ? Image.network('${p['image_url']}',
                                    cacheWidth: 150, fit: BoxFit.cover, errorBuilder: (a, b, c) => Icon(Lucide.package, color: AppColors.muted))
                                : Icon(Lucide.package, color: AppColors.muted),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Row(children: [
                              Expanded(
                                  child:
                                      Text('${p['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600))),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(color: st < 0 ? AppColors.danger : orange, borderRadius: BorderRadius.circular(99)),
                                child: Text(tr(badge), style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                              ),
                            ]),
                            const SizedBox(height: 4),
                            Row(children: [
                              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [kv('Stock', num2(st)), kv('Cost', sar(cost))])),
                              Expanded(
                                  child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [kv('Sale', sar(p['price'])), kv('Value', sar((st < 0 ? 0 : st) * cost))])),
                            ]),
                          ]),
                        ),
                      ]),
                      const SizedBox(height: 6),
                      Wrap(spacing: 6, runSpacing: 4, children: [
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                              minimumSize: const Size(40, 34),
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              textStyle: TextStyle(fontFamily: UiPrefs.instance.font, fontSize: 13, fontWeight: FontWeight.w600),
                              backgroundColor: AppColors.card),
                          onPressed: () => _edit(p, reload),
                          icon: const Icon(Lucide.pencil, size: 15),
                          label: Text(tr('Edit stock')),
                        ),
                        TextButton.icon(
                          style: TextButton.styleFrom(
                              minimumSize: const Size(40, 34),
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                              textStyle: TextStyle(fontFamily: UiPrefs.instance.font, fontSize: 13, fontWeight: FontWeight.w600),
                              foregroundColor: AppColors.foreground),
                          onPressed: () => _openProduct(p, reload),
                          icon: const Icon(Lucide.package, size: 15),
                          label: Text(tr('Open product')),
                        ),
                        TextButton.icon(
                          style: TextButton.styleFrom(
                              minimumSize: const Size(40, 34),
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                              textStyle: TextStyle(fontFamily: UiPrefs.instance.font, fontSize: 13, fontWeight: FontWeight.w600),
                              foregroundColor: AppColors.foreground),
                          onPressed: () async {
                            if (await openPos(context, 'purchase')) reload();
                          },
                          icon: const Icon(Lucide.plus, size: 15),
                          label: Text(tr('Create purchase')),
                        ),
                      ]),
                    ]),
                  );
                }();
              }),
        ]);
      },
    );
  }

  Future<void> _openProduct(Map<String, dynamic> p, Future<void> Function() reload) async {
    try {
      final r = await Future.wait<dynamic>([
        fetchAllRows(() => db.from('shop_products_safe').select().eq('is_deleted', false).order('name').order('id')),
        db.from('shop_categories').select().order('sort_order'),
      ]);
      final all = rows(r[0]);
      final full = all.where((x) => x['id'] == p['id']).firstOrNull;
      if (full == null || !mounted) return;
      if (await productForm(context, all, rows(r[1]), editing: full)) reload();
    } catch (e) {
      toastError(e);
    }
  }

  Future<void> _edit(Map<String, dynamic> p, Future<void> Function() reload) async {
    final v = await promptText(context, '${tr('Update stock')} · ${p['name']}', initial: '${p['stock'] ?? 0}');
    if (v == null) return;
    final n = parseNum(v, negative: true);
    if (n == null) return toast('Enter a valid number', error: true);
    try {
      final delta = n - toNum(p['stock']);
      if (delta != 0) await db.rpc('adjust_product_stock', params: {'_product': p['id'], '_delta': delta, '_reason': 'Low stock page'});
      toast('Stock updated');
      reload();
    } catch (e) {
      toastError(e);
    }
  }
}
