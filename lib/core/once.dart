// One tap, one entry. A second identical save (double tap, or a retry after the answer got lost)
// never becomes a second row:
//  1. while the first one is on its way, and for a few seconds after it, the second gets the same answer;
//  2. a retry after a failure is sent with the SAME row ids, so the database itself refuses a copy
//     (primary key), and that refusal is read as "already saved".

import 'package:http/http.dart' as http;

/// Functions that move money or stock: two identical calls in a row are one call.
const onceRpcs = {
  'process_sales_return',
  'pos_allocate_advance',
  'pos_reverse_advance',
  'payroll_mark_paid',
  'payroll_undo_paid',
  'payroll_generate',
  'payroll_update',
  'vault_add_version',
  'end_stock_count_session',
  'reapply_stock_count',
  'approve_stock_count',
  'reset_stock_count_session',
  'update_company_opening',
  'adjust_product_stock',
  'restore_deleted_record',
  'pc_save_product',
  'er_request_approval',
};

/// Tables (not kept for offline use) whose rows have a uuid `id` the phone may choose.
const onceTables = {
  'ahsan_account_entries',
  'cash_in_hand_snapshots',
  'cashiers',
  'employees',
  'manual_payslip_batches',
  'monthly_snapshots',
  'parties',
  'pos_customer_opening_edits',
  'pos_sale_edits',
  'profit_snapshots',
  'pt_company_documents',
  'pt_entries',
  'pt_entry_attachments',
  'purchaser_companies',
  'rba_role_cashier_scope',
  'rba_role_permissions',
  'rba_role_shop_scope',
  'rba_roles',
  'rba_user_roles',
  'shop_ads',
  'shop_banners',
  'shop_categories',
  'shop_delivery_men',
  'shop_notifications',
  'shop_popup_ads',
  'shop_products',
  'shop_purchases',
  'shops',
  'stock_count_sessions',
  'track_places',
};

/// The name of a save for [SendOnce], or null for requests that may repeat (reads, edits, uploads).
String? onceKey(String method, Uri url, String body) {
  if (method.toUpperCase() != 'POST' || body.isEmpty) return null;
  final rpc = RegExp(r'^/rest/v1/rpc/([a-z0-9_]+)$').firstMatch(url.path);
  if (rpc != null) return onceRpcs.contains(rpc.group(1)) ? '${url.path}|$body' : null;
  return RegExp(r'^/rest/v1/[a-z0-9_]+$').hasMatch(url.path) ? '$url|$body' : null;
}

class SendOnce {
  final Duration window, retryWindow;
  final DateTime Function() now;
  SendOnce({this.window = const Duration(seconds: 6), this.retryWindow = const Duration(minutes: 15), this.now = DateTime.now});

  final _sent = <String, ({Future<http.Response> answer, DateTime? done})>{};
  final _ids = <String, ({List<String> ids, DateTime at})>{};

  /// The answer of an identical save that is on its way or has just succeeded.
  Future<http.Response>? running(String key) {
    final s = _sent[key];
    if (s == null) return null;
    if (s.done != null && now().difference(s.done!) > window) {
      _sent.remove(key);
      return null;
    }
    return s.answer;
  }

  Future<http.Response> run(String key, Future<http.Response> Function() send) {
    final f = send();
    _sent[key] = (answer: f, done: null);
    f.then((r) {
      if (r.statusCode >= 200 && r.statusCode < 300) {
        _sent[key] = (answer: f, done: now());
        _ids.remove(key);
      } else {
        _sent.remove(key);
      }
    }, onError: (_) {
      _sent.remove(key);
    });
    return f;
  }

  /// The row ids of the first try of this save, when it did not come through.
  List<String>? idsOf(String key) {
    _ids.removeWhere((_, v) => now().difference(v.at) > retryWindow);
    return _ids[key]?.ids;
  }

  void keepIds(String key, List<String> ids) => _ids[key] = (ids: ids, at: now());
}
