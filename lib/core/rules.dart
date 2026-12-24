// Ports of src/lib/entry-rules.tsx, src/lib/soft-delete*.ts, src/lib/attachment-url.ts,
// src/hooks/use-entered-by.ts.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../ui/widgets.dart';
import 'config.dart';
import 'format.dart';
import 'i18n.dart';
import 'theme.dart';
import 'session.dart';
import 'log.dart';
import 'image_store.dart';

// ---------------- Entry rules ----------------
class EntryRules {
  final Map<String, dynamic> raw;
  final bool admin;

  /// The rules could not be read and no earlier copy exists: every permission is off until they load.
  final bool locked;
  EntryRules(this.raw, this.admin, {this.locked = false});
  EntryRules.unknown()
      : raw = const {},
        admin = false,
        locked = true;

  /// Same rule as the web: the server marks administrators; anything else is a normal user.
  factory EntryRules.fromServer(Map<String, dynamic> m) => EntryRules(m, m['admin'] == true);

  static const shopDefaults = <String, dynamic>{
    'types': {'sale': true, 'purchase': true, 'expense': true, 'withdraw': true},
    'edit_days': null,
    'delete_days': null,
    'own_only': false,
    'max_amount': null,
    'delete_reason': false,
    'lock_after_closing': false,
    'work_from': null,
    'work_to': null,
    'view_cash': true,
    'can_view_reports': true,
    'can_export': true,
    'view_days': null,
    'negative_cash': 'off',
    'idle_logout_min': null,
    'require_pin': false,
  };
  static const moduleDefaults = <String, Map<String, dynamic>>{
    'price_compare': {
      'delete_reason': false,
      'delete_needs_approval': true,
      'edit_needs_approval': true,
      'can_add': true,
      'can_edit': true,
      'can_delete': true
    },
    'purchase_tax': {
      'edit_days': null,
      'delete_days': null,
      'max_amount': null,
      'can_report': true,
      'can_export': true,
      'can_cash_in': true,
      'needs_verify': true,
      'sup_view': false,
      'sup_add': false,
      'sup_edit': false,
      'sup_delete': false,
      'sup_needs_approval': false,
    },
    'company_vault': {
      'delete_reason': false,
      'delete_needs_approval': false,
      'visible_categories': null,
      'shop_scope': 'all',
      'can_add': true,
      'can_edit': true,
      'can_delete': true
    },
  };

  dynamic _get(String k) => locked && shopDefaults[k] == true
      ? false
      : admin || !raw.containsKey(k)
          ? shopDefaults[k]
          : raw[k];
  bool get viewCash => _get('view_cash') != false;
  bool get canExport => _get('can_export') != false;
  bool get canViewReports => _get('can_view_reports') != false;
  bool get deleteReason => _get('delete_reason') == true;
  int? get viewDays => _get('view_days') == null ? null : (_get('view_days') as num).toInt();
  Map<String, dynamic> module(String m) => {
        for (final e in moduleDefaults[m]!.entries) e.key: locked && e.value == true && e.key.startsWith('can_') ? false : e.value,
        if (!admin && raw['modules'] is Map && raw['modules'][m] is Map) ...Map<String, dynamic>.from(raw['modules'][m]),
      };
}

EntryRules? _rulesCache;
String? _rulesUser;
DateTime? _rulesAt;

Future<EntryRules> myEntryRules({bool fresh = false}) async {
  final uid = AppSession.instance.user?.id;
  final mine = _rulesCache != null && _rulesUser == uid;
  if (!fresh && mine && DateTime.now().difference(_rulesAt!) < const Duration(minutes: 1)) return _rulesCache!;
  final key = 'entry_rules_$uid';
  try {
    final r = await db.rpc('er_my_rules');
    if (r is! Map) throw const FormatException('er_my_rules returned nothing');
    final m = Map<String, dynamic>.from(r);
    _rulesCache = EntryRules.fromServer(m);
    _rulesUser = uid;
    _rulesAt = DateTime.now();
    unawaited(SharedPreferences.getInstance().then((p) => p.setString(key, jsonEncode(m))));
    return _rulesCache!;
  } catch (e, st) {
    logError('rules:load', e, st);
  }
  // Not readable now: the last known rules of this user, else nothing is allowed. Never administrator power.
  if (mine) return _rulesCache!;
  try {
    final raw = (await SharedPreferences.getInstance()).getString(key);
    if (raw != null) return EntryRules.fromServer(Map<String, dynamic>.from(jsonDecode(raw) as Map));
  } catch (e, st) {
    logError('rules:last-known', e, st);
  }
  return EntryRules.unknown();
}

