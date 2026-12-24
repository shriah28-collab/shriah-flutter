// 80mm invoice (port of lib/invoice-am80: from-sale.ts + html.ts + share.ts) rendered as an image and shared.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../ui/lucide.dart';
import '../../core/calc.dart';
import '../../core/format.dart';
import '../../core/session.dart';
import '../../ui/widgets.dart';
import 'wh_data.dart';
import '../../logic/vat.dart';
import '../../core/log.dart';

String money(num v) => fmtMoney(v);
String fmtMoney(num v) {
  final s = v.toStringAsFixed(2);
  final parts = s.split('.');
  final i = parts[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  return '$i.${parts[1]}';
}

/// ZATCA phase-1 TLV QR payload (zatca-qr.ts).
String zatcaTlv(String seller, String vat, String iso, String total, String vatAmt) {
  final out = <int>[];
  void tlv(int tag, String v) {
    final b = utf8.encode(v);
    out
      ..add(tag)
      ..add(b.length)
      ..addAll(b);
  }

  tlv(1, seller);
  tlv(2, vat);
  tlv(3, iso);
  tlv(4, total);
  tlv(5, vatAmt);
  return base64.encode(out);
}

class InvoiceItem {
  final String name;
  final double qty, price, freeQty, returnedQty;
  InvoiceItem(this.name, this.qty, this.price, this.freeQty, this.returnedQty);
}

class InvoiceData {
  String invoiceNumber = '', customerName = '', paymentMethod = '';
  String? customerMobile, customerVat;
  DateTime when = DateTime.now();
  List<InvoiceItem> items = [];
  double total = 0, paid = 0, previousDue = 0, newDue = 0;
  // Seller
  String sellerName = 'Azzouz WholeSale',
      sellerNameAr = '',
      sellerVat = '311339561300003',
      sellerCr = '',
      sellerAddress = 'Walyal Ahd, Makkah',
      sellerPhone = '0553687388';
  String? logoUrl;
  // Totals (halala exact)
  double subtotal = 0, discount = 0, taxable = 0, vat = 0, grand = 0;
}

Future<InvoiceData?> buildInvoiceFromSale(String saleId) async {
  final r = await db.from('shop_sales').select().eq('id', saleId).maybeSingle();
  if (r == null) return null;
  final d = InvoiceData();
  d.invoiceNumber = '${r['invoice_number'] ?? ''}';
  d.customerName = '${r['customer_name'] ?? ''}';
  d.customerMobile = r['customer_mobile']?.toString();
  d.paymentMethod = '${r['payment_method'] ?? ''}';
  d.when = DateTime.tryParse('${r['created_at']}')?.toUtc() ?? DateTime.now().toUtc(); // the real moment; shown in Saudi time below
  d.total = toNum(r['total']).toDouble();
  d.paid = toNum(r['paid_amount']).toDouble();
  final cid = r['customer_id']?.toString();
  try {
    if (cid != null) {
      final c = await db.from('pos_customers').select('vat_number').eq('id', cid).maybeSingle();
      final v = '${c?['vat_number'] ?? ''}'.trim();
      if (v.isNotEmpty) d.customerVat = v;
    }
  } catch (e, st) {
    logError('invoice:83', e, st);
  }
  double currentDue = 0;
  if (cid != null) {
    try {
      currentDue = (await fetchCustomerBalance(cid)).currentDue;
    } catch (e, st) {
      logError('invoice customer balance', e, st);
      toast('Could not load the customer balance — previous due is not shown on this invoice.', error: true);
    }
  }
  d.previousDue = (currentDue - toNum(r['due_amount'])).clamp(0, double.infinity).toDouble();
  d.newDue = currentDue;
  final ret = <String, double>{};
  try {
    for (final x in rows(await db.from('sale_returned_qty_v').select('item_key,returned_qty').eq('sale_id', saleId))) {
      ret['${x['item_key']}'] = toNum(x['returned_qty']).toDouble();
    }
  } catch (e, st) {
    logError('invoice returned qty', e, st);
    toast('Could not load returns — returned quantities are not shown on this invoice.', error: true);
  }
  d.items = [
    for (final it in (r['items'] as List? ?? []))
      InvoiceItem('${it['name'] ?? ''}', toNum(it['qty']).toDouble(), toNum(it['price']).toDouble(), toNum(it['free_qty']).toDouble(),
          ret['${it['product_id'] ?? it['name']}'] ?? 0),
  ];
  try {
    final s = await db.from('zatca_seller_profile').select().eq('id', 1).maybeSingle();
    if (s != null) {
      d.sellerName = or(s['legal_name'], d.sellerName);
      d.sellerNameAr = '${s['legal_name_ar'] ?? ''}';
      d.sellerVat = or(s['vat_number'], d.sellerVat);
      d.sellerCr = '${s['cr_number'] ?? ''}';
      final addr = [s['building_no'], s['street'], s['district'], s['city'], s['postal_code']].where((x) => x != null && '$x'.isNotEmpty).join(', ');
      if (addr.isNotEmpty) d.sellerAddress = addr;
      d.sellerPhone = '${s['phone'] ?? ''}';
      d.logoUrl = s['logo_url']?.toString();
    }
  } catch (e, st) {
    logError('invoice:121', e, st);
  }
  final t = saleVatTotals([for (final it in d.items) (price: it.price, qty: it.qty, freeQty: it.freeQty)], d.total);
  d.subtotal = t.subtotal / 100;
  d.discount = t.discount / 100;
  d.taxable = t.taxable / 100;
  d.vat = t.vat / 100;
  d.grand = t.grand / 100;
  return d;
}

class InvoiceReceipt extends StatelessWidget {
  final InvoiceData d;
  const InvoiceReceipt(this.d, {super.key});

  @override
  Widget build(BuildContext context) {
    const black = Color(0xFF111111);
    const ts = TextStyle(color: black, fontSize: 11, height: 1.3);
    final b = ts.copyWith(fontWeight: FontWeight.w700);
    Widget row(String l, String v, {bool bold = false, Color? c}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 1),
          child: Row(children: [Expanded(child: Text(l, style: bold ? b : ts)), Text(v, style: (bold ? b : ts).copyWith(color: c))]),
        );
    const dash = Padding(padding: EdgeInsets.symmetric(vertical: 4), child: Divider(height: 1, color: Colors.black54));
    final qr = zatcaTlv(d.sellerName, d.sellerVat, d.when.toUtc().toIso8601String(), d.grand.toStringAsFixed(2), d.vat.toStringAsFixed(2));
    return Container(
      width: 302,
      color: Colors.white,
      padding: const EdgeInsets.all(10),
      child: DefaultTextStyle(
        style: ts,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (d.logoUrl != null) Center(child: Image.network(d.logoUrl!, height: 50, errorBuilder: (_, __, ___) => const SizedBox())),
          if (d.sellerNameAr.isNotEmpty) Text(d.sellerNameAr, textAlign: TextAlign.center, style: b.copyWith(fontSize: 14)),
          Text(d.sellerName, textAlign: TextAlign.center, style: b.copyWith(fontSize: 13)),
          Text(d.sellerAddress, textAlign: TextAlign.center),
          if (d.sellerPhone.isNotEmpty) Text('Mobile / رقم الجوال: ${d.sellerPhone}', textAlign: TextAlign.center),
          Text('VAT / الرقم الضريبي: ${d.sellerVat}', textAlign: TextAlign.center),
          if (d.sellerCr.isNotEmpty) Text('CR / السجل التجاري: ${d.sellerCr}', textAlign: TextAlign.center),
          dash,
          Text('Simplified Tax Invoice / فاتورة ضريبية مبسطة', textAlign: TextAlign.center, style: b),
          dash,
          row('Invoice No / رقم الفاتورة', d.invoiceNumber, bold: true),
          row('Date / التاريخ', fmtDateTime(d.when)),
          row('Customer / العميل', d.customerName),
          if (d.customerMobile != null && d.customerMobile!.isNotEmpty) row('Mobile / الجوال', d.customerMobile!),
          if (d.customerVat != null) row('Customer VAT', d.customerVat!),
          row('Payment / الدفع', d.paymentMethod.toUpperCase()),
          dash,
          Row(children: [
            Expanded(flex: 46, child: Text('Item / الصنف', style: b)),
            Expanded(flex: 16, child: Text('Qty', textAlign: TextAlign.center, style: b)),
            Expanded(flex: 18, child: Text('Rate', textAlign: TextAlign.right, style: b)),
            Expanded(flex: 20, child: Text('Total', textAlign: TextAlign.right, style: b)),
          ]),
          dash,
          for (final it in d.items) ...[
            Text(it.name, style: b),
            Row(children: [
              const Expanded(flex: 46, child: SizedBox()),
              Expanded(flex: 16, child: Text(it.qty.toStringAsFixed(2), textAlign: TextAlign.center)),
              Expanded(flex: 18, child: Text(money(it.price), textAlign: TextAlign.right)),
              Expanded(flex: 20, child: Text(money((it.qty - (it.freeQty > it.qty ? it.qty : it.freeQty)) * it.price), textAlign: TextAlign.right, style: b)),
            ]),
            if (it.freeQty > 0)
              Text('Qty ${num2(it.qty)} · FREE ${num2(it.freeQty)} · Chargeable ${num2(it.qty - it.freeQty)}',
                  style: ts.copyWith(fontSize: 10, color: const Color(0xFF047857), fontWeight: FontWeight.w700)),
            if (it.returnedQty > 0)
              Text('Returned: ${it.returnedQty.toStringAsFixed(2)} · Net Sold: ${(it.qty - it.returnedQty).clamp(0, double.infinity).toStringAsFixed(2)}',
                  style: ts.copyWith(fontSize: 10, color: const Color(0xFFB45309), fontWeight: FontWeight.w600)),
            const Divider(height: 6, color: Colors.black26),
          ],
          if (d.discount > 0) ...[
            row('Goods / المجموع', money(d.subtotal)),
            row('Discount / الخصم', '− ${money(d.discount)}'),
          ],
          row('Total excl. VAT / الإجمالي بدون الضريبة', money(d.taxable)),
          row('VAT 15% / ضريبة القيمة المضافة', money(d.vat)),
          row('Total incl. VAT / الإجمالي', 'SAR ${money(d.grand)}', bold: true),
          dash,
          row('Previous due / الرصيد السابق', money(d.previousDue)),
          row('Paid / المدفوع', money(d.paid)),
          row('Current due / الرصيد الحالي', money(d.newDue), bold: true, c: d.newDue > 0 ? const Color(0xFFB91C1C) : null),
          const SizedBox(height: 8),
          Center(child: QrImageView(data: qr, size: 120, backgroundColor: Colors.white)),
          const SizedBox(height: 4),
          const Text('Thank you / شكراً لكم', textAlign: TextAlign.center),
        ]),
      ),
    );
  }
}

