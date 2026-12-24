// Read-only sale / purchase detail sheets (from pos-sale-details-dialog.tsx, purchase-details-dialog.tsx).
import 'package:flutter/material.dart';

import '../../ui/lucide.dart';
import '../../core/calc.dart' show rows, fetchAllRows;
import '../../core/format.dart';
import '../../core/rules.dart';
import '../../core/i18n.dart';
import '../../core/log.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../logic/money.dart';
import '../../ui/attachments.dart';
import '../../ui/widgets.dart';
import 'invoice.dart';
import 'pos_screen.dart';
import 'wh_data.dart';
import '../../core/num_input.dart';
import '../../logic/sale_math.dart';
import '../../data/books.dart';

part 'sale_detail_view.dart';
part 'sale_detail_purchase_detail.dart';

double chargeableQty(Map it) {
  final q = toNum(it['qty']) - toNum(it['free_qty']);
  return q < 0 ? 0 : q.toDouble();
}

const _green = AppColors.success, _rose = AppColors.danger, _amber = AppColors.warning;
String _q(dynamic v) {
  final n = toNum(v);
  return n % 1 == 0 ? n.toStringAsFixed(0) : '$n';
}

/// Total on a tinted card at the top of a sale / purchase.
Widget _hero(String label, dynamic total, Color tone, List<Widget> under) => Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color.alphaBlend(tone.withValues(alpha: .15), AppColors.card), Color.alphaBlend(tone.withValues(alpha: .05), AppColors.card)]),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SmallCaps(label, color: tone),
        Text(sar(total), style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: -.6)),
        const SizedBox(height: 4),
        ...under
      ]),
    );

Widget _cell(String label, String value, {Color? color}) => Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SmallCaps(label),
          const SizedBox(height: 2),
          Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: color)),
        ]),
      ),
    );

/// Returns true when something was changed.
Future<bool> showSaleDetail(BuildContext context, String saleId, {bool edit = false}) async =>
    await showCardPopup<bool>(context, (_) => _SaleDetail(saleId, edit: edit)) == true;
