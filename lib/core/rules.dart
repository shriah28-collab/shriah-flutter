// Ports of src/lib/entry-rules.tsx, src/lib/soft-delete*.ts, src/lib/attachment-url.ts,
// src/hooks/use-entered-by.ts.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../ui/widgets.dart';
import 'i18n.dart';
import 'session.dart';
import 'log.dart';

// ---------------- Entry rules ----------------
class EntryRules {
  final Map<String, dynamic> raw;
  final bool admin;
  EntryRules(this.raw, this.admin);

  static const shopDefaults = <String, dynamic>{
    'types': {'sale': true, 'purchase': true, 'expense': true, 'withdraw': true},
    'edit_days': null, 'delete_days': null, 'own_only': false, 'max_amount': null,
    'delete_reason': false, 'lock_after_closing': false, 'work_from': null, 'work_to': null,
    'view_cash': true, 'can_view_reports': true, 'can_export': true, 'view_days': null,
    'negative_cash': 'off', 'idle_logout_min': null, 'require_pin': false,
  };
  static const moduleDefaults = <String, Map<String, dynamic>>{
    'price_compare': {'delete_reason': false, 'delete_needs_approval': true, 'edit_needs_approval': true, 'can_add': true, 'can_edit': true, 'can_delete': true},
    'purchase_tax': {
      'edit_days': null, 'delete_days': null, 'max_amount': null, 'can_report': true, 'can_export': true, 'can_cash_in': true,
      'needs_verify': true, 'sup_view': false, 'sup_add': false, 'sup_edit': false, 'sup_delete': false, 'sup_needs_approval': false,
    },
    'company_vault': {'delete_reason': false, 'delete_needs_approval': false, 'visible_categories': null, 'shop_scope': 'all', 'can_add': true, 'can_edit': true, 'can_delete': true},
  };

  dynamic _get(String k) => admin || !raw.containsKey(k) ? shopDefaults[k] : raw[k];
  bool get viewCash => _get('view_cash') != false;
  bool get canExport => _get('can_export') != false;
  bool get canViewReports => _get('can_view_reports') != false;
  bool get deleteReason => _get('delete_reason') == true;
  int? get viewDays => _get('view_days') == null ? null : (_get('view_days') as num).toInt();
  Map<String, dynamic> module(String m) => {
        ...moduleDefaults[m]!,
        if (!admin && raw['modules'] is Map && raw['modules'][m] is Map) ...Map<String, dynamic>.from(raw['modules'][m]),
      };
}

EntryRules? _rulesCache;
DateTime? _rulesAt;

Future<EntryRules> myEntryRules({bool fresh = false}) async {
  if (!fresh && _rulesCache != null && DateTime.now().difference(_rulesAt!) < const Duration(minutes: 1)) return _rulesCache!;
  try {
    final r = await db.rpc('er_my_rules');
    final m = r is Map ? Map<String, dynamic>.from(r) : <String, dynamic>{};
    _rulesCache = EntryRules(m, m['admin'] == true || m.isEmpty);
  } catch (_) {
    _rulesCache = EntryRules({}, true); // while unknown, nothing is hidden (same as web)
  }
  _rulesAt = DateTime.now();
  return _rulesCache!;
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
          '_action': a.group(1), '_entry': a.group(2)!.isEmpty ? null : a.group(2), '_type': a.group(3)!.isEmpty ? null : a.group(3),
          '_amount': a.group(4)!.isEmpty ? null : num.tryParse(a.group(4)!), '_reason': parts[0].trim(), '_changes': changes,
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
  await db.from(table).update({'is_deleted': true, 'deleted_at': DateTime.now().toUtc().toIso8601String(), 'deleted_by': uid}).eq('id', id).eq('is_deleted', false);
}

Future<void> restoreRecord(String table, String id) async {
  final uid = AppSession.instance.user!.id;
  final r = await db.from('user_roles').select('role').eq('user_id', uid).eq('role', 'admin').maybeSingle();
  if (r == null) throw Exception('Only admins can delete or restore records');
  await db.from(table).update({'is_deleted': false, 'deleted_at': null, 'deleted_by': null}).eq('id', id).eq('is_deleted', true);
}

// ---------------- people names ----------------
Map<String, String>? _names;
DateTime? _namesAt;
Future<Map<String, String>> profileNames() async {
  if (_names != null && DateTime.now().difference(_namesAt!) < const Duration(minutes: 10)) return _names!;
  final data = await db.from('profiles').select('id,full_name,username,email');
  _names = {
    for (final p in data)
      '${p['id']}': ((p['full_name'] ?? '').toString().isNotEmpty ? p['full_name'] : ((p['username'] ?? '').toString().isNotEmpty ? p['username'] : (p['email'] ?? 'User'))).toString(),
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
  await showSheet(
    context,
    (c) => ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
      Text(tr('View Edit History'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      const SizedBox(height: 8),
      if (rows.isEmpty) Text(tr('No edits recorded yet.')),
      for (final r in rows)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text('${DateTime.tryParse('${r['changed_at']}')?.toLocal() ?? r['changed_at']}', style: const TextStyle(fontSize: 11))),
                Pill(r['action'] == 'soft_delete' ? 'Moved to Recycle Bin' : (r['action'] == 'restore' ? 'Restored' : 'Edited')),
              ]),
              Text(names['${r['changed_by']}'] ?? '—', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              if (r['changes'] is Map)
                for (final f in (r['changes'] as Map).entries)
                  Text('${f.key}: ${(f.value is Map ? f.value['from'] : '')} → ${(f.value is Map ? f.value['to'] : f.value)}', style: const TextStyle(fontSize: 12)),
            ]),
          ),
        ),
    ]),
  );
}

// ---------------- Delivery & Sales permissions (app_settings.sales_delivery_permissions) ----------------
const sdDefaults = <String, dynamic>{
  'allow_price_change': false, 'max_discount_pct': 0, 'allow_negative_stock': false, 'allow_credit_sale': false,
  'allow_customer_create': true, 'allow_customer_edit': false, 'allow_invoice_edit': false, 'allow_invoice_delete': false,
  'allow_backdated': false, 'allow_sales_return': false, 'allow_return_without_invoice': false, 'allow_free_products': false,
  'view_purchase_rate': false, 'view_other_sales': false, 'allow_expense': false, 'allow_due_collection': true,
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
