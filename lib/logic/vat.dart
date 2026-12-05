// VAT math for the 80mm invoice. Integer halalas; prices are VAT-inclusive (15%).
// Same formula as the web (src/lib/zatca/engine.ts computeFromSale). Pure: no database, no UI.

int toHalalas(num sar) => (sar * 100).round();

/// Net (excl. VAT) halalas from a VAT-inclusive halala amount.
int exclOfIncl(num inclH) => (inclH * 100 / 115).round();

/// 15% VAT halalas on a net halala amount.
int vatOfNet(int netH) => (netH * 15 / 100).round();

/// Lines net = Σ excl(halalas(price) × charged qty) — price is rounded to halalas first, like the web where free qty is not charged (capped at qty);
/// taxable = excl(sale total), capped by lines net; vat = 15% of taxable; grand = taxable + vat.
({int lineNet, int taxable, int vat, int grand}) saleVatTotals(List<({num price, num qty, num freeQty})> items, num saleTotal) {
  var lineNet = 0;
  for (final it in items) {
    final free = it.freeQty > it.qty ? it.qty : it.freeQty;
    lineNet += exclOfIncl(toHalalas(it.price) * (it.qty - free));
  }
  var taxable = exclOfIncl(toHalalas(saleTotal));
  if (taxable > lineNet) taxable = lineNet;
  final vat = vatOfNet(taxable);
  return (lineNet: lineNet, taxable: taxable, vat: vat, grand: taxable + vat);
}
