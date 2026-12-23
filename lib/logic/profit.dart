// Wholesale profit buckets (Net Profit card). Moved unchanged from wholesale_screen.dart. Pure: no database, no UI.
import '../core/format.dart';

typedef ProfitBucket = ({double profit, double revenue, double cost, double qty, double expense});

/// Per sale line: revenue = price × qty, cost = product purchase price (or sale price when 0) × qty.
/// Each sales return line is taken off in the bucket of the day it was returned:
/// revenue and cost are reduced by the returned qty, so the profit of goods given back is not counted.
/// Buckets: daily = the working date, monthly = 1st of its month .. working date, all = everything.
/// Times are compared in Saudi time (UTC+3). Expenses use expense_date in the same ranges.
/// [returns] rows: created_at, product_id, qty, line_value (one per returned line of a counted sale).
/// line_value is the server-computed value of the returned line, so it matches the refund shown to the user.
Map<String, ProfitBucket> computeProfitBuckets(List<Map<String, dynamic>> products, List<Map<String, dynamic>> sales, List<Map<String, dynamic>> expenses, String w, {List<Map<String, dynamic>> returns = const []}) {
    final cost = {for (final p in products) '${p['id']}': toNum(p['purchase_price']) != 0 ? toNum(p['purchase_price']).toDouble() : toNum(p['price']).toDouble()};
    final dayStart = DateTime.parse('${w}T00:00:00+03:00'), dayEnd = DateTime.parse('${w}T23:59:59.999+03:00');
    final monthStart = DateTime.parse('${w.substring(0, 8)}01T00:00:00+03:00');
    final acc = {for (final k in ['daily', 'monthly', 'all']) k: [0.0, 0.0, 0.0, 0.0, 0.0]};
    // sign +1 for a sale line, -1 for a returned line; rev = revenue of the line (positive)
    void addLine(DateTime t, String pid, double q, double revenue, int sign) {
      final rev = revenue * sign, c = (cost[pid] ?? 0) * q * sign;
      void add(String k) => acc[k] = [acc[k]![0] + rev - c, acc[k]![1] + rev, acc[k]![2] + c, acc[k]![3] + q * sign, acc[k]![4]];
      add('all');
      if (!t.isBefore(monthStart) && !t.isAfter(dayEnd)) add('monthly');
      if (!t.isBefore(dayStart) && !t.isAfter(dayEnd)) add('daily');
    }
    for (final row in sales) {
      final t = DateTime.tryParse('${row['created_at']}');
      if (t == null) continue;
      for (final it in (row['items'] as List? ?? [])) {
        final pid = '${(it as Map)['product_id'] ?? it['id'] ?? ''}';
        final q = toNum(it['qty']).toDouble();
        if (pid.isEmpty || q <= 0) continue;
        addLine(t, pid, q, toNum(it['price']).toDouble() * q, 1);
      }
    }
    for (final r in returns) {
      final t = DateTime.tryParse('${r['created_at']}');
      final pid = '${r['product_id'] ?? ''}';
      final q = toNum(r['qty']).toDouble();
      if (t == null || pid.isEmpty || q <= 0) continue;
      addLine(t, pid, q, toNum(r['line_value']).toDouble(), -1);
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