/// Shows the invoice preview with Share; shares PNG (WhatsApp-friendly).
Future<void> shareSaleInvoice(BuildContext context, String saleId) async {
  final d = await buildInvoiceFromSale(saleId);
  if (d == null) {
    toast('Sale not found', error: true);
    return;
  }
  if (!context.mounted) return;
  final key = GlobalKey();
  await showSheet(
    context,
    (c) => Column(mainAxisSize: MainAxisSize.min, children: [
      Flexible(child: SingleChildScrollView(child: Center(child: RepaintBoundary(key: key, child: InvoiceReceipt(d))))),
      Padding(
        padding: const EdgeInsets.all(12),
        child: FilledButton.icon(
          key: const Key('inv-share'),
          icon: const Icon(Lucide.share2),
          label: const Text('Share'),
          onPressed: () async {
            try {
              final ro = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
              final img = await ro.toImage(pixelRatio: 3);
              final bytes = (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
              final dir = await getTemporaryDirectory();
              final f = File('${dir.path}/invoice_${d.invoiceNumber.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_')}.png');
              await f.writeAsBytes(bytes);
              await Share.shareXFiles([XFile(f.path)], text: 'Invoice ${d.invoiceNumber} · SAR ${money(d.grand)}');
            } catch (e) {
              toastError(e);
            }
          },
        ),
      ),
    ]),
  );
}

