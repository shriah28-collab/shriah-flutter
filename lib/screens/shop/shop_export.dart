// Port of src/lib/shop-ledger-pdf.ts + the shop Excel export.
import 'package:pdf/widgets.dart' as pw;

import '../../core/export_kit.dart';
import '../../core/format.dart';
import 'shop_data.dart';
import '../../logic/shop_totals.dart';

String _type(Map e) =>
    switch ('${e['entry_type']}') { 'sale' => 'Sale', 'purchase' => 'Purchase', 'expense' => 'Expense', 'withdraw' => 'Withdraw', _ => '${e['entry_type']}' };
String _time(dynamic iso) {
  final t = DateTime.tryParse('${iso ?? ''}');
  if (t == null) return '';
  final r = t.toUtc().add(const Duration(hours: 3));
  return '${r.hour.toString().padLeft(2, '0')}:${r.minute.toString().padLeft(2, '0')}';
}

Map<String, double> shopTotals(List<Map<String, dynamic>> l) {
  double s(String k) => l.fold<double>(0, (a, e) => a + toNum(e[k]).toDouble());
  final pos = s('pos_sale'), cash = s('cash_sale'), bank = s('bank_sale'), credit = s('credit_sale');
  final pur = s('purchase_amount'), exp = s('expense_amount'), wd = s('withdraw_amount'), diff = s('difference');
  final sale = shopSaleOf(l);
  return {
    'pos': pos,
    'cash': cash,
    'bank': bank,
    'credit': credit,
    'purchase': pur,
    'expense': exp,
    'withdraw': wd,
    'difference': diff,
    'totalSale': sale,
    'netCash': cash + wd - pur - exp,
    'netBank': bank - wd,
    'grand': sale - pur - exp
  };
}

Future<void> exportShopLedgerPdf(ShopData d, List<Map<String, dynamic>> entries, String shopFilter, String rangeLabel) async {
  final ids = entries.map((e) => e['shop_id']).toSet();
  final shops = (shopFilter == 'all' ? d.shops : d.shops.where((s) => s['id'] == shopFilter).toList())
      .where((s) => ids.contains(s['id']) || shopFilter != 'all')
      .toList();
  final body = <pw.Widget>[];
  if (shops.isEmpty) body.add(ptext('No transactions in the selected range.', size: 13));
  for (final shop in shops) {
    final l = entries.where((e) => e['shop_id'] == shop['id']).toList()
      ..sort((a, b) {
        final c = '${a['txn_date']}'.compareTo('${b['txn_date']}');
        return c != 0 ? c : '${a['created_at'] ?? ''}'.compareTo('${b['created_at'] ?? ''}');
      });
    double running = 0;
    final rowsL = [
      for (final e in l)
        () {
          num v(String k) => toNum(e[k]);
          final cashAmt = v('cash_sale') - v('purchase_amount') - v('expense_amount');
          final bankAmt = v('bank_sale') - v('withdraw_amount');
          final due = v('credit_sale');
          final total = v('pos_sale') + v('cash_sale') + v('bank_sale') + v('credit_sale') - v('purchase_amount') - v('expense_amount');
          running += total;
          return [
            '${e['txn_date']}',
            _time(e['created_at']),
            d.cashierName(e['cashier_id']?.toString()) ?? '',
            _type(e),
            '${e['notes'] ?? ''}',
            xMoney(cashAmt),
            xMoney(bankAmt),
            xMoney(total),
            due != 0 ? xMoney(due) : '',
            xMoney(running)
          ];
        }(),
    ];
    final t = shopTotals(l);
    if (body.isNotEmpty) body.add(pw.NewPage());
    body.addAll([
      pdfHeader('Detailed Shop Ledger', subtitle: 'Range: $rangeLabel'),
      ptext('${shop['name']}', size: 13, bold: true),
      ptext('Entries: ${l.length}', size: 9),
      pw.SizedBox(height: 6),
      pdfTable(['Date', 'Time', 'Cashier', 'Type', 'Notes', 'Cash', 'Bank', 'Total', 'Due', 'Running'], rowsL,
          right: {5, 6, 7, 8, 9}, widths: {0: 1.3, 1: .8, 2: 1.2, 3: 1.1, 4: 2.2, 5: 1.1, 6: 1.1, 7: 1.1, 8: 1, 9: 1.2}, size: 7.5),
      pdfSummary([
        ['Total POS Sale', xMoney(t['pos'])],
        ['Total Cash Sale', xMoney(t['cash'])],
        ['Total Bank Sale', xMoney(t['bank'])],
        ['Total Due Sale', xMoney(t['credit'])],
        ['Total Sale', xMoney(t['totalSale'])],
        ['Total Purchase', xMoney(t['purchase'])],
        ['Total Expense', xMoney(t['expense'])],
        ['Total Withdraw', xMoney(t['withdraw'])],
        ['Difference', xMoney(t['difference'])],
        ['Grand Total', xMoney(t['grand'])],
        ['Net Cash', xMoney(t['netCash'])],
        ['Net Bank', xMoney(t['netBank'])],
      ], title: 'Totals — ${shop['name']}'),
    ]);
  }
  await sharePdf('shop-ledger-${riyadhToday()}.pdf', body, text: 'Shop Ledger');
}

Future<void> exportShopExcel(ShopData d, List<Map<String, dynamic>> entries, String rangeLabel) async {
  final l = [...entries]..sort((a, b) => '${a['txn_date']}${a['created_at'] ?? ''}'.compareTo('${b['txn_date']}${b['created_at'] ?? ''}'));
  final t = shopTotals(l);
  await shareExcel('shop-report-${riyadhToday()}.xlsx', {
    'Entries': [
      ['Date', 'Time', 'Shop', 'Cashier', 'Type', 'POS Sale', 'Cash Sale', 'Bank Sale', 'Credit Sale', 'Purchase', 'Expense', 'Withdraw', 'Amount', 'Notes'],
      for (final e in l)
        [
          e['txn_date'],
          _time(e['created_at']),
          d.shopName(e['shop_id']?.toString()),
          d.cashierName(e['cashier_id']?.toString()) ?? '',
          _type(e),
          toNum(e['pos_sale']),
          toNum(e['cash_sale']),
          toNum(e['bank_sale']),
          toNum(e['credit_sale']),
          toNum(e['purchase_amount']),
          toNum(e['expense_amount']),
          toNum(e['withdraw_amount']),
          shopEntryAmount(e),
          e['notes']
        ],
    ],
    'Summary': [
      ['Range', rangeLabel],
      for (final k in [
        ['pos', 'Total POS Sale'],
        ['cash', 'Total Cash Sale'],
        ['bank', 'Total Bank Sale'],
        ['credit', 'Total Due Sale'],
        ['totalSale', 'Total Sale'],
        ['purchase', 'Total Purchase'],
        ['expense', 'Total Expense'],
        ['withdraw', 'Total Withdraw'],
        ['netCash', 'Net Cash'],
        ['netBank', 'Net Bank']
      ])
        [k[1], t[k[0]]],
    ],
  });
}
