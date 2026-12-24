// Wholesale ⋮ menu tools from the web: Export Wholesale Report (customer due + product stock PDF)
// and Customize Tabs (hide / rename / reorder, saved on this phone like the web's localStorage).
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:shared_preferences/shared_preferences.dart';

import '../../ui/lucide.dart';
import '../../core/calc.dart';
import '../../core/export_kit.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../logic/money.dart';
import '../../ui/widgets.dart';

// ---------------- Tab preferences ----------------
class WhTabPrefs {
  List<String> order;
  Set<String> hidden;
  Map<String, String> labels;
  WhTabPrefs(this.order, this.hidden, this.labels);

  static const _key = 'wholesale.topTabs.v1';
  static WhTabPrefs? cached;

  static Future<WhTabPrefs> load() async {
    final sp = await SharedPreferences.getInstance();
    try {
      final m = jsonDecode(sp.getString(_key) ?? '{}') as Map;
      return cached = WhTabPrefs(List<String>.from((m['order'] as List?) ?? []), Set<String>.from((m['hidden'] as List?) ?? []),
          Map<String, String>.from((m['labels'] as Map?) ?? {}));
    } catch (_) {
      return cached = WhTabPrefs([], {}, {});
    }
  }

  Future<void> save() async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_key, jsonEncode({'order': order, 'hidden': hidden.toList(), 'labels': labels}));
    cached = this;
  }

  /// Applies order / hidden / labels to [tabs] (each [key, label, permission]). Dashboard is never hidden.
  List<List<String>> apply(List<List<String>> tabs) {
    final out = [
      for (final t in tabs)
        if (!hidden.contains(t[0]) || t[0] == 'dashboard') [t[0], (labels[t[0]] ?? '').trim().isEmpty ? t[1] : labels[t[0]]!, ...t.skip(2)],
    ];
    int pos(String k) {
      final i = order.indexOf(k);
      return i < 0 ? 999 + tabs.indexWhere((t) => t[0] == k) : i;
    }

    out.sort((a, b) => pos(a[0]).compareTo(pos(b[0])));
    return out;
  }
}

