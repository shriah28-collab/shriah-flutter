// Shared PDF / Excel export helpers (replaces jsPDF + autoTable + SheetJS in the web app).
import 'dart:io';

import 'package:excel/excel.dart' as xl;
import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import 'format.dart';

const appName = 'ShRiAh Group';

pw.ThemeData? _theme;

Future<pw.ThemeData> pdfTheme() async {
  if (_theme != null) return _theme!;
  Future<pw.Font> f(String n) async => pw.Font.ttf(await rootBundle.load('assets/fonts/$n.ttf'));
  final reg = await f('NotoSans-Regular'), bold = await f('NotoSans-Bold');
  final ar = await f('NotoSansArabic-Regular'), arB = await f('NotoSansArabic-Bold');
  _theme = pw.ThemeData.withFont(base: reg, bold: bold, fontFallback: [ar, arB]);
  return _theme!;
}

final _arabic = RegExp(r'[؀-ۿ]');

/// Text that flips to RTL when it contains Arabic.
pw.Widget ptext(String s, {double size = 9, bool bold = false, PdfColor? color, pw.TextAlign? align}) => pw.Text(
      plain(s),
      textDirection: _arabic.hasMatch(s) ? pw.TextDirection.rtl : pw.TextDirection.ltr,
      textAlign: align,
      style: pw.TextStyle(fontSize: size, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal, color: color),
    );

String xMoney(dynamic v) => NumberFormat('#,##0.00').format(toNum(v));

pw.Widget pdfHeader(String title, {String? subtitle, String branch = 'Head Office'}) {
  final now = DateFormat('dd/MM/yyyy, hh:mm a').format(riyadhNow());
  return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
    pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
      pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        ptext(appName, size: 14, bold: true),
        ptext('Branch: $branch', size: 10),
      ]),
      ptext('Generated: $now', size: 9),
    ]),
    pw.Divider(color: PdfColors.grey500, thickness: .5),
    ptext(title, size: 13, bold: true),
    if (subtitle != null) ptext(subtitle, size: 10, color: PdfColors.grey700),
    pw.SizedBox(height: 8),
  ]);
}

pw.Widget pdfTable(List<String> head, List<List<String>> body, {Set<int> right = const {}, Map<int, double>? widths, double size = 8}) {
  return pw.Table(
    border: pw.TableBorder.all(color: PdfColors.grey400, width: .4),
    columnWidths: widths?.map((k, v) => MapEntry(k, pw.FlexColumnWidth(v))),
    children: [
      pw.TableRow(
        decoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFF0F766E)),
        children: [
          for (var i = 0; i < head.length; i++)
            pw.Padding(
                padding: const pw.EdgeInsets.all(4),
                child: ptext(head[i], size: size, bold: true, color: PdfColors.white, align: right.contains(i) ? pw.TextAlign.right : null))
        ],
      ),
      for (var r = 0; r < body.length; r++)
        pw.TableRow(
          decoration: pw.BoxDecoration(color: r.isOdd ? const PdfColor.fromInt(0xFFF3F4F6) : null),
          children: [
            for (var i = 0; i < body[r].length; i++)
              pw.Padding(padding: const pw.EdgeInsets.all(4), child: ptext(body[r][i], size: size, align: right.contains(i) ? pw.TextAlign.right : null))
          ],
        ),
    ],
  );
}

pw.Widget pdfSummary(List<List<String>> kv, {String title = 'Summary'}) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.SizedBox(height: 14),
      ptext(title, size: 12, bold: true),
      pw.SizedBox(height: 4),
      pw.Table(
        border: pw.TableBorder.all(color: PdfColors.grey400, width: .4),
        columnWidths: const {0: pw.FixedColumnWidth(220), 1: pw.FlexColumnWidth()},
        children: [
          for (final r in kv)
            pw.TableRow(children: [
              pw.Padding(padding: const pw.EdgeInsets.all(5), child: ptext(r[0], size: 10, bold: true)),
              pw.Padding(padding: const pw.EdgeInsets.all(5), child: ptext(r[1], size: 10, align: pw.TextAlign.right)),
            ]),
        ],
      ),
    ]);

Future<File> buildPdf(String fileName, List<pw.Widget> body, {bool landscape = false, String footer = '$appName · Head Office', PdfPageFormat? format}) async {
  final doc = pw.Document(theme: await pdfTheme());
  final fmt = format ?? (landscape ? PdfPageFormat.a4.landscape : PdfPageFormat.a4);
  doc.addPage(pw.MultiPage(
    pageFormat: fmt,
    margin: const pw.EdgeInsets.fromLTRB(28, 28, 28, 36),
    footer: (c) => pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
      ptext(footer, size: 8, color: PdfColors.grey600),
      ptext('Page ${c.pageNumber} of ${c.pagesCount}', size: 8, color: PdfColors.grey600),
    ]),
    build: (_) => body,
  ));
  return _write(fileName, await doc.save());
}

Future<File> buildPdfPages(String fileName, List<pw.Page> pages) async {
  final doc = pw.Document(theme: await pdfTheme());
  for (final p in pages) {
    doc.addPage(p);
  }
  return _write(fileName, await doc.save());
}

Future<File> _write(String name, List<int> bytes) async {
  final dir = await getTemporaryDirectory();
  final f = File('${dir.path}/${name.replaceAll(RegExp(r'[^\w\-. ]'), '_')}');
  await f.writeAsBytes(bytes, flush: true);
  return f;
}

Future<void> shareBytes(List<int> bytes, String name, String mime) async {
  final f = await _write(name, bytes);
  await Share.shareXFiles([XFile(f.path, mimeType: mime)]);
}

Future<void> shareManyBytes(List<({List<int> bytes, String name, String mime})> files) async {
  final out = <XFile>[];
  for (final x in files) {
    out.add(XFile((await _write(x.name, x.bytes)).path, mimeType: x.mime));
  }
  await Share.shareXFiles(out);
}

Future<void> shareFile(File f, {String? text}) async {
  final mime = f.path.endsWith('.pdf')
      ? 'application/pdf'
      : f.path.endsWith('.xlsx')
          ? 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
          : null;
  await Share.shareXFiles([XFile(f.path, mimeType: mime)], text: text);
}

Future<void> sharePdf(String fileName, List<pw.Widget> body, {bool landscape = false, String? text}) async =>
    shareFile(await buildPdf(fileName, body, landscape: landscape), text: text);

/// sheets: sheet name → rows (first row = header). Numbers stay numbers.
Future<void> shareExcel(String fileName, Map<String, List<List<Object?>>> sheets) async {
  final book = xl.Excel.createExcel();
  final first = book.getDefaultSheet();
  var i = 0;
  for (final e in sheets.entries) {
    final name = e.key.length > 31 ? e.key.substring(0, 31) : e.key;
    if (i == 0 && first != null) book.rename(first, name);
    final sh = book[name];
    for (final r in e.value) {
      sh.appendRow([
        for (final c in r)
          c == null
              ? xl.TextCellValue('')
              : c is num
                  ? (c is int ? xl.IntCellValue(c) : xl.DoubleCellValue(c.toDouble()))
                  : xl.TextCellValue(plain('$c')),
      ]);
    }
    i++;
  }
  final bytes = book.save()!;
  await shareFile(await _write(fileName, bytes));
}
