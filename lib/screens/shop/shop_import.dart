// Port of components/shop-import-dialog.tsx: import shop sales from an Excel / CSV file.
import 'dart:convert';

import 'package:excel/excel.dart' hide Border, TextSpan;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../ui/lucide.dart';
import '../../core/calc.dart';
import '../../core/export_kit.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';
import '../../core/num_input.dart';
import '../../data/books.dart';

part 'shop_import_page.dart';

const _headerMap = {
  'date': 'date',
  'txn date': 'date',
  'transaction date': 'date',
  'sale date': 'date',
  'shop': 'shopName',
  'shop name': 'shopName',
  'store': 'shopName',
  'store name': 'shopName',
  'cashier': 'cashierName',
  'cashier name': 'cashierName',
  'employee': 'cashierName',
  'pos': 'posSale',
  'pos sale': 'posSale',
  'pos sales': 'posSale',
  'cash': 'cashSale',
  'cash sale': 'cashSale',
  'cash sales': 'cashSale',
  'bank': 'bankSale',
  'bank sale': 'bankSale',
  'bank sales': 'bankSale',
  'card': 'bankSale',
  'card sale': 'bankSale',
  'credit': 'creditSale',
  'credit sale': 'creditSale',
  'credit sales': 'creditSale',
  'due': 'creditSale',
};

String _norm(String h) => h.toLowerCase().trim().replaceAll(RegExp(r'[_\-]+'), ' ').replaceAll(RegExp(r'\s+'), ' ');
String _p2(int n) => '$n'.padLeft(2, '0');

String _parseDate(dynamic v) {
  if (v == null || '$v'.isEmpty) return '';
  if (v is DateTime) return '${v.year}-${_p2(v.month)}-${_p2(v.day)}';
  if (v is num) {
    final d = DateTime(1899, 12, 30).add(Duration(days: v.floor()));
    return '${d.year}-${_p2(d.month)}-${_p2(d.day)}';
  }
  final s = '$v'.trim();
  final iso = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(s);
  if (iso != null) {
    final mo = int.parse(iso[2]!), da = int.parse(iso[3]!);
    if (mo >= 1 && mo <= 12 && da >= 1 && da <= 31) return '${iso[1]}-${_p2(mo)}-${_p2(da)}';
  }
  final m = RegExp(r'^(\d{1,2})[/\-](\d{1,2})[/\-](\d{2,4})$').firstMatch(s);
  if (m != null) {
    final da = int.parse(m[1]!), mo = int.parse(m[2]!);
    final yr = m[3]!.length == 2 ? 2000 + int.parse(m[3]!) : int.parse(m[3]!);
    if (mo >= 1 && mo <= 12 && da >= 1 && da <= 31) return '$yr-${_p2(mo)}-${_p2(da)}';
  }
  return '';
}

/// Empty = 0. Something that is not a number is an error on that row, never a silent 0.
double? _parseNum(dynamic v) =>
    v is num ? v.toDouble() : ('${v ?? ''}'.trim().isEmpty ? 0 : parseNum('$v'.replaceAll(RegExp(r'(sar|sr|ر\.?س\.?|ريال)', caseSensitive: false), '').trim()));

dynamic _cell(Data? c) {
  final v = c?.value;
  return switch (v) {
    null => null,
    TextCellValue() => v.value.text,
    IntCellValue() => v.value,
    DoubleCellValue() => v.value,
    DateCellValue() => DateTime(v.year, v.month, v.day),
    DateTimeCellValue() => DateTime(v.year, v.month, v.day),
    BoolCellValue() => v.value,
    _ => '$v',
  };
}

List<List<dynamic>> _csv(String text) {
  final out = <List<dynamic>>[];
  for (final line in const LineSplitter().convert(text)) {
    if (line.trim().isEmpty) continue;
    final cells = <String>[];
    final sb = StringBuffer();
    var q = false;
    for (var i = 0; i < line.length; i++) {
      final ch = line[i];
      if (ch == '"') {
        if (q && i + 1 < line.length && line[i + 1] == '"') {
          sb.write('"');
          i++;
        } else {
          q = !q;
        }
      } else if (ch == ',' && !q) {
        cells.add(sb.toString());
        sb.clear();
      } else {
        sb.write(ch);
      }
    }
    cells.add(sb.toString());
    out.add(cells);
  }
  return out;
}

class _Row {
  final int idx;
  final String id = uuidV4(); // the same row sent again stays one row
  final String date, shopName, cashierName;
  final double pos, cash, bank, credit;
  String? shopId, cashierId;
  final errors = <String>[], warnings = <String>[];
  bool duplicate = false;
  _Row(this.idx, this.date, this.shopName, this.cashierName, this.pos, this.cash, this.bank, this.credit);
  double get total => cash + bank + credit;
  double get diff => total - pos;
}

Future<bool> showShopImport(BuildContext context) async {
  var imported = false;
  await showSheet<void>(context, (_) => _ShopImportPage(onDone: () => imported = true), drag: false);
  return imported;
}