Future<bool> showTabsCustomizer(BuildContext context, List<List<String>> allTabs) async {
  final p = await WhTabPrefs.load();
  final order = [...allTabs]..sort((a, b) {
      int pos(String k) {
        final i = p.order.indexOf(k);
        return i < 0 ? 999 + allTabs.indexWhere((t) => t[0] == k) : i;
      }

      return pos(a[0]).compareTo(pos(b[0]));
    });
  final hidden = {...p.hidden};
  final ctl = {for (final t in allTabs) t[0]: TextEditingController(text: p.labels[t[0]] ?? '')};
  var saved = false;
  if (!context.mounted) return false;
  await showSheet(
      context,
      (ctx) => StatefulBuilder(
          builder: (ctx, set) => DraggableScrollableSheet(
                expand: false,
                initialChildSize: .85,
                builder: (ctx, sc) => Column(children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 8, 4),
                    child: Row(children: [
                      Expanded(child: Text(tr('Customize Tabs'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
                      TextButton.icon(
                        onPressed: () => set(() {
                          order
                            ..clear()
                            ..addAll(allTabs);
                          hidden.clear();
                          for (final c in ctl.values) {
                            c.clear();
                          }
                        }),
                        icon: const Icon(Lucide.rotateCcw, size: 16),
                        label: Text(tr('Reset')),
                      ),
                    ]),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text(tr('Hide, rename or reorder the Wholesale tabs on this phone.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  ),
                  Expanded(
                    child: ListView(controller: sc, padding: const EdgeInsets.all(12), children: [
                      for (var i = 0; i < order.length; i++)
                        Panel(
                          padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
                          margin: const EdgeInsets.symmetric(vertical: 3),
                          child: Row(children: [
                            Expanded(
                              child: TextField(
                                controller: ctl[order[i][0]],
                                decoration: InputDecoration(isDense: true, border: InputBorder.none, filled: false, hintText: tr(order[i][1])),
                              ),
                            ),
                            IconButton(
                                tooltip: tr('Move up'),
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Lucide.chevronUp),
                                onPressed: i == 0 ? null : () => set(() => order.insert(i - 1, order.removeAt(i)))),
                            IconButton(
                                tooltip: tr('Move down'),
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Lucide.chevronDown),
                                onPressed: i == order.length - 1 ? null : () => set(() => order.insert(i + 1, order.removeAt(i)))),
                            Switch(
                              value: !hidden.contains(order[i][0]),
                              onChanged: order[i][0] == 'dashboard' ? null : (v) => set(() => v ? hidden.remove(order[i][0]) : hidden.add(order[i][0])),
                            ),
                          ]),
                        ),
                    ]),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(16, 4, 16, MediaQuery.of(ctx).padding.bottom + 12),
                    child: SizedBox(
                      width: double.infinity,
                      child: GradientButton(tr('Save'), icon: Lucide.check, height: 46, onPressed: () async {
                        p.order = [for (final t in order) t[0]];
                        p.hidden = hidden;
                        p.labels = {
                          for (final e in ctl.entries)
                            if (e.value.text.trim().isNotEmpty) e.key: e.value.text.trim()
                        };
                        await p.save();
                        saved = true;
                        toast('Tabs saved');
                        if (ctx.mounted) Navigator.pop(ctx);
                      }),
                    ),
                  ),
                ]),
              )));
  return saved;
}

// ---------------- Export Wholesale Report ----------------
Future<({List<(String, double)> dues, List<Map<String, dynamic>> stock})> _reportData() async {
  final r = await Future.wait<dynamic>([
    db.from('pos_customers').select('id,name,opening_due').eq('is_active', true).eq('is_deleted', false),
    db.rpc('customer_balances'),
    fetchAllRows(
        () => db.from('shop_products_safe').select('name,purchase_price,price,stock').eq('is_deleted', false).gt('stock', 0).order('name').order('id')),
  ]);
  final names = {for (final c in rows(r[0])) '${c['id']}': '${c['name'] ?? '—'}'};
  final due = {
    for (final b in rows(r[1]))
      if (names.containsKey('${b['customer_id']}')) '${b['customer_id']}': toNum(b['current_due']).toDouble()
  };
  final dues = [for (final e in due.entries) (names[e.key] ?? '—', e.value < 0 ? 0.0 : e.value)]..sort((a, b) {
      if ((a.$2 > 0) != (b.$2 > 0)) return a.$2 > 0 ? -1 : 1;
      if (b.$2 != a.$2) return b.$2.compareTo(a.$2);
      return a.$1.compareTo(b.$1);
    });
  final stock = [for (final p in r[2] as List) Map<String, dynamic>.from(p as Map)]..sort((a, b) => '${a['name']}'.compareTo('${b['name']}'));
  return (dues: dues, stock: stock);
}

Future<void> showWholesaleReportExport(BuildContext context) async {
  var loading = false;
  ({List<(String, double)> dues, List<Map<String, dynamic>> stock})? res;
  await showSheet(
      context,
      (ctx) => StatefulBuilder(builder: (ctx, set) {
            Future<void> share() async {
              final now = DateFormat('dd MMM yyyy, hh:mm a').format(riyadhNow());
              final totalDue = res!.dues.fold<double>(0, (a, b) => a + b.$2);
              final stockTotal = res!.stock.fold<double>(0, (a, p) => a + stockValue(p['stock'], p['purchase_price']));
              await sharePdf(
                  'Wholesale-Report-${riyadhToday()}.pdf',
                  [
                    pdfHeader('Wholesale Customer Due Report', subtitle: 'Generated $now'),
                    pw.SizedBox(height: 8),
                    pdfTable([
                      '#',
                      'Customer Name',
                      'Due Amount'
                    ], [
                      for (final (i, d) in res!.dues.indexed) ['${i + 1}', d.$1, xMoney(d.$2)],
                      ['', 'Total', xMoney(totalDue)]
                    ], right: {
                      2
                    }, widths: {
                      0: .4,
                      1: 3,
                      2: 1.2
                    }),
                    pw.NewPage(),
                    pdfHeader('Wholesale Product Stock Report', subtitle: 'Generated $now'),
                    pw.SizedBox(height: 8),
                    pdfTable([
                      '#',
                      'Product Name',
                      'Purchase Price',
                      'Sale Price',
                      'Stock Qty'
                    ], [
                      for (final (i, p) in res!.stock.indexed)
                        ['${i + 1}', '${p['name'] ?? '—'}', xMoney(p['purchase_price']), xMoney(p['price']), num2(p['stock'])],
                      ['', 'Stock value', xMoney(stockTotal), '', ''],
                    ], right: {
                      2,
                      3,
                      4
                    }, widths: {
                      0: .4,
                      1: 3,
                      2: 1,
                      3: 1,
                      4: .8
                    }),
                  ],
                  text: 'Wholesale Report');
            }

            return Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).padding.bottom + 16),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Icon(Lucide.fileText, color: AppColors.primary),
                  const SizedBox(width: 8),
                  Text(tr('Export Wholesale Report'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700))
                ]),
                const SizedBox(height: 4),
                Text(tr('Generates a single A4 PDF with the Customer Due report and the Product Stock report.'),
                    style: TextStyle(fontSize: 13, color: AppColors.muted)),
                const SizedBox(height: 14),
                if (res == null)
                  GradientButton(tr(loading ? 'Generating…' : 'Generate PDF'),
                      key: const Key('wh-report-gen'),
                      icon: Lucide.fileText,
                      height: 46,
                      onPressed: loading
                          ? null
                          : () async {
                              set(() => loading = true);
                              try {
                                res = await _reportData();
                                toast(res!.dues.isEmpty && res!.stock.isEmpty ? 'No data available.' : 'Report generated');
                              } catch (e) {
                                toastError(e);
                              }
                              set(() => loading = false);
                            })
                else ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
                    child: Column(children: [
                      Row(children: [
                        Expanded(child: Text(tr('Customers'), style: TextStyle(color: AppColors.muted))),
                        Text('${res!.dues.length}', style: const TextStyle(fontWeight: FontWeight.w600))
                      ]),
                      Row(children: [
                        Expanded(child: Text(tr('Products in stock'), style: TextStyle(color: AppColors.muted))),
                        Text('${res!.stock.length}', style: const TextStyle(fontWeight: FontWeight.w600))
                      ]),
                    ]),
                  ),
                  const SizedBox(height: 10),
                  GradientButton(tr('Share / Save PDF'), icon: Lucide.share2, height: 46, onPressed: () async {
                    try {
                      await share();
                    } catch (e) {
                      toastError(e);
                    }
                  }),
                ],
              ]),
            );
          }));
}
