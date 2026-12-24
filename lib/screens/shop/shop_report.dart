// "Generate Report" on the Shop page (src/components/shop-report-share.tsx), as a shareable image.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/calc.dart';
import '../../core/export_kit.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../ui/lucide.dart';
import '../../ui/widgets.dart';
import 'shop_data.dart';
import '../../logic/shop_totals.dart';

class _Row {
  final String name;
  final bool simple;
  double pos = 0, cash = 0, bank = 0, credit = 0, due = 0, purchase = 0, expense = 0, withdraw = 0, diff = 0;
  _Row(this.name, this.simple);
  double get totalSale => shopSale({'cash_sale': cash, 'bank_sale': bank, 'credit_sale': credit, 'due_receivable': due});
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
    r.due += toNum(e['due_receivable']);
    r.diff += toNum(e['difference']);
    r.withdraw += toNum(e['withdraw_amount']);
    if (e['entry_type'] == 'expense') r.expense += toNum(e['expense_amount']);
  }
  return map.values.toList();
}

class _Report {
  final List<_Row> rows;
  final String scope, range;
  _Report(ShopData d, List<Map<String, dynamic>> entries, String shopFilter, this.range)
      : rows = _perShop(d, entries, shopFilter),
        scope = shopFilter == 'all' ? 'All Shops' : d.shopName(shopFilter);
  double sum(double Function(_Row) f) => rows.fold(0, (s, r) => s + f(r));
  late final pos = sum((r) => r.pos), cash = sum((r) => r.cash), bank = sum((r) => r.bank), credit = sum((r) => r.credit), due = sum((r) => r.due);
  late final totalSale = sum((r) => r.totalSale),
      purchase = sum((r) => r.purchase),
      expense = sum((r) => r.expense),
      withdraw = sum((r) => r.withdraw),
      diff = sum((r) => r.diff);
  String get title => '$scope · $range';
  String get fileName => title.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-').toLowerCase();

  /// Text sent together with the picture (same lines as the web).
  String get text => [
        'ShRiAh Group',
        title,
        'Scope: $scope',
        'Range: $range',
        '',
        'POS Sale: ${sar(pos)}',
        'Cash Sale: ${sar(cash)}',
        'Bank Sale: ${sar(bank)}',
        'Credit Sale: ${sar(credit)}',
        'Old Due Received: ${sar(due)}',
        'Total Sale: ${sar(totalSale)}',
        'Purchase: ${sar(purchase)}',
        'Expense: ${sar(expense)}',
        'Withdraw: ${sar(withdraw)}',
        'Plus/Minus: ${sar(diff)}',
      ].join('\n');

  List<List<Object?>> get table => [
        ['Shop', 'POS Sale', 'Cash Sale', 'Bank Sale', 'Credit Sale', 'Old Due Received', 'Total Sale', 'Purchase', 'Expense', 'Withdraw', 'Plus/Minus'],
        for (final r in rows) [r.name, r.pos, r.cash, r.bank, r.credit, r.due, r.totalSale, r.purchase, r.expense, r.withdraw, r.diff],
        if (rows.length > 1) ['TOTAL', pos, cash, bank, credit, due, totalSale, purchase, expense, withdraw, diff],
      ];
}

/// "Share Report" in the ⋮ menu: opens the preview, whose picture is what gets shared.
Future<void> shareShopReport(BuildContext context, ShopData d, List<Map<String, dynamic>> entries, String shopFilter, String rangeLabel) =>
    showShopReport(context, d, entries, shopFilter, rangeLabel, shareNow: true);

Future<void> showShopReport(BuildContext context, ShopData d, List<Map<String, dynamic>> entries, String shopFilter, String rangeLabel,
        {bool shareNow = false}) =>
    showSheet<void>(context, (_) => _ReportSheet(_Report(d, entries, shopFilter, rangeLabel), shareNow));

