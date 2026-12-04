// Port of components/shop-import-dialog.tsx: import shop sales from an Excel / CSV file.
import 'dart:convert';

import 'package:excel/excel.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../core/calc.dart';
import '../../core/export_kit.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';

const _headerMap = {
  'date': 'date', 'txn date': 'date', 'transaction date': 'date', 'sale date': 'date',
  'shop': 'shopName', 'shop name': 'shopName', 'store': 'shopName', 'store name': 'shopName',
  'cashier': 'cashierName', 'cashier name': 'cashierName', 'employee': 'cashierName',
  'pos': 'posSale', 'pos sale': 'posSale', 'pos sales': 'posSale',
  'cash': 'cashSale', 'cash sale': 'cashSale', 'cash sales': 'cashSale',
  'bank': 'bankSale', 'bank sale': 'bankSale', 'bank sales': 'bankSale', 'card': 'bankSale', 'card sale': 'bankSale',
  'credit': 'creditSale', 'credit sale': 'creditSale', 'credit sales': 'creditSale', 'due': 'creditSale',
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

double _parseNum(dynamic v) => v is num ? v.toDouble() : (double.tryParse('${v ?? ''}'.replaceAll(RegExp(r'[^\d.\-]'), '')) ?? 0);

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
  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _ShopImportPage(onDone: () => imported = true)));
  return imported;
}

class _ShopImportPage extends StatefulWidget {
  final VoidCallback onDone;
  const _ShopImportPage({required this.onDone});
  @override
  State<_ShopImportPage> createState() => _ShopImportPageState();
}

class _ShopImportPageState extends State<_ShopImportPage> {
  String stage = 'upload', fileName = '';
  List<_Row> rowsP = [];
  double progress = 0;
  ({int ok, List<(int, String)> failed})? result;

  Future<void> _template() async {
    final shops = rows(await db.from('shops').select('name').eq('is_deleted', false).order('name'));
    await shareExcel('shop-sales-template.xlsx', {
      'Shop Sales': [
        ['Date', 'Shop Name', 'Cashier Name', 'POS Sale', 'Cash Sale', 'Bank Sale', 'Credit Sale'],
        [riyadhToday(), shops.isEmpty ? 'Shop A' : '${shops.first['name']}', '', 0, 0, 0, 0],
      ],
    });
  }