/// Understands ER_BLOCKED / ER_NEEDS_APPROVAL messages from the Entry Rules trigger.
/// Returns true when it handled the error.
bool handleEntryRuleError(Object err) {
  final msg = err is PostgrestException ? err.message : err.toString();
  final a = RegExp(r'ER_NEEDS_APPROVAL\|([a-z]+)\|([^|]*)\|([^|]*)\|([^|]*)\|(.+)$', dotAll: true).firstMatch(msg);
  if (a != null) {
    final parts = a.group(5)!.split('@@CH@@');
    dynamic changes;
    try {
      changes = parts.length > 1 ? jsonDecode(parts[1]) : null;
    } catch (e, st) {
      logError('rules:73', e, st);
    }
    () async {
      try {
        await db.rpc('er_request_approval', params: {
          '_action': a.group(1),
          '_entry': a.group(2)!.isEmpty ? null : a.group(2),
          '_type': a.group(3)!.isEmpty ? null : a.group(3),
          '_amount': a.group(4)!.isEmpty ? null : num.tryParse(a.group(4)!),
          '_reason': parts[0].trim(),
          '_changes': changes,
        });
        toast('${tr('Sent to admin for approval')}: ${parts[0].trim()}. ${tr('After the admin approves, do the same action again.')}');
      } catch (e) {
        toast(friendlyError(e), error: true);
      }
    }();
    return true;
  }
  final b = RegExp(r'ER_BLOCKED:\s*(.+)$', dotAll: true).firstMatch(msg);
  if (b != null) {
    toast('${tr('Not allowed')}: ${b.group(1)!.trim()}', error: true);
    return true;
  }
  return false;
}

/// showActionError equivalent.
void showActionError(Object e) {
  if (handleEntryRuleError(e)) return;
  toastError(e);
}

// ---------------- soft delete (admin only, same as softDeleteRecord server fn) ----------------
Future<void> softDelete(String table, String id) async {
  final uid = AppSession.instance.user!.id;
  final r = await db.from('user_roles').select('role').eq('user_id', uid).eq('role', 'admin').maybeSingle();
  if (r == null) throw Exception('Only admins can delete or restore records');
  final done = await db
      .from(table)
      .update({'is_deleted': true, 'deleted_at': DateTime.now().toUtc().toIso8601String(), 'deleted_by': uid})
      .eq('id', id)
      .eq('is_deleted', false)
      .select('id');
  if (done.isEmpty) throw Exception('Nothing was deleted: it is already deleted or you may not delete it');
}

Future<void> restoreRecord(String table, String id) async {
  final uid = AppSession.instance.user!.id;
  final r = await db.from('user_roles').select('role').eq('user_id', uid).eq('role', 'admin').maybeSingle();
  if (r == null) throw Exception('Only admins can delete or restore records');
  final done = await db.from(table).update({'is_deleted': false, 'deleted_at': null, 'deleted_by': null}).eq('id', id).eq('is_deleted', true).select('id');
  if (done.isEmpty) throw Exception('Nothing was restored: it is already back or you may not restore it');
}

