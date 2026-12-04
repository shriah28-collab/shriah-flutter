// Port of src/routes/_app/low-stock.tsx
import 'package:flutter/material.dart';

import '../core/calc.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/widgets.dart';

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
      load: () async => rows(await db.from('shop_products_safe').select('id,name,image_url,stock,min_stock,price,purchase_price').eq('is_deleted', false).order('stock'))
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
        return Column(children: [
          Padding(padding: const EdgeInsets.fromLTRB(12, 10, 12, 0), child: TextField(decoration: InputDecoration(isDense: true, prefixIcon: const Icon(Icons.search), hintText: tr('Search')), onChanged: (v) => setState(() => q = v.trim()))),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(8),
            child: Row(children: [
              for (final b in [['all', 'All', all.length], ['negative', 'Negative', neg], ['zero', 'Out of stock', zero], ['low', 'Low', low]])
                Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: Text('${tr('${b[1]}')} (${b[2]})'), selected: bucket == b[0], onSelected: (_) => setState(() => bucket = '${b[0]}'))),
            ]),
          ),
          Expanded(
            child: list.isEmpty
                ? EmptyState('All stock levels look good.')
                : ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (c, i) {
                      final p = list[i];
                      final st = toNum(p['stock']);
                      final cost = toNum(p['purchase_price']) != 0 ? toNum(p['purchase_price']) : toNum(p['price']);
                      return ListTile(
                        title: Text('${p['name']}', maxLines: 2, overflow: TextOverflow.ellipsis),
                        subtitle: Text('${tr('Min')} ${num2(p['min_stock'])} · ${tr('Value')} ${sar((st < 0 ? 0 : st) * cost)}'),
                        trailing: TextButton(
                          onPressed: () => _edit(p, reload),
                          child: Text(num2(st), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: st < 0 ? AppColors.danger : (st == 0 ? AppColors.warning : null))),
                        ),
                      );
                    },
                  ),
          ),
        ]);
      },
    );
  }

  Future<void> _edit(Map<String, dynamic> p, Future<void> Function() reload) async {
    final v = await promptText(context, '${tr('Update stock')} · ${p['name']}', initial: '${p['stock'] ?? 0}');
    if (v == null) return;
    final n = double.tryParse(v);
    if (n == null) return toast('Enter a valid number', error: true);
    try {
      await db.from('shop_products').update({'stock': n}).eq('id', p['id']);
      toast('Stock updated');
      reload();
    } catch (e) {
      toastError(e);
    }
  }
}
