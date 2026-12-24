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
  bool withDuplicates = false;
  List<_Row> get _chosen => rowsP.where((x) => x.errors.isEmpty && (withDuplicates || !x.duplicate)).toList();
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
        table = [
          for (final r in sheet.rows) [for (final c in r) _cell(c)]
        ];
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
        final amounts = [
          for (final f in const ['posSale', 'cashSale', 'bankSale', 'creditSale']) _parseNum(get(row, f))
        ];
        final x = _Row(i + 1, _parseDate(get(row, 'date')), '${get(row, 'shopName') ?? ''}'.trim(), '${get(row, 'cashierName') ?? ''}'.trim(), amounts[0] ?? 0,
            amounts[1] ?? 0, amounts[2] ?? 0, amounts[3] ?? 0);
        if (amounts.contains(null)) x.errors.add('An amount is not a number');
        if (x.date.isNotEmpty && x.date.compareTo(riyadhToday()) > 0) x.errors.add('The date is in the future');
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
        final ex = rows(await fetchAllRows(() => db
            .from('shop_entries')
            .select('txn_date,shop_id,cashier_id,cash_sale,bank_sale,credit_sale')
            .eq('entry_type', 'sale')
            .eq('is_deleted', false)
            .gte('txn_date', dates.first)
            .lte('txn_date', dates.last)
            .order('id')));
        String key(String d, String? s, String? c, double t) => '$d|$s|${c ?? ''}|${t.toStringAsFixed(2)}';
        final dup = {
          for (final e in ex)
            key('${e['txn_date']}', '${e['shop_id']}', e['cashier_id']?.toString(),
                toNum(e['cash_sale']) + toNum(e['bank_sale']) + toNum(e['credit_sale']).toDouble())
        };
        for (final x in parsed.where((x) => x.errors.isEmpty)) {
          if (!dup.add(key(x.date, x.shopId, x.cashierId, x.total))) {
            x.duplicate = true;
            x.warnings.add('Possible duplicate');
          }
        }
      }
      safeSet(() {
        rowsP = parsed;
        stage = 'preview';
      });
    } catch (e) {
      toast('Failed to read file: $e', error: true);
    }
  }

  Future<void> _import() async {
    final valid = _chosen;
    if (valid.isEmpty) return toast('No valid rows to import', error: true);
    setState(() {
      stage = 'importing';
      progress = 0;
    });
    final failed = <(int, String)>[];
    var ok = 0;
    for (var i = 0; i < valid.length; i += 25) {
      final batch = valid.skip(i).take(25).toList();
      Future<void> send(List<_Row> l) => Books.shopEntries.addAll([
            for (final x in l)
              {
                'id': x.id,
                'txn_date': x.date,
                'shop_id': x.shopId,
                'cashier_id': x.cashierId,
                'entry_type': 'sale',
                'pos_sale': x.pos,
                'cash_sale': x.cash,
                'bank_sale': x.bank,
                'credit_sale': x.credit,
                'difference': x.diff,
                'purchase_amount': 0,
                'expense_amount': 0,
                'withdraw_amount': 0,
                'notes': 'Imported from file',
                'created_by': AppSession.instance.user!.id,
              },
          ]);
      try {
        await send(batch);
        ok += batch.length;
      } catch (_) {
        // One bad row stops its whole group, so each row of the group is tried alone and gets its own answer.
        for (final x in batch) {
          try {
            await send([x]);
            ok++;
          } catch (e) {
            '$e'.contains('23505') ? ok++ : failed.add((x.idx, friendlyError(e)));
          }
        }
      }
      safeSet(() => progress = (i + batch.length) / valid.length);
    }
    safeSet(() {
      result = (ok: ok, failed: failed);
      stage = 'done';
    });
    if (ok > 0) {
      widget.onDone();
      toast('Imported $ok sale${ok == 1 ? '' : 's'}');
    }
    if (failed.isNotEmpty) toast('${failed.length} row${failed.length == 1 ? '' : 's'} failed', error: true);
  }

  static const _green = AppColors.success, _amber = AppColors.warning;

  Widget _box(List<Widget> children, {Color? tone, EdgeInsets padding = const EdgeInsets.all(12)}) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: padding,
        decoration: BoxDecoration(
            color: (tone ?? AppColors.soft).withValues(alpha: tone == null ? .3 : .05),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: tone?.withValues(alpha: .3) ?? AppColors.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );

  Widget _stat(String label, int v, Color tone) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration:
              BoxDecoration(color: tone.withValues(alpha: .05), borderRadius: BorderRadius.circular(16), border: Border.all(color: tone.withValues(alpha: .3))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr(label).toUpperCase(),
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, letterSpacing: .5, color: AppColors.muted)),
            Text('$v', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          ]),
        ),
      );

  Widget _status(_Row x) {
    final (String t, Color c) = x.errors.isNotEmpty ? ('Error', AppColors.danger) : (x.duplicate ? ('Dup', _amber) : ('OK', _green));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(color: c.withValues(alpha: .15), borderRadius: BorderRadius.circular(99)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(t == 'OK' ? Lucide.circleCheck : Lucide.triangleAlert, size: 10, color: c),
        const SizedBox(width: 3),
        Text(tr(t), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c)),
      ]),
    );
  }

  Widget _tableView() {
    Text c(String t, {Color? color, bool bold = false}) =>
        Text(t.isEmpty ? '—' : t, style: TextStyle(fontSize: 12, fontWeight: bold ? FontWeight.w600 : FontWeight.w400, color: color));
    DataColumn h(String t, {bool n = false}) => DataColumn(numeric: n, label: Text(tr(t), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)));
    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .4),
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
      child: SingleChildScrollView(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            headingRowHeight: 34,
            dataRowMinHeight: 32,
            dataRowMaxHeight: 36,
            columnSpacing: 16,
            horizontalMargin: 10,
            headingRowColor: WidgetStatePropertyAll(AppColors.soft),
            columns: [
              h('#'),
              h('Date'),
              h('Shop'),
              h('Cashier'),
              h('POS', n: true),
              h('Cash', n: true),
              h('Bank', n: true),
              h('Credit', n: true),
              h('Total', n: true),
              h('+/-', n: true),
              h('Status')
            ],
            rows: [
              for (final x in rowsP)
                DataRow(
                  color: WidgetStatePropertyAll(
                      x.errors.isNotEmpty ? AppColors.danger.withValues(alpha: .05) : (x.duplicate ? AppColors.warning.withValues(alpha: .05) : null)),
                  cells: [
                    DataCell(c('${x.idx}', color: AppColors.muted)),
                    DataCell(c(x.date, color: x.date.isEmpty ? AppColors.danger : null)),
                    DataCell(c(x.shopName, color: x.shopName.isEmpty ? AppColors.danger : null)),
                    DataCell(c(x.cashierName)),
                    for (final v in [x.pos, x.cash, x.bank, x.credit]) DataCell(c(num2(v))),
                    DataCell(c(num2(x.total), bold: true)),
                    DataCell(c(num2(x.diff), color: x.diff > 0 ? _green : (x.diff < 0 ? AppColors.danger : null))),
                    DataCell(_status(x)),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final valid = _chosen, dups = rowsP.where((x) => x.duplicate).length;
    final bad = rowsP.where((x) => x.errors.isNotEmpty).toList();
    final grey = TextStyle(fontSize: 12, color: AppColors.muted);
    const bold = TextStyle(fontSize: 14, fontWeight: FontWeight.w600);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const PopupTitle('Import Shop Sales', icon: Lucide.fileSpreadsheet),
      Flexible(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (stage == 'upload') ...[
              InkWell(
                key: const Key('si-pick'),
                onTap: _pick,
                borderRadius: BorderRadius.circular(16),
                child: DottedBox(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 30, horizontal: 16),
                    child: Column(children: [
                      Icon(Lucide.upload, size: 40, color: AppColors.muted),
                      const SizedBox(height: 12),
                      Text(tr('Tap to choose an Excel / CSV file'), style: bold),
                      const SizedBox(height: 3),
                      Text(tr('Supports .xlsx and .csv'), style: grey),
                    ]),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              _box([
                Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(tr('Need a starting point?'), style: bold),
                      Text(tr('Download a pre-filled template with the right columns.'), style: grey),
                    ]),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                      onPressed: () => _template().catchError((e) => toastError(e)), icon: const Icon(Lucide.download, size: 14), label: Text(tr('Template'))),
                ]),
              ]),
              _box([
                Text(tr('Expected columns'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                Text('Date · Shop Name · Cashier Name · POS Sale · Cash Sale · Bank Sale · Credit Sale', style: grey),
              ]),
            ],
            if (stage == 'preview') ...[
              Row(children: [
                Expanded(
                  child: Text.rich(
                    TextSpan(children: [
                      TextSpan(text: fileName, style: const TextStyle(fontWeight: FontWeight.w600)),
                      TextSpan(text: ' · ${rowsP.length} ${tr('rows')}', style: TextStyle(color: AppColors.muted))
                    ]),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                TextButton.icon(
                    onPressed: () => setState(() => stage = 'upload'),
                    icon: const Icon(Lucide.x, size: 13),
                    label: Text(tr('Change file'), style: const TextStyle(fontSize: 13))),
              ]),
              const SizedBox(height: 6),
              Row(children: [
                _stat('Valid', valid.length, _green),
                const SizedBox(width: 8),
                _stat('Errors', bad.length, AppColors.danger),
                const SizedBox(width: 8),
                _stat('Duplicates', dups, AppColors.warning),
              ]),
              const SizedBox(height: 12),
              if (dups > 0)
                CheckboxListTile(
                  key: const Key('si-dups'),
                  value: withDuplicates,
                  onChanged: (v) => setState(() => withDuplicates = v ?? false),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(tr('Import the duplicates too'), style: bold),
                  subtitle: Text(tr('The same date, shop, cashier and total is already saved. These rows are skipped unless you tick this.'), style: grey),
                ),
              _tableView(),
              if (bad.isNotEmpty)
                _box(tone: AppColors.danger, [
                  Text('${bad.length} ${tr('row(s) will be skipped:')}',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.danger)),
                  for (final x in bad.take(5)) Text('${tr('Row')} ${x.idx}: ${x.errors.map(tr).join('; ')}', style: grey),
                  if (bad.length > 5) Text('… +${bad.length - 5}', style: grey),
                ]),
            ],
            if (stage == 'importing') ...[
              const SizedBox(height: 30),
              const Center(child: CircularProgressIndicator()),
              const SizedBox(height: 16),
              Text('${tr('Importing…')} (${valid.length})', textAlign: TextAlign.center, style: bold),
              const SizedBox(height: 14),
              LinearProgressIndicator(value: progress, minHeight: 8, borderRadius: BorderRadius.circular(8), backgroundColor: AppColors.soft),
              const SizedBox(height: 10),
              Text('${(progress * 100).round()}%', textAlign: TextAlign.center, style: grey),
              const SizedBox(height: 30),
            ],
            if (stage == 'done' && result != null) ...[
              const SizedBox(height: 16),
              Center(
                child: Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: _green.withValues(alpha: .15)),
                    child: const Icon(Lucide.circleCheck, size: 28, color: _green)),
              ),
              const SizedBox(height: 12),
              Text(tr('Import complete'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
              Text('${result!.ok} ${tr('imported')} · ${result!.failed.length} ${tr('failed')}',
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: AppColors.muted)),
              const SizedBox(height: 16),
              if (result!.failed.isNotEmpty)
                _box(tone: AppColors.danger, [
                  Text(tr('Failed rows'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.danger)),
                  for (final f in result!.failed) Text('${tr('Row')} ${f.$1}: ${f.$2}', style: grey),
                ]),
            ],
          ]),
        ),
      ),
      if (stage != 'importing')
        Padding(
          padding: EdgeInsets.fromLTRB(20, 8, 20, 16 + MediaQuery.paddingOf(context).bottom),
          child: Row(children: [
            if (stage != 'done') Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel')))),
            if (stage == 'preview') ...[
              const SizedBox(width: 12),
              Expanded(
                  child: FilledButton(
                      key: const Key('si-import'), onPressed: valid.isEmpty ? null : _import, child: Text('${tr('Import')} ${valid.length} ${tr('valid')}'))),
            ],
            if (stage == 'done') Expanded(child: FilledButton(onPressed: () => Navigator.pop(context), child: Text(tr('Done')))),
          ]),
        ),
    ]);
  }
}