  Future<void> _pick() async {
    try {
      final f = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['xlsx', 'csv'], withData: true);
      final file = f?.files.single;
      if (file?.bytes == null) return;
      fileName = file!.name;
      List<List<dynamic>> table;
      if (file.name.toLowerCase().endsWith('.csv')) {
        table = _csv(utf8.decode(file.bytes!, allowMalformed: true));
      } else {
        final ex = Excel.decodeBytes(file.bytes!);
        final sheet = ex.tables.values.first;
        table = [for (final r in sheet.rows) [for (final c in r) _cell(c)]];
      }
      if (table.length < 2) return toast('File has no rows', error: true);
      final header = [for (final h in table.first) _headerMap[_norm('${h ?? ''}')]];
      dynamic get(List<dynamic> r, String field) {
        final i = header.indexOf(field);
        return i < 0 || i >= r.length ? null : r[i];
      }

      final r = await Future.wait<dynamic>([
        db.from('shops').select('id,name').eq('is_deleted', false),
        db.from('cashiers').select('id,name,shop_id').eq('is_deleted', false),
      ]);
      final shopByName = {for (final s in rows(r[0])) '${s['name']}'.toLowerCase().trim(): '${s['id']}'};
      final cashierBy = {for (final c in rows(r[1])) '${c['shop_id']}::${'${c['name']}'.toLowerCase().trim()}': '${c['id']}'};
      final parsed = <_Row>[];
      for (var i = 1; i < table.length; i++) {
        final row = table[i];
        if (row.every((c) => c == null || '$c'.trim().isEmpty)) continue;
        final x = _Row(i + 1, _parseDate(get(row, 'date')), '${get(row, 'shopName') ?? ''}'.trim(), '${get(row, 'cashierName') ?? ''}'.trim(), _parseNum(get(row, 'posSale')), _parseNum(get(row, 'cashSale')),
            _parseNum(get(row, 'bankSale')), _parseNum(get(row, 'creditSale')));
        if (x.date.isEmpty) x.errors.add('Invalid/missing date');
        if (x.shopName.isEmpty) x.errors.add('Missing shop');
        x.shopId = x.shopName.isEmpty ? null : shopByName[x.shopName.toLowerCase()];
        if (x.shopName.isNotEmpty && x.shopId == null) x.errors.add('Unknown shop "${x.shopName}"');
        if (x.shopId != null && x.cashierName.isNotEmpty) {
          x.cashierId = cashierBy['${x.shopId}::${x.cashierName.toLowerCase()}'];
          if (x.cashierId == null) x.warnings.add('Unknown cashier "${x.cashierName}"');
        }
        if (x.total + x.pos == 0) x.errors.add('All amounts are zero');
        parsed.add(x);
      }
      final dates = parsed.where((x) => x.date.isNotEmpty).map((x) => x.date).toList()..sort();
      if (dates.isNotEmpty) {
        final ex = rows(await fetchAllRows(() => db.from('shop_entries').select('txn_date,shop_id,cashier_id,cash_sale,bank_sale,credit_sale').eq('entry_type', 'sale').eq('is_deleted', false).gte('txn_date', dates.first).lte('txn_date', dates.last).order('id')));
        String key(String d, String? s, String? c, double t) => '$d|$s|${c ?? ''}|${t.toStringAsFixed(2)}';
        final dup = {for (final e in ex) key('${e['txn_date']}', '${e['shop_id']}', e['cashier_id']?.toString(), toNum(e['cash_sale']) + toNum(e['bank_sale']) + toNum(e['credit_sale']).toDouble())};
        for (final x in parsed) {
          if (x.shopId != null && dup.contains(key(x.date, x.shopId, x.cashierId, x.total))) {
            x.duplicate = true;
            x.warnings.add('Possible duplicate');
          }
        }
      }
      setState(() {
        rowsP = parsed;
        stage = 'preview';
      });
    } catch (e) {
      toast('Failed to read file: $e', error: true);
    }
  }

  Future<void> _import() async {
    final valid = rowsP.where((x) => x.errors.isEmpty).toList();
    if (valid.isEmpty) return toast('No valid rows to import', error: true);
    setState(() {
      stage = 'importing';
      progress = 0;
    });
    final failed = <(int, String)>[];
    var ok = 0;
    for (var i = 0; i < valid.length; i += 25) {
      final batch = valid.skip(i).take(25).toList();
      try {
        await db.from('shop_entries').insert([
          for (final x in batch)
            {
              'txn_date': x.date, 'shop_id': x.shopId, 'cashier_id': x.cashierId, 'entry_type': 'sale',
              'pos_sale': x.pos, 'cash_sale': x.cash, 'bank_sale': x.bank, 'credit_sale': x.credit, 'difference': x.diff,
              'purchase_amount': 0, 'expense_amount': 0, 'withdraw_amount': 0, 'notes': 'Imported from file', 'created_by': AppSession.instance.user!.id,
            },
        ]);
        ok += batch.length;
      } catch (e) {
        for (final x in batch) {
          failed.add((x.idx, friendlyError(e)));
        }
      }
      setState(() => progress = (i + batch.length) / valid.length);
    }
    setState(() {
      result = (ok: ok, failed: failed);
      stage = 'done';
    });
    if (ok > 0) {
      widget.onDone();
      toast('Imported $ok sale${ok == 1 ? '' : 's'}');
    }
    if (failed.isNotEmpty) toast('${failed.length} row${failed.length == 1 ? '' : 's'} failed', error: true);
  }

  @override
  Widget build(BuildContext context) {
    final valid = rowsP.where((x) => x.errors.isEmpty).toList();
    final invalid = rowsP.length - valid.length;
    final dups = valid.where((x) => x.duplicate).length;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Import Shop Sales'))),
      body: ListView(padding: const EdgeInsets.all(14), children: [
        if (stage == 'upload') ...[
          InkWell(
            key: const Key('si-pick'),
            onTap: _pick,
            borderRadius: BorderRadius.circular(18),
            child: DottedBox(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 16),
                child: Column(children: [
                  Icon(Icons.upload_file, size: 40, color: AppColors.muted),
                  const SizedBox(height: 10),
                  Text(tr('Tap to choose an Excel / CSV file'), style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text(tr('Supports .xlsx and .csv'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                ]),
              ),
            ),
          ),
          Panel(
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr('Need a starting point?'), style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text(tr('Download a pre-filled template with the right columns.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                ]),
              ),
              OutlinedButton.icon(onPressed: () => _template().catchError((e) => toastError(e)), icon: const Icon(Icons.download, size: 16), label: Text(tr('Template'))),
            ]),
          ),
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('Expected columns'), style: const TextStyle(fontWeight: FontWeight.w600)),
              Text('Date · Shop Name · Cashier Name · POS Sale · Cash Sale · Bank Sale · Credit Sale', style: TextStyle(fontSize: 12, color: AppColors.muted)),
            ]),
          ),
        ],
        if (stage == 'preview') ...[
          Text(fileName, style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            Pill('${valid.length} ${tr('valid')}', color: AppColors.success),
            if (invalid > 0) Pill('$invalid ${tr('with errors')}', color: AppColors.danger),
            if (dups > 0) Pill('$dups ${tr('possible duplicates')}', color: AppColors.warning),
          ]),
          const SizedBox(height: 8),
          for (final x in rowsP)
            Panel(
              padding: const EdgeInsets.all(10),
              margin: const EdgeInsets.symmetric(vertical: 3),
              borderColor: x.errors.isNotEmpty ? AppColors.danger.withValues(alpha: .5) : (x.warnings.isNotEmpty ? AppColors.warning.withValues(alpha: .5) : null),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Text('#${x.idx}', style: TextStyle(fontSize: 11, color: AppColors.muted)),
                  const SizedBox(width: 6),
                  Expanded(child: Text('${x.date.isEmpty ? '—' : x.date} · ${x.shopName}${x.cashierName.isNotEmpty ? ' · ${x.cashierName}' : ''}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13))),
                  Text(sar(x.total), style: const TextStyle(fontWeight: FontWeight.w700)),
                ]),
                Text('POS ${num2(x.pos)} · Cash ${num2(x.cash)} · Bank ${num2(x.bank)} · Credit ${num2(x.credit)} · Diff ${num2(x.diff)}', style: TextStyle(fontSize: 11, color: AppColors.muted)),
                for (final e in x.errors) Text('✕ ${tr(e)}', style: const TextStyle(fontSize: 11.5, color: AppColors.danger)),
                for (final w in x.warnings) Text('⚠ ${tr(w)}', style: const TextStyle(fontSize: 11.5, color: Color(0xFFB45309))),
              ]),
            ),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: OutlinedButton(onPressed: () => setState(() => stage = 'upload'), child: Text(tr('Back')))),
            const SizedBox(width: 8),
            Expanded(child: GradientButton('${tr('Import')} ${valid.length}', key: const Key('si-import'), icon: Icons.arrow_forward, onPressed: valid.isEmpty ? null : _import)),
          ]),
        ],
        if (stage == 'importing') ...[
          const SizedBox(height: 40),
          LinearProgressIndicator(value: progress),
          const SizedBox(height: 10),
          Center(child: Text('${tr('Importing…')} ${(progress * 100).round()}%')),
        ],
        if (stage == 'done' && result != null) ...[
          const SizedBox(height: 20),
          Icon(result!.failed.isEmpty ? Icons.check_circle_outline : Icons.warning_amber_rounded, size: 48, color: result!.failed.isEmpty ? AppColors.success : AppColors.warning),
          const SizedBox(height: 8),
          Center(child: Text('${result!.ok} ${tr('imported')}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
          for (final f in result!.failed) Text('#${f.$1}: ${f.$2}', style: const TextStyle(fontSize: 12, color: AppColors.danger)),
          const SizedBox(height: 12),
          GradientButton(tr('Done'), onPressed: () => Navigator.pop(context)),
        ],
      ]),
    );
  }
}
