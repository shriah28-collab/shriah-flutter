// VAT for the 80mm invoice. Integer halalas; prices include 15% VAT.
// The invoice total is exactly what the customer was charged; VAT is what is inside it, so
// net + VAT always gives that total (not one halala more or less). Pure: no database, no UI.

int toHalalas(num sar) => (sar * 100).round();

/// Net (excl. VAT) halalas from a VAT-inclusive halala amount.
int exclOfIncl(num inclH) => (inclH * 100 / 115).round();

/// subtotal = goods at their price, free pieces not charged; discount = subtotal − total;
/// taxable = net part of the total; vat = total − taxable; grand = total.
({int subtotal, int discount, int taxable, int vat, int grand}) saleVatTotals(List<({num price, num qty, num freeQty})> items, num saleTotal) {
  var subtotal = 0;
  for (final it in items) {
    final free = it.freeQty > it.qty ? it.qty : it.freeQty;
    subtotal += (toHalalas(it.price) * (it.qty - free)).round();
  }
  final grand = toHalalas(saleTotal), taxable = exclOfIncl(grand);
  return (subtotal: subtotal, discount: subtotal > grand ? subtotal - grand : 0, taxable: taxable, vat: grand - taxable, grand: grand);
}
