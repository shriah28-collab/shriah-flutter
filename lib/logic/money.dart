// Port of web src/lib/money.ts plus the money rules of the wallet, sale edit and sales return screens.
// SAR amounts are rounded to whole halalas in one place, so sums and differences are exact.
import '../core/format.dart';

int toHalala(dynamic sar) {
  final n = toNum(sar).toDouble();
  final h = double.parse((n.abs() * 100).toStringAsPrecision(15)).round();
  return n < 0 ? -h : h;
}

double fromHalala(int h) => h / 100;
double round2(dynamic sar) => fromHalala(toHalala(sar));
double sumSar(Iterable<dynamic> values) => fromHalala(values.fold<int>(0, (s, v) => s + toHalala(v)));
double diffSar(dynamic a, dynamic b) => fromHalala(toHalala(a) - toHalala(b));
double _atLeast0(num v) => v < 0 ? 0 : v.toDouble();

/// Stock value never goes below zero for a product with negative stock or price (one rule on every screen).
double stockValue(dynamic stock, dynamic price) => _atLeast0(toNum(stock)) * _atLeast0(toNum(price));

/// More was entered as paid than the invoice total: the extra would be lost from the customer's ledger.
bool paidTooMuch(dynamic paid, dynamic total) => toNum(paid) - toNum(total) > 0.009;

/// Due that earlier sales returns already removed from an invoice (return value minus credit / cash given).
double returnedDue(Iterable<Map> returns) =>
    sumSar(returns.map((r) => _atLeast0(diffSar(r['return_value'], r['refund_amount']))));

/// Due of an edited invoice, keeping what earlier returns already removed.
double editedDue(dynamic total, dynamic paid, dynamic alreadyReturned) =>
    _atLeast0(diffSar(diffSar(total, paid), alreadyReturned));

/// Money value of returning [qty] units: paid units come back first, free units are worth nothing (server rule).
double returnLineValue({required num sold, required num already, required num free, required num price, required num qty}) {
  final paidLeft = _atLeast0(sold - free - already);
  return (qty < paidLeft ? qty.toDouble() : paidLeft) * price;
}

/// What a return does to the customer: the invoice due goes down first, only the rest is cash or credit.
({double newBalance, double cashOut}) returnPreview({required double oldBalance, required double value, required dynamic saleDue, required bool cash}) {
  final due = _atLeast0(toNum(saleDue));
  final dueReduce = due < value ? due : value;
  return (
    newBalance: diffSar(oldBalance, cash ? dueReduce : value),
    cashOut: cash ? diffSar(value, dueReduce) : 0,
  );
}

/// What the customer gets back for returned goods: his share of what the bill really charged
/// (a discount on the bill lowers every line the same way). The last pieces take the rest of the bill,
/// so all returns together are exactly the bill. Same rule as process_sales_return in the database.
double returnNet({required double gross, required num subtotal, required num total, required num returnedBefore, required bool lastPieces}) {
  final left = _atLeast0(diffSar(total, returnedBefore));
  if (lastPieces) return left;
  final net = subtotal > 0 ? round2(gross * total / subtotal) : gross;
  return net < left ? net : left;
}

/// A quantity for an input field: 2, 1.5, 0.333 (never rounded to a whole number).
String qtyText(num q) => q % 1 == 0 ? q.toStringAsFixed(0) : double.parse(q.toStringAsFixed(3)).toString();
