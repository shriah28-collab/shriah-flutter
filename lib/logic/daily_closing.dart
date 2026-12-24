// Daily Cash Closing math. Moved unchanged from daily_closing_screen.dart. Pure: no database, no UI.
import '../core/format.dart';

double _sumWhere(List<Map<String, dynamic>> l, bool Function(Map) f, String field) => l.where(f).fold(0, (s, e) => s + toNum(e[field]));

typedef DailyClosingTotals = ({
  double cashSale,
  double withdraw,
  double otherCashIn,
  double employeeReceived,
  double purchase,
  double employeePaid,
  double expense,
  double totalReceived,
  double totalGiven,
  double totalAvailable,
  double expected,
  double diff,
  String tone,
});

/// Received = cash sale + withdraw + other cash in + employee received.
/// Given = purchase (shop + paid part of wholesale) + expense + employee given.
/// Expected in hand = (opening + withdraw + other in + employee received) − (distributed + expense + employee given).
/// Tone: shortage / extra when counted differs from expected by more than 0.01, else matched.
DailyClosingTotals computeDailyClosing({
  required List<Map<String, dynamic>> shopEntries,
  required List<Map<String, dynamic>> whEntries,
  required List<Map<String, dynamic>> empEntries,
  required List<Map<String, dynamic>> txns,
  required double openingCash,
  required double distTotal,
  required double counted,
}) {
  final cashSale = _sumWhere(shopEntries, (e) => e['entry_type'] == 'sale', 'cash_sale');
  final withdraw = _sumWhere(shopEntries, (e) => e['entry_type'] == 'withdraw', 'withdraw_amount');
  final otherCashIn =
      _sumWhere(txns, (t) => t['type'] == 'cash_in' && t['payment_method'] == 'cash' && (t['source'] == null || '${t['source']}'.isEmpty), 'amount');
  final employeeReceived = _sumWhere(empEntries, (e) => e['entry_type'] == 'received', 'amount');
  final shopPurchase = _sumWhere(shopEntries, (e) => e['entry_type'] == 'purchase', 'purchase_amount');
  final whPurchase = whEntries
      .where((e) => e['entry_type'] == 'warehouse_purchase' && (e['payment_status'] == 'cash' || e['payment_status'] == 'partial'))
      .fold<double>(0, (s, e) => s + toNum(e['payment_status'] == 'cash' ? e['amount'] : e['paid_amount']));
  final purchase = shopPurchase + whPurchase;
  final employeePaid = _sumWhere(empEntries, (e) => e['entry_type'] == 'given', 'amount');
  final expense = _sumWhere(shopEntries, (e) => e['entry_type'] == 'expense', 'expense_amount') +
      _sumWhere(txns, (t) => t['type'] == 'cash_out' && (t['source'] == null || '${t['source']}'.isEmpty), 'amount');
  final totalReceived = cashSale + withdraw + otherCashIn + employeeReceived;
  final totalGiven = purchase + expense + employeePaid;
  final totalAvailable = openingCash + totalReceived;
  final expected = (openingCash + withdraw + otherCashIn + employeeReceived) - (distTotal + expense + employeePaid);
  final diff = counted - expected;
  final tone = diff < -0.01 ? 'shortage' : (diff > 0.01 ? 'extra' : 'matched');
  return (
    cashSale: cashSale,
    withdraw: withdraw,
    otherCashIn: otherCashIn,
    employeeReceived: employeeReceived,
    purchase: purchase,
    employeePaid: employeePaid,
    expense: expense,
    totalReceived: totalReceived,
    totalGiven: totalGiven,
    totalAvailable: totalAvailable,
    expected: expected,
    diff: diff,
    tone: tone,
  );
}
