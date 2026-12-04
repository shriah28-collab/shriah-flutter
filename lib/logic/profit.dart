// Wholesale profit buckets (Net Profit card). Moved unchanged from wholesale_screen.dart. Pure: no database, no UI.
import '../core/format.dart';

typedef ProfitBucket = ({double profit, double revenue, double cost, double qty, double expense});

/// Per sale line: revenue = price × qty, cost = product purchase price (or sale price when 0) × qty.
/// Buckets: daily = the working date, monthly = 1st of its month .. working date, all = everything.
/// Times are compared in Saudi time (UTC+3). Expenses use expense_date in the same ranges.
Map<String, ProfitBucket> computeProfitBuckets(List<Map<String, dynamic>> products, List<Map<String, dynamic>> sales, List<Map<String, dynamic>> expenses, String w) {
    final cost = {for (final p in products) '${p['id']}': toNum(p['purchase_price']) != 0 ? toNum(p['purchase_price']).toDouble() : toNum(p['price']).toDouble()};
    final dayStart = DateTime.parse('${w}T00:00:00+03:00'), dayEnd = DateTime.parse('${w}T23:59:59.999+03:00');
    final monthStart = DateTime.parse('${w.substring(0, 8)}01T00:00:00+03:00');
    final acc = {for (final k in ['daily', 'monthly', 'all']) k: [0.0, 0.0, 0.0, 0.0, 0.0]};
    for (final row in sales) {
      final t = DateTime.tryParse('${row['created_at']}');
      if (t == null) continue;
      for (final it in (row['items'] as List? ?? [])) {
        final pid = '${(it as Map)['product_id'] ?? it['id'] ?? ''}';
        final q = toNum(it['qty']).toDouble();
        if (pid.isEmpty || q <= 0) continue;
        final rev = toNum(it['price']) * q, c = (cost[pid] ?? 0) * q;
        void add(String k) => acc[k] = [acc[k]![0] + rev - c, acc[k]![1] + rev, acc[k]![2] + c, acc[k]![3] + q, acc[k]![4]];
        add('all');
        if (!t.isBefore(monthStart) && !t.isAfter(dayEnd)) add('monthly');
        if (!t.isBefore(dayStart) && !t.isAfter(dayEnd)) add('daily');
      }
    }
    final mk = '${w.substring(0, 8)}01';
    for (final e in expenses) {
      final a = toNum(e['amount']).toDouble(), d = '${e['expense_date']}';
      acc['all']![4] += a;
      if (d.compareTo(mk) >= 0 && d.compareTo(w) <= 0) acc['monthly']![4] += a;
      if (d == w) acc['daily']![4] += a;
    }
    return {for (final e in acc.entries) e.key: (profit: e.value[0], revenue: e.value[1], cost: e.value[2], qty: e.value[3], expense: e.value[4])};
}
