// Purchase Tax money math (port of web lib/purchase-tax/money.ts, payments.ts, summary.ts).
// All amounts are integer halalas. Pure functions: no database, no UI.
import '../core/format.dart';

String fsar(dynamic halalas) {
  final n = toNum(halalas);
  return '${n < 0 ? '−' : ''}SAR ${fmtMoneyAbs(n.abs() / 100)}';
}

String fmtMoneyAbs(num v) {
  final s = v.toStringAsFixed(2).split('.');
  return '${s[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',')}.${s[1]}';
}

String pctBp(dynamic bp) {
  final b = toNum(bp).toInt();
  return '${(b / 100).toStringAsFixed(b % 100 != 0 ? 2 : 0)}%';
}

int? parseSAR(String input) {
  final s = input.replaceAll(RegExp(r'[,\s]'), '').replaceFirst(RegExp(r'^SAR', caseSensitive: false), '');
  if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(s)) return null;
  final p = s.split('.');
  final v = int.parse(p[0]) * 100 + int.parse(('${p.length > 1 ? p[1] : ''}00').substring(0, 2));
  return v > 0 ? v : null;
}

int? parsePayment(String input) {
  final raw = input.trim();
  // Commas only as thousands separators (web audit BUG-26): "1,234.5" ok, "1,23" or "12,3456" rejected.
  if (raw.contains(',') && !RegExp(r'^\d{1,3}(,\d{3})+(\.\d{1,2})?$').hasMatch(raw)) return null;
  final s = raw.replaceAll(',', '');
  if (s.isEmpty) return 0;
  if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(s)) return null;
  final p = s.split('.');
  return int.parse(p[0]) * 100 + int.parse(('${p.length > 1 ? p[1] : ''}00').substring(0, 2));
}

({int net, int vat, int gross}) computeVat(int entered, String mode, int rateBp) {
  if (mode == 'inclusive') {
    final net = (entered * 10000 / (10000 + rateBp)).round();
    return (net: net, vat: entered - net, gross: entered);
  }
  final vat = (entered * rateBp / 10000).round();
  return (net: entered, vat: vat, gross: entered + vat);
}

({int cash, int bank, int due, bool valid, String status, String type}) paymentBreakdown(int gross, int cash, int bank) {
  final valid = gross >= 0 && cash >= 0 && bank >= 0 && cash + bank <= gross;
  final due = gross - cash - bank;
  return (
    cash: cash,
    bank: bank,
    due: due,
    valid: valid,
    status: due == 0 ? 'Fully Paid' : (cash + bank > 0 ? 'Partially Paid' : 'Fully Due'),
    type: cash == gross && bank == 0 ? 'cash' : (bank == gross && cash == 0 ? 'bank' : (cash + bank == 0 ? 'due' : 'partial')),
  );
}

({int cash, int bank, int due, int outstanding, String status}) paymentsForEntry(Map e) {
  final g = toNum(e['gross_halalas']).toInt();
  final pt = e['payment_type'];
  final cash =
      e['cash_paid_halalas'] != null ? toNum(e['cash_paid_halalas']).toInt() : (pt == 'cash' ? g : (pt == 'partial' ? toNum(e['paid_halalas']).toInt() : 0));
  final bank = e['bank_paid_halalas'] != null ? toNum(e['bank_paid_halalas']).toInt() : (pt == 'bank' ? g : 0);
  final p = paymentBreakdown(g, cash, bank);
  return (
    cash: p.cash,
    bank: p.bank,
    due: p.due,
    outstanding: e['outstanding_due_halalas'] != null ? toNum(e['outstanding_due_halalas']).toInt() : p.due,
    status: p.status
  );
}
