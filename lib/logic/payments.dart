// One list of what a customer payment row means. Every page names, colours and adds it up from here.
import '../core/format.dart';
import 'money.dart';

enum PayFlow { moneyIn, moneyOut, noCash }

/// kind + method → the name the user sees and whether money came in, went out, or no cash moved.
({String label, PayFlow flow}) paymentMeaning(dynamic kind, dynamic method) => switch ('$kind') {
      'payment_in' when '$method' == 'return_credit' => (label: 'Return credit', flow: PayFlow.noCash),
      'payment_in' when '$method' == 'expense_adjust' || '$method' == 'adjustment' => (label: 'Adjustment', flow: PayFlow.noCash),
      'payment_in' => (label: 'Payment In', flow: PayFlow.moneyIn),
      'sale_partial' || 'sale' => (label: 'Sale payment', flow: PayFlow.moneyIn),
      'refund' => (label: 'Refund', flow: PayFlow.moneyOut),
      'payment_out' => (label: 'Payment Out', flow: PayFlow.moneyOut),
      final k => (label: k.isEmpty || k == 'null' ? 'Payment' : k, flow: PayFlow.noCash),
    };

double _sumOf(Iterable<Map> payments, PayFlow f) =>
    sumSar(payments.where((p) => paymentMeaning(p['kind'], p['method']).flow == f).map((p) => toNum(p['amount'])));
double moneyIn(Iterable<Map> payments) => _sumOf(payments, PayFlow.moneyIn);
double moneyOut(Iterable<Map> payments) => _sumOf(payments, PayFlow.moneyOut);
