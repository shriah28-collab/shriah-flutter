// The one place where a shop's sale is added up. Every page, report, card and export uses it.
import 'money.dart';

/// Total Sale = Cash + Bank + Credit − old dues collected (the owner's rule, 24 Dec 2026).
/// The POS machine total is the same sale counted by the machine: it is only compared, never added.
double shopSale(Map e) => fromHalala(toHalala(e['cash_sale']) + toHalala(e['bank_sale']) + toHalala(e['credit_sale']) - toHalala(e['due_receivable']));

double shopSaleOf(Iterable<Map> entries) => sumSar(entries.map(shopSale));

/// Machine total against the entered sale: + means more money than the machine says.
double shopPlusMinus(Map e) => diffSar(shopSale(e), e['pos_sale']);
