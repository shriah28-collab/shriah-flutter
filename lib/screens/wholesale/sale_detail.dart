// Read-only sale / purchase detail sheets (from pos-sale-details-dialog.tsx, purchase-details-dialog.tsx).
import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';

double chargeableQty(Map it) {
  final q = toNum(it['qty']) - toNum(it['free_qty']);
  return q < 0 ? 0 : q.toDouble();
}

Future<void> showSaleDetail(BuildContext context, String saleId) async {
  await showSheet(
    context,
    (c) => FutureBuilder<Map<String, dynamic>?>(
      future: db.from('shop_sales').select().eq('id', saleId).maybeSingle(),
      builder: (c, s) {
        if (!s.hasData) return const SizedBox(height: 200, child: Loading());
        final r = s.data!;
        final items = (r['items'] as List? ?? []).cast<Map>();
        return ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
          Text('${tr('Invoice')} #${r['invoice_number'] ?? ''}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          Text('${fmtDate(r['txn_date'])} · ${r['customer_name'] ?? tr('Walk-in Customer')}', style: const TextStyle(color: AppColors.muted)),
          const SizedBox(height: 8),
          for (final it in items)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text('${it['name']}'),
              subtitle: Text('${num2(it['qty'])} × ${num2(it['price'])}${toNum(it['free_qty']) > 0 ? ' · ${tr('Free')} ${num2(it['free_qty'])}' : ''}'),
              trailing: Text(sar(chargeableQty(it) * toNum(it['price']))),
            ),
          const Divider(),
          KV('Subtotal', sar(r['subtotal'])),
          if (toNum(r['discount']) != 0) KV('Discount', sar(r['discount'])),
          if (toNum(r['tax']) != 0) KV('VAT', sar(r['tax'])),
          KV('Total', sar(r['total']), bold: true),
          KV('Paid', sar(r['paid_amount'])),
          KV('Due', sar(r['due_amount']), color: toNum(r['due_amount']) > 0 ? AppColors.danger : null),
          KV('Payment', '${r['payment_method'] ?? '—'}'),
          KV('Status', '${r['status'] ?? '—'}'),
          if ((r['notes'] ?? '').toString().isNotEmpty) KV('Notes', '${r['notes']}'),
        ]);
      },
    ),
  );
}

Future<void> showPurchaseDetail(BuildContext context, String purchaseId) async {
  await showSheet(
    context,
    (c) => FutureBuilder<Map<String, dynamic>?>(
      future: db.from('shop_purchases').select().eq('id', purchaseId).maybeSingle(),
      builder: (c, s) {
        if (!s.hasData) return const SizedBox(height: 200, child: Loading());
        final r = s.data!;
        final items = (r['items'] as List? ?? []).cast<Map>();
        return ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
          Text('${tr('Purchase')} #${r['invoice_number'] ?? ''}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          Text('${fmtDate(r['txn_date'])} · ${r['supplier_name'] ?? tr('Supplier')}', style: const TextStyle(color: AppColors.muted)),
          const SizedBox(height: 8),
          for (final it in items)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text('${it['name']}'),
              subtitle: Text('${num2(it['qty'])} × ${num2(it['price'])}'),
              trailing: Text(sar(toNum(it['qty']) * toNum(it['price']))),
            ),
          const Divider(),
          KV('Subtotal', sar(r['subtotal'])),
          if (toNum(r['tax']) != 0) KV('VAT', sar(r['tax'])),
          KV('Total', sar(r['total']), bold: true),
          KV('Status', '${r['status'] ?? '—'}'),
          if ((r['notes'] ?? '').toString().isNotEmpty) KV('Notes', '${r['notes']}'),
        ]);
      },
    ),
  );
}
