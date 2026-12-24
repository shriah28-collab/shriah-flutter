// Payment receipt and customer statement as pictures (web: lib/invoice-image.ts renderPaymentReceiptImage / renderStatementImage).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/format.dart';
import '../../ui/widgets.dart';
import 'wh_data.dart';

const _ink = Color(0xFF111111), _grey = Color(0xFF666666);
const _company = 'Azzouz WholeSale';

/// Draws [picture] in a short-lived sheet, then opens the phone's share list with it.
Future<void> _sharePicture(BuildContext context, Widget picture, String file, String caption) async {
  final key = GlobalKey();
  Future<void> send(BuildContext c) async {
    try {
      await WidgetsBinding.instance.endOfFrame;
      final img = await (key.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage(pixelRatio: 3);
      final png = (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
      final f = File('${(await getTemporaryDirectory()).path}/${file.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_')}.png');
      await f.writeAsBytes(png);
      if (c.mounted) Navigator.of(c).pop();
      await Share.shareXFiles([XFile(f.path, mimeType: 'image/png')], text: caption);
    } catch (e) {
      if (c.mounted) Navigator.of(c).pop();
      toastError(e);
    }
  }

  var started = false;
  await showSheet(context, (c) {
    if (!started) {
      started = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => send(c));
    }
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Flexible(child: SingleChildScrollView(child: Center(child: RepaintBoundary(key: key, child: picture)))),
      const Padding(padding: EdgeInsets.all(12), child: LinearProgressIndicator()),
    ]);
  });
}

Widget _sheet(List<Widget> children) => Container(
      width: 360,
      color: Colors.white,
      padding: const EdgeInsets.all(18),
      child: DefaultTextStyle(
        style: const TextStyle(color: _ink, fontSize: 11, height: 1.3),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      ),
    );

Widget _box({required Color color, Color? border, required List<Widget> children}) => Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(10), border: border == null ? null : Border.all(color: border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );

Widget _pair(String l, String v, {Color? color, bool big = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(children: [
        Expanded(child: Text(l, style: const TextStyle(color: _grey, fontWeight: FontWeight.w600))),
        Text(v, style: TextStyle(fontSize: big ? 14 : 11.5, fontWeight: FontWeight.w800, color: color)),
      ]),
    );

Widget _head(String title, Color accent, Color soft, String name, String? mobile, {String? right, String? date}) => _box(color: soft, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text(_company, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            Text(title, style: TextStyle(color: accent, fontWeight: FontWeight.w700)),
          ]),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          if (right != null) Text(right, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
          Text(date ?? fmtDate(riyadhToday()), style: const TextStyle(color: _grey)),
        ]),
      ]),
      const SizedBox(height: 10),
      const Text('CUSTOMER', style: TextStyle(fontSize: 8.5, color: _grey, fontWeight: FontWeight.w700)),
      Text(name, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
      if ((mobile ?? '').isNotEmpty) Text(mobile!, style: const TextStyle(color: _grey)),
    ]);

Future<void> sharePaymentReceipt(BuildContext context, Map<String, dynamic> payment, Map<String, dynamic> customer, double previousDue) {
  const accent = Color(0xFF059669), soft = Color(0xFFECFDF5);
  final amount = toNum(payment['amount']).toDouble(), left = previousDue - amount;
  final no = '${payment['id']}'.substring(0, 8).toUpperCase();
  final note = '${payment['notes'] ?? ''}'.trim();
  return _sharePicture(
    context,
    _sheet([
      _head('PAYMENT RECEIPT', accent, soft, '${customer['name']}', customer['phone']?.toString(), right: '#$no', date: fmtDate(payment['created_at'])),
      const SizedBox(height: 12),
      _box(color: accent, children: [
        Row(children: [
          const Expanded(child: Text('PAYMENT RECEIVED', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700))),
          Text('via ${'${payment['method']}'.toUpperCase()}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
        ]),
        Text(sar(amount), style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800)),
      ]),
      const SizedBox(height: 12),
      _box(color: soft, border: accent, children: [
        _pair('Old Balance', sar(previousDue)),
        _pair('Payment Received', '− ${sar(amount)}', color: accent),
        const Divider(height: 12, color: accent),
        _pair('New Balance', sar(left), big: true, color: left > 0 ? const Color(0xFFDC2626) : accent),
      ]),
      if (note.isNotEmpty) ...[
        const SizedBox(height: 12),
        _box(
            color: const Color(0xFFF8FAFC),
            children: [const Text('NOTE', style: TextStyle(fontSize: 8.5, color: _grey, fontWeight: FontWeight.w700)), Text(note)]),
      ],
      const SizedBox(height: 14),
      const Text('Thank you for your payment', textAlign: TextAlign.center, style: TextStyle(color: _grey, fontSize: 9)),
    ]),
    'payment_$no',
    'Payment Receipt #$no — ${customer['name']} · ${sar(amount)}',
  );
}