// ---------------- people names ----------------
Map<String, String>? _names;
DateTime? _namesAt;
Future<Map<String, String>> profileNames() async {
  if (_names != null && DateTime.now().difference(_namesAt!) < const Duration(minutes: 10)) return _names!;
  final data = await db.from('profiles').select('id,full_name,username,email');
  _names = {
    for (final p in data)
      '${p['id']}': ((p['full_name'] ?? '').toString().isNotEmpty
              ? p['full_name']
              : ((p['username'] ?? '').toString().isNotEmpty ? p['username'] : (p['email'] ?? 'User')))
          .toString(),
  };
  _namesAt = DateTime.now();
  return _names!;
}

// ---------------- attachments ----------------
const attachmentsBucket = 'attachments';

String? extractAttachmentPath(String? input, {String bucket = attachmentsBucket}) {
  if (input == null || input.isEmpty) return null;
  final m1 = '/object/public/$bucket/';
  final i = input.indexOf(m1);
  if (i >= 0) return Uri.decodeComponent(input.substring(i + m1.length));
  final m2 = '/object/sign/$bucket/';
  final j = input.indexOf(m2);
  if (j >= 0) return Uri.decodeComponent(input.substring(j + m2.length).split('?').first);
  return input.startsWith('http') ? null : input;
}

final _signed = <String, (String, DateTime)>{};
Future<String?> signedAttachmentUrl(String? input, {String bucket = attachmentsBucket}) async {
  final path = extractAttachmentPath(input, bucket: bucket);
  if (path == null) return input != null && input.startsWith('http') ? input : null;
  final hit = _signed['$bucket/$path'];
  if (hit != null && hit.$2.isAfter(DateTime.now().add(const Duration(seconds: 30)))) return hit.$1;
  // Kept on the phone (shown before, or uploaded from here): no link from the server needed.
  final local = '$supabaseUrl/storage/v1/object/sign/$bucket/${Uri.encodeComponent(path).replaceAll('%2F', '/')}';
  if (isImageUrl(path) && await ImageStore.has(local)) return local;
  try {
    final url = await db.storage.from(bucket).createSignedUrl(path, 3600);
    _signed['$bucket/$path'] = (url, DateTime.now().add(const Duration(minutes: 55)));
    return url;
  } catch (_) {
    return null;
  }
}

bool isImageUrl(String u) => RegExp(r'\.(png|jpe?g|webp|gif|svg)($|\?)', caseSensitive: false).hasMatch(u);
bool isPdfUrl(String u) => RegExp(r'\.pdf($|\?)', caseSensitive: false).hasMatch(u);

/// Same audit trail as EditHistoryButton (entity_history).
Future<void> showEditHistory(BuildContext context, String entityType, String entityId) async {
  final names = await profileNames();
  final rows = await db.from('entity_history').select().eq('entity_type', entityType).eq('entity_id', entityId).order('changed_at', ascending: false);
  if (!context.mounted) return;
  String show(dynamic v) => v == null ? '—' : '$v';
  Widget mark(String t, Color c, {bool gone = false}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
        decoration: BoxDecoration(color: c.withValues(alpha: .1), borderRadius: BorderRadius.circular(4)),
        child: Text(t, style: TextStyle(fontSize: 12, color: c, decoration: gone ? TextDecoration.lineThrough : null)),
      );
  await showSheet<void>(
    context,
    (c) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const PopupTitle('Edit history'),
      Flexible(
        child: ListView(shrinkWrap: true, padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + MediaQuery.paddingOf(c).bottom), children: [
          if (rows.isEmpty)
            Padding(
                padding: const EdgeInsets.all(16),
                child: Text(tr('No edits recorded yet.'), textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted))),
          for (final r in rows)
            Container(
              padding: const EdgeInsets.only(left: 12, bottom: 16),
              decoration: BoxDecoration(border: Border(left: BorderSide(color: AppColors.primary, width: 2))),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(child: Text(fmtDateTime(r['changed_at']), style: TextStyle(fontSize: 11.5, color: AppColors.muted))),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(6)),
                    child: Text(tr(r['action'] == 'soft_delete' ? 'Moved to Recycle Bin' : (r['action'] == 'restore' ? 'Restored' : 'Edited')).toUpperCase(),
                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w500, letterSpacing: .5, color: AppColors.muted)),
                  ),
                ]),
                Text('${tr('By')} ${r['changed_by'] == null ? tr('system') : names['${r['changed_by']}'] ?? '—'}',
                    style: TextStyle(fontSize: 11.5, color: AppColors.muted)),
                if (r['changes'] is Map && (r['changes'] as Map).isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
                    decoration: BoxDecoration(
                        color: AppColors.soft.withValues(alpha: .3),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.border.withValues(alpha: .6))),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      for (final f in (r['changes'] as Map).entries)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 5),
                          child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 4, runSpacing: 2, children: [
                            Text('${tr(historyFieldLabel('${f.key}'))}:', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                            if (f.value is Map) ...[
                              mark(show(f.value['from']), AppColors.danger, gone: true),
                              Text('→', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                            ],
                            mark(show(f.value is Map ? f.value['to'] : f.value), const Color(0xFF047857)),
                          ]),
                        ),
                    ]),
                  ),
              ]),
            ),
        ]),
      ),
    ]),
  );
}

