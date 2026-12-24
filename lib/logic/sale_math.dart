// The one place where a wholesale bill is added up (sale form, sale details, invoice, share picture).
// Whole halalas, so a total never ends in 0.0000001. Prices include 15% VAT.
import 'money.dart';

/// The VAT inside a VAT-inclusive amount: amount − amount ÷ 1.15.
double vatInside(num amount) => amount <= 0 ? 0 : diffSar(amount, round2(amount / 1.15));

typedef SaleTotals = ({double subtotal, double discount, double total, double vat});

/// Free pieces are not charged; the discount comes off before VAT, so VAT is of what is really charged.
SaleTotals saleTotals(Iterable<({num qty, num free, num price})> lines, num discount) {
  final subtotal = sumSar(lines.map((l) => (l.qty - l.free > 0 ? l.qty - l.free : 0) * l.price));
  final d = discount <= 0
      ? 0.0
      : discount > subtotal
          ? subtotal
          : round2(discount);
  final total = diffSar(subtotal, d);
  return (subtotal: subtotal, discount: d, total: total, vat: vatInside(total));
}
