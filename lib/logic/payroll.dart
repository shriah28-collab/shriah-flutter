// Payslip math (same rule as web payroll.tsx). Pure: no database, no UI.

/// Advance still owed after this slip. A pending slip's deduction is not in the ledger yet, so it is
/// subtracted; a paid slip's deduction is already in the balance. Never below 0, rounded to halalas.
num advanceDueAfter(num balance, String status, num advanceDeduction) {
  final a = status == 'paid' ? balance : balance - advanceDeduction;
  return a < 0 ? 0 : (a * 100).round() / 100;
}

/// The cash these salaries need. Someone who owes more than he earned gets nothing; his minus never makes the
/// others' salaries smaller.
num cashToPay(Iterable<Map<dynamic, dynamic>> slips) {
  var halalas = 0;
  for (final s in slips) {
    final net = num.tryParse('${s['net'] ?? 0}') ?? 0;
    if (net > 0) halalas += (net * 100).round();
  }
  return halalas / 100;
}