/// [ledger] is oldest first. Only the last 40 lines fit the picture; what came before is shown as one balance.
Future<void> shareStatementPicture(BuildContext context, Map<String, dynamic> customer, PosBalance b, List<Map<String, dynamic>> ledger) {
  const accent = Color(0xFF1D4ED8), soft = Color(0xFFEFF6FF);
  final skip = ledger.length > 40 ? ledger.length - 40 : 0;
  Widget line(List<String> c, {Color? debit, Color? credit, String? sub, bool head = false}) {
    Widget cell(int flex, String t, {bool right = true, Color? color}) => Expanded(
        flex: flex,
        child: Text(t,
            textAlign: right ? TextAlign.right : TextAlign.left,
            style: TextStyle(fontSize: head ? 8 : 9.5, fontWeight: FontWeight.w600, color: head ? _grey : color)));
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 5),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFF1F5F9)))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          cell(19, c[0], right: false),
          cell(27, c[1], right: false),
          cell(18, c[2], color: debit),
          cell(18, c[3], color: credit),
          cell(18, c[4])
        ]),
        if ((sub ?? '').isNotEmpty) Text(sub!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 8, color: _grey)),
      ]),
    );
  }

  return _sharePicture(
    context,
    _sheet([
      _head('CUSTOMER STATEMENT', accent, soft, '${customer['name']}', customer['phone']?.toString()),
      const SizedBox(height: 12),
      _box(color: Colors.white, border: const Color(0xFFE5E7EB), children: [
        line(['DATE', 'ACTIVITY', 'DEBIT', 'CREDIT', 'BALANCE'], head: true),
        line([skip == 0 ? 'Opening' : 'Earlier', 'Previous balance', '', '', num2(skip == 0 ? b.opening : ledger[skip - 1]['balance'])]),
        for (final e in ledger.skip(skip))
          line([
            fmtDate(e['ts']),
            '${e['label']}',
            toNum(e['debit']) > 0 ? num2(e['debit']) : '',
            toNum(e['credit']) > 0 ? num2(e['credit']) : '',
            num2(e['balance']),
          ], debit: const Color(0xFFB91C1C), credit: accent, sub: '${e['sub'] ?? ''}'),
      ]),
      const SizedBox(height: 12),
      _box(color: soft, border: accent, children: [
        _pair('Total sales', sar(b.totalSales)),
        _pair('Total paid', sar(b.totalPaid)),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(color: b.currentDue > 0 ? const Color(0xFFDC2626) : accent, borderRadius: BorderRadius.circular(8)),
          child: Row(children: [
            const Expanded(child: Text('CURRENT DUE', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700))),
            Text(sar(b.currentDue), style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w800)),
          ]),
        ),
      ]),
      const SizedBox(height: 12),
      Text('$_company · Generated ${fmtDateTime(DateTime.now())}', textAlign: TextAlign.center, style: const TextStyle(color: _grey, fontSize: 8.5)),
    ]),
    'statement_${customer['name']}_${riyadhToday()}',
    'Customer Statement — ${customer['name']} · Due ${sar(b.currentDue)}',
  );
}
