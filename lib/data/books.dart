// The one door for writing money rows. Screens do not write these tables themselves (a test keeps it so), so every
// save here has the same rules: only real numbers, an edit that changed nothing is an error, and a delete goes to the
// recycle bin wherever the table has one.
import '../core/calc.dart';
import '../core/num_input.dart';
import '../core/session.dart';

class Book {
  final String table;

  /// False: the table has no recycle bin flag, the database keeps the deleted row in deleted_records.
  final bool bin;
  const Book(this.table, {this.bin = true});

  /// Infinity and "not a number" come from a broken calculation and would be stored as nothing.
  static Map<String, dynamic> checked(Map<String, dynamic> row) {
    for (final e in row.entries) {
      if (e.value is double && !(e.value as double).isFinite) throw InputError('${e.key}: this is not a number');
    }
    return row;
  }

  Future<void> add(Map<String, dynamic> row) => db.from(table).insert(checked(row));
  Future<void> addAll(List<Map<String, dynamic>> list) => db.from(table).insert([for (final r in list) checked(r)]);

  /// Saves and gives the saved row back.
  Future<Map<String, dynamic>> addGet(Map<String, dynamic> row) => db.from(table).insert(checked(row)).select().single();

  Future<void> change(Object? id, Map<String, dynamic> row) => mustChange(db.from(table).update(checked(row)).eq('id', id!));
  Future<Map<String, dynamic>> changeGet(Object? id, Map<String, dynamic> row) => db.from(table).update(checked(row)).eq('id', id!).select().single();

  /// One row per [key] (a month): written new or over the old one.
  Future<void> put(Map<String, dynamic> row, {required String key}) => db.from(table).upsert(checked(row), onConflict: key);

  Future<void> remove(Object? id, {String? reason}) => mustChange(bin
      ? db
          .from(table)
          .update({
            'is_deleted': true,
            'deleted_at': DateTime.now().toUtc().toIso8601String(),
            'deleted_by': AppSession.instance.user!.id,
            if (reason != null) 'delete_reason': reason
          })
          .eq('id', id!)
          .eq('is_deleted', false)
      : db.from(table).delete().eq('id', id!));
}

abstract final class Books {
  static const shopEntries = Book('shop_entries');
  static const sales = Book('shop_sales');
  static const purchases = Book('shop_purchases');
  static const payments = Book('pos_payments', bin: false);
  static const wholesaleExpenses = Book('wholesale_expenses');
  static const purchaseTax = Book('pt_entries');
  static const vault = Book('vault_transactions');
  static const dailyClosings = Book('daily_closings');
  static const monthlyClosings = Book('monthly_closings', bin: false);
  static const openingBalances = Book('company_opening_balances', bin: false);
  static const companyTransactions = Book('company_transactions');
  static const employeeEntries = Book('employee_entries');
  static const wallet = Book('employee_expenses', bin: false);
  static const ownerAccount = Book('ahsan_account_entries');
  static const profits = Book('profit_snapshots', bin: false);
  static const cashSnapshots = Book('cash_in_hand_snapshots', bin: false);

  static const all = [
    shopEntries, sales, purchases, payments, wholesaleExpenses, purchaseTax, vault, dailyClosings, monthlyClosings, openingBalances, //
    companyTransactions, employeeEntries, wallet, ownerAccount, profits, cashSnapshots,
  ];
}