const _historyFields = {
  'txn_date': 'Date',
  'shop_id': 'Shop',
  'cashier_id': 'Cashier',
  'attachment_url': 'Attachment',
  'pos_sale': 'POS sale',
  'party_name': 'Party',
  'party_id': 'Party',
  'subcategory': 'Sub-category',
  'product_name': 'Product',
  'is_deleted': 'Deleted'
};

/// "purchase_amount" → "Purchase amount" (FIELD_LABEL on the web).
String historyFieldLabel(String field) {
  final known = _historyFields[field];
  if (known != null) return known;
  final t = field.replaceAll('_', ' ');
  return t.isEmpty ? t : t[0].toUpperCase() + t.substring(1);
}

// ---------------- Delivery & Sales permissions (app_settings.sales_delivery_permissions) ----------------
const sdDefaults = <String, dynamic>{
  'allow_price_change': false,
  'max_discount_pct': 0,
  'allow_negative_stock': false,
  'allow_credit_sale': false,
  'allow_customer_create': true,
  'allow_customer_edit': false,
  'allow_invoice_edit': false,
  'allow_invoice_delete': false,
  'allow_backdated': false,
  'allow_sales_return': false,
  'allow_return_without_invoice': false,
  'allow_free_products': false,
  'view_purchase_rate': false,
  'view_other_sales': false,
  'allow_expense': false,
  'allow_due_collection': true,
};

class SdPerms {
  final bool restricted;
  final Map<String, dynamic> perms;
  SdPerms(this.restricted, this.perms);
  bool can(String key) => restricted ? perms[key] == true : true;
  double get maxDiscount => restricted ? (perms['max_discount_pct'] as num? ?? 0).toDouble() : 100;
}

Future<SdPerms> salesDeliveryPerms() async {
  final a = AppSession.instance.access!;
  final restricted = a.isSalesDelivery && !a.isAdmin && !a.isManager;
  final r = await db.from('app_settings').select('id, sales_delivery_permissions').eq('id', 1).maybeSingle();
  final raw = (r?['sales_delivery_permissions'] as Map?) ?? {};
  return SdPerms(restricted, {for (final k in sdDefaults.keys) k: raw.containsKey(k) ? raw[k] : sdDefaults[k]});
}

/// requireDeleteReason() from entry-rules.tsx. Returns false when the user cancelled.
Future<bool> requireDeleteReason(BuildContext context, String table, String rowId, String module) async {
  final r = await db.rpc('er_my_rules');
  if (r is! Map || r['admin'] == true || (r['modules'] as Map?)?[module]?['delete_reason'] != true) return true;
  if (!context.mounted) return false;
  final reason = await promptText(context, 'Why are you deleting this?');
  if (reason == null || reason.trim().length < 3) {
    toast('Delete cancelled: a reason is required', error: true);
    return false;
  }
  await db.rpc('er_log_delete_reason', params: {'_table': table, '_row': rowId, '_reason': reason.trim()});
  return true;
}