class _ReportSheet extends StatefulWidget {
  final _Report r;
  final bool shareNow;
  const _ReportSheet(this.r, this.shareNow);
  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
  final _key = GlobalKey();
  bool busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.shareNow) Future.delayed(const Duration(milliseconds: 600), () => mounted ? _image() : null);
  }

  Future<Uint8List> _png() async {
    final b = _key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 3);
    return (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  }

  Future<void> _run(Future<void> Function() job) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await job();
    } catch (e) {
      toastError(e);
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _image({bool withText = true}) => _run(() async {
        final f = File('${(await getTemporaryDirectory()).path}/${widget.r.fileName}.png');
        await f.writeAsBytes(await _png());
        await shareFile(f, text: withText ? widget.r.text : null);
      });

  Future<void> _pdf() => _run(() async {
        final image = pw.MemoryImage(await _png());
        await shareFile(await buildPdfPages('${widget.r.fileName}.pdf', [pw.Page(build: (_) => pw.Center(child: pw.Image(image)))]));
      });

  @override
  Widget build(BuildContext context) {
    final r = widget.r;
    final cards = [
      ('POS Sale', r.pos),
      ('Cash Sale', r.cash),
      ('Bank Sale', r.bank),
      ('Credit Sale', r.credit),
      if (r.due != 0) ('Old Due Received', -r.due),
      ('Total Sale', r.totalSale),
      ('Purchase', r.purchase),
      ('Expense', r.expense),
      ('Withdraw', r.withdraw),
      ('Plus / Minus', r.diff),
    ];
    Widget card((String, double) x) => Container(
          padding: const EdgeInsets.all(12),
          decoration:
              BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border.withValues(alpha: .7))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr(x.$1).toUpperCase(), style: TextStyle(fontSize: 12, letterSpacing: .6, color: AppColors.muted)),
            const SizedBox(height: 4),
            SarText(x.$2, size: 16, color: x.$1 == 'Plus / Minus' ? (x.$2 >= 0 ? const Color(0xFF10B981) : const Color(0xFFF43F5E)) : null),
          ]),
        );
    Widget btn(IconData i, String l, VoidCallback f, {bool main = false}) => Expanded(
          child: main
              ? FilledButton.icon(onPressed: busy ? null : f, icon: Icon(i, size: 16), label: Text(tr(l)))
              : OutlinedButton.icon(onPressed: busy ? null : f, icon: Icon(i, size: 16), label: Text(tr(l))),
        );
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PopupTitle('Shop Report Preview', icon: Lucide.chartColumn, subtitle: '${tr(r.scope)} · ${tr(r.range)}'),
      Flexible(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + MediaQuery.paddingOf(context).bottom),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var i = 0; i < cards.length; i += 2)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(children: [
                  Expanded(child: card(cards[i])),
                  const SizedBox(width: 8),
                  Expanded(child: i + 1 < cards.length ? card(cards[i + 1]) : const SizedBox.shrink()),
                ]),
              ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                  color: AppColors.soft.withValues(alpha: .3),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.border.withValues(alpha: .7))),
              child: RepaintBoundary(key: _key, child: _ReportPicture(r)),
            ),
            const SizedBox(height: 16),
            Row(children: [btn(Lucide.fileText, 'PDF', _pdf), const SizedBox(width: 8), btn(Lucide.imageDown, 'Image', () => _image(withText: false))]),
            const SizedBox(height: 8),
            Row(children: [
              btn(Lucide.fileDown, 'Excel', () => _run(() => shareExcel('${r.fileName}.xlsx', {'Shop Report': r.table}))),
              const SizedBox(width: 8),
              btn(Lucide.share2, 'Share', _image, main: true),
            ]),
          ]),
        ),
      ),
    ]);
  }
}

/// The white report picture (buildShopReportImage on the web), always in English like there.
class _ReportPicture extends StatelessWidget {
  final _Report r;
  const _ReportPicture(this.r);
  static const _ink = Color(0xFF0A0A0A), _mid = Color(0xFF404040), _grey = Color(0xFF737373), _pale = Color(0xFFA3A3A3), _line = Color(0xFFF0F0F0);
  static const _green = AppColors.success, _red = AppColors.danger;