/// Same as the web's normalizeMobile (lib/whatsapp.ts): digits only, 00 → drop, leading 0 → 966.
String normalizeMobile(String input) {
  final d = input.replaceAll(RegExp(r'\D'), '');
  if (d.isEmpty) return '';
  if (d.startsWith('00')) return d.substring(2);
  if (d.startsWith('0')) return '966${d.substring(1)}';
  return d;
}

const _waShare = MethodChannel('shriah/wa_share');

/// Wholesale → Recent entries WhatsApp button (web sendAm80ToWhatsApp): sends the 80mm invoice as a picture
/// or a PDF straight into the customer's WhatsApp chat, file attached. Falls back to the share sheet.
Future<void> sendSaleInvoiceToWhatsApp(BuildContext context, String saleId, String kind) async {
  final d = await buildInvoiceFromSale(saleId);
  if (d == null) {
    toast('Sale not found', error: true);
    return;
  }
  if (!context.mounted) return;
  final key = GlobalKey();
  Future<void> send(BuildContext c) async {
    try {
      await WidgetsBinding.instance.endOfFrame;
      final ro = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final img = await ro.toImage(pixelRatio: 3);
      final png = (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
      final dir = await getTemporaryDirectory();
      final base = 'invoice_${d.invoiceNumber.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_')}';
      late File f;
      late String mime;
      if (kind == 'pdf') {
        final doc = pw.Document();
        final pic = pw.MemoryImage(png);
        const w = 80 * PdfPageFormat.mm;
        doc.addPage(
            pw.Page(pageFormat: PdfPageFormat(w, w * img.height / img.width), margin: pw.EdgeInsets.zero, build: (_) => pw.Image(pic, fit: pw.BoxFit.fill)));
        f = File('${dir.path}/$base.pdf');
        await f.writeAsBytes(await doc.save());
        mime = 'application/pdf';
      } else {
        f = File('${dir.path}/$base.png');
        await f.writeAsBytes(png);
        mime = 'image/png';
      }
      final cap = 'Invoice #${d.invoiceNumber} — ${d.customerName.isEmpty ? 'Customer' : d.customerName}';
      if (c.mounted) Navigator.of(c).pop();
      try {
        await _waShare.invokeMethod('share', {'path': f.path, 'mime': mime, 'text': cap, 'phone': normalizeMobile(d.customerMobile ?? '')});
      } catch (e, st) {
        logError('whatsapp invoice share', e, st);
        await Share.shareXFiles([XFile(f.path, mimeType: mime)], text: cap);
      }
    } catch (e) {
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
      Flexible(child: SingleChildScrollView(child: Center(child: RepaintBoundary(key: key, child: InvoiceReceipt(d))))),
      const Padding(padding: EdgeInsets.all(12), child: LinearProgressIndicator()),
    ]);
  });
}
