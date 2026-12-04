// Payslip math (same rule as web payroll.tsx). Pure: no database, no UI.

/// Advance still owed after this slip. A pending slip's deduction is not in the ledger yet, so it is
/// subtracted; a paid slip's deduction is already in the balance. Never below 0, rounded to halalas.
num advanceDueAfter(num balance, String status, num advanceDeduction) {
  final a = status == 'paid' ? balance : balance - advanceDeduction;
  return a < 0 ? 0 : (a * 100).round() / 100;
}
