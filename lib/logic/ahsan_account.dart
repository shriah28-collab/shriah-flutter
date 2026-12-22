// Ahsan Account sums and filters (tested in test/ahsan_account_test.dart).
import 'money.dart';

const noCategory = '__none';
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "2026-12-05" → "05 Dec".
String ahsanDayLabel(String iso) => '${iso.substring(8, 10)} ${_months[int.parse(iso.substring(5, 7)) - 1]}';

({double income, double expense}) ahsanTotals(Iterable<Map> rows) => (
      income: sumSar(rows.where((r) => r['txn_type'] == 'income').map((r) => r['amount'])),
      expense: sumSar(rows.where((r) => r['txn_type'] == 'expense').map((r) => r['amount'])),
    );

/// 'all' switches a filter off; [noCategory] shows only entries without a category.
List<Map<String, dynamic>> filterAhsan(List<Map<String, dynamic>> rows, {String category = 'all', String shopId = 'all', String employeeId = 'all'}) => [
      for (final r in rows)
        if ((category == 'all' || (category == noCategory ? '${r['category'] ?? ''}'.isEmpty : r['category'] == category)) &&
            (shopId == 'all' || r['shop_id'] == shopId) &&
            (employeeId == 'all' || r['employee_id'] == employeeId))
          r,
    ];
