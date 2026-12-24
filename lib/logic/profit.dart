// Wholesale profit. The database adds up revenue and cost per day (wholesale_profit_days):
//   revenue = what the customer was charged, after discount; free pieces are not charged
//   cost    = the cost of the goods that left, free pieces included
//   goods that came back are taken off on the day they came back
// The dashboard card and Reports › Profit both use the functions below. Pure: no database, no UI.
import 'money.dart';

/// [expense] is null when this person may not see the expenses: then only gross profit is known.
typedef ProfitBucket = ({double revenue, double cost, double gross, double? expense, double? net});

/// Adds up the days (and expenses) from [from] to [to], both included. Null = no limit.
ProfitBucket sumProfit(Iterable<Map> days, Iterable<Map>? expenses, {String? from, String? to}) {
  bool inside(dynamic d) => (from == null || '$d'.compareTo(from) >= 0) && (to == null || '$d'.compareTo(to) <= 0);
  final l = days.where((d) => inside(d['day']));
  final revenue = sumSar(l.map((d) => d['revenue'])), cost = sumSar(l.map((d) => d['cost']));
  final gross = diffSar(revenue, cost);
  final expense = expenses == null ? null : sumSar(expenses.where((e) => inside(e['expense_date'])).map((e) => e['amount']));
  return (revenue: revenue, cost: cost, gross: gross, expense: expense, net: expense == null ? null : diffSar(gross, expense));
}

/// daily = the working date, monthly = 1st of its month up to it, all = everything.
Map<String, ProfitBucket> profitBuckets(Iterable<Map> days, Iterable<Map>? expenses, String workingDate) => {
      'daily': sumProfit(days, expenses, from: workingDate, to: workingDate),
      'monthly': sumProfit(days, expenses, from: '${workingDate.substring(0, 8)}01', to: workingDate),
      'all': sumProfit(days, expenses),
    };