  @override
  Widget build(BuildContext context) {
    TextStyle st(double size, FontWeight w, Color c) => TextStyle(fontFamily: 'Inter', fontSize: size, fontWeight: w, color: c, height: 1.3);
    final now = riyadhNow();
    final stats = [
      ('POS Sale', r.pos),
      ('Cash Sale', r.cash),
      ('Bank Sale', r.bank),
      ('Credit Sale', r.credit),
      if (r.due != 0) ('Old Due Received', -r.due),
      ('Total Sale', r.totalSale),
      ('Purchase', r.purchase),
      ('Expense', r.expense),
      ('Withdraw', r.withdraw),
    ];
    String signed(double v) => '${v >= 0 ? '+' : '−'}${num2(v.abs())}';
    Widget cell(String t, TextStyle s) => SizedBox(width: 66, child: Text(t, textAlign: TextAlign.right, maxLines: 1, style: s));
    Widget rule(Widget child) => Container(
        padding: const EdgeInsets.symmetric(vertical: 7), decoration: const BoxDecoration(border: Border(top: BorderSide(color: _line))), child: child);
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.all(18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('ShRiAh Group', style: st(16, FontWeight.w800, _ink)),
              Text(r.title, style: st(9, FontWeight.w600, const Color(0xFF525252))),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(r.range, style: st(8.5, FontWeight.w600, _mid)),
            Text(fmtDate(ymd(now)), style: st(8, FontWeight.w500, _grey)),
          ]),
        ]),
        Container(height: 1.2, color: _ink, margin: const EdgeInsets.only(top: 10, bottom: 8)),
        Text('SCOPE', style: st(7, FontWeight.w700, _grey)),
        Text(r.scope, style: st(12, FontWeight.w700, _ink)),
        const SizedBox(height: 12),
        Text('BREAKDOWN', style: st(7, FontWeight.w700, _pale)),
        const SizedBox(height: 5),
        for (final s in stats)
          rule(Row(children: [
            Expanded(
                child: Text(s.$1,
                    style: st(s.$1 == 'Total Sale' ? 10 : 9, s.$1 == 'Total Sale' ? FontWeight.w700 : FontWeight.w600, s.$1 == 'Total Sale' ? _ink : _mid))),
            Text(sar(s.$2), style: st(s.$1 == 'Total Sale' ? 10.5 : 9.5, s.$1 == 'Total Sale' ? FontWeight.w800 : FontWeight.w700, _ink)),
          ])),
        Container(
          margin: const EdgeInsets.symmetric(vertical: 10),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
          decoration: BoxDecoration(border: Border.all(color: _ink, width: 1.2)),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('CASH POSITION', style: st(7, FontWeight.w700, _grey)),
                Text(r.diff >= 0 ? 'Surplus' : 'Shortage', style: st(7.5, FontWeight.w500, _ink)),
              ]),
            ),
            Text('${r.diff >= 0 ? '+' : '−'} ${sar(r.diff.abs())}', style: st(16, FontWeight.w800, r.diff >= 0 ? _green : _red)),
          ]),
        ),
        if (r.rows.length > 1) ...[
          Text('PER-SHOP', style: st(7, FontWeight.w700, _pale)),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(child: Text('SHOP', style: st(7, FontWeight.w700, _grey))),
            for (final h in const ['SALE', 'EXPENSE', '+/−']) cell(h, st(7, FontWeight.w700, _grey)),
          ]),
          const SizedBox(height: 5),
          for (final x in r.rows)
            rule(Row(children: [
              Expanded(child: Text(x.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: st(8.5, FontWeight.w600, _ink))),
              cell(num2(x.totalSale), st(8.5, FontWeight.w600, _mid)),
              cell(num2(x.expense), st(8.5, FontWeight.w600, _mid)),
              cell(signed(x.diff), st(8.5, FontWeight.w700, x.diff >= 0 ? _green : _red)),
            ])),
        ],
        Container(height: 1, color: const Color(0xFFE5E5E5), margin: const EdgeInsets.only(top: 10, bottom: 9)),
        Text('Generated By AhsAN Manager ShRiAh Group', textAlign: TextAlign.center, style: st(7.5, FontWeight.w600, _grey)),
        Text(fmtDateTime(DateTime.now().toUtc().toIso8601String()), textAlign: TextAlign.center, style: st(6.5, FontWeight.w500, _pale)),
      ]),
    );
  }
}
