// Port of src/routes/_app/company-vault.tsx + lib/vault.ts + components/vault/*.
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FileOptions;
import 'package:url_launcher/url_launcher.dart';

import '../ui/lucide.dart';
import '../core/calc.dart';
import '../core/export_kit.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/rules.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/attachments.dart';
import '../ui/widgets.dart';
import '../core/log.dart';
import '../core/num_input.dart';
import '../ui/load_state.dart';
import '../data/books.dart';

part 'vault_list.dart';
part 'vault_forms.dart';
part 'vault_permissions.dart';
part 'vault_forms_categories.dart';
part 'vault_list_txn_detail.dart';
part 'vault_list_doc_detail.dart';

const vaultBucket = 'company-vault';
const reminderOptions = [90, 60, 30, 15, 7, 1];
const actionTypes = [
  'Renew',
  'Pay Fee',
  'Submit Document',
  'Collect Original',
  'Contact Lawyer',
  'Contact Bank',
  'Update Information',
  'Replace Document',
  'Custom Action'
];
const paymentMethods = ['cash', 'bank', 'card', 'cheque', 'mobile', 'other'];

int? daysUntil(dynamic date) {
  if (date == null || '$date'.isEmpty) return null;
  final t = DateTime.parse('${riyadhToday()}T00:00:00Z');
  final d = DateTime.parse('${'$date'.substring(0, 10)}T00:00:00Z');
  return (d.difference(t).inHours / 24).round();
}

String docStatus(Map d) {
  if (d['is_archived'] == true) return 'archived';
  final n = daysUntil(d['expiry_date']);
  if (n == null) return 'no_expiry';
  if (n < 0) return 'expired';
  if (n <= 30) return 'expiring';
  return 'valid';
}

String statusText(Map d) {
  final s = docStatus(d);
  final n = daysUntil(d['expiry_date']);
  if (s == 'archived') return 'Archived';
  if (s == 'no_expiry') return 'No Expiry';
  if (n == 0) return 'Expires Today';
  if (n! < 0) return 'Expired ${-n} Day${n == -1 ? '' : 's'} Ago';
  if (s == 'expiring') return 'Expires in $n Day${n == 1 ? '' : 's'}';
  return 'Valid';
}

Color statusColor(String s) =>
    switch (s) { 'valid' => AppColors.success, 'expiring' => AppColors.warning, 'expired' => AppColors.danger, _ => AppColors.muted };

List<String> reminderDates(Map d) {
  final out = <String>{};
  if (d['expiry_date'] != null) {
    for (final n in (d['reminder_days'] as List? ?? [])) {
      out.add(ymd(DateTime.parse('${d['expiry_date']}T00:00:00Z').subtract(Duration(days: toNum(n).toInt()))));
    }
  }
  for (final c in (d['custom_reminders'] as List? ?? [])) {
    out.add('$c');
  }
  return out.toList()..sort();
}

String? nextReminder(Map d) {
  final t = riyadhToday();
  return reminderDates(d).where((x) => x.compareTo(t) >= 0).firstOrNull;
}

List<Map<String, dynamic>> attentionItems(List<Map<String, dynamic>> docs, List<Map<String, dynamic>> actions, List<Map<String, dynamic>> versions) {
  final out = <Map<String, dynamic>>[];
  final hasFile = versions.where((v) => v['file_path'] != null).map((v) => v['document_id']).toSet();
  final t = riyadhToday();
  for (final d in docs) {
    if (d['is_archived'] == true) continue;
    final n = daysUntil(d['expiry_date']);
    if (n != null && n < 0) {
      out.add({'doc': d, 'problem': 'Expired ${-n} days ago', 'days': n, 'action': 'update'});
    } else if (n != null && n <= 30) {
      out.add({'doc': d, 'problem': n == 0 ? 'Expires today' : 'Expires in $n days', 'days': n, 'action': 'renew'});
    } else {
      final r = nextReminder(d);
      if (r != null && r.compareTo(t) <= 0) out.add({'doc': d, 'problem': 'Reminder: renewal required soon', 'days': n, 'action': 'renew'});
    }
    if (d['renewal_fee_pending'] == true) out.add({'doc': d, 'problem': 'Renewal fee pending', 'days': n, 'action': 'pay'});
    final missing = [if (!hasFile.contains(d['id'])) 'file', if (d['doc_number'] == null) 'document number', if (d['category_id'] == null) 'category'];
    if (missing.isNotEmpty) out.add({'doc': d, 'problem': 'Missing ${missing.join(', ')}', 'days': null, 'action': 'edit'});
  }
  final byId = {for (final d in docs) d['id']: d};
  for (final a in actions) {
    if (a['is_done'] == true) continue;
    final d = byId[a['document_id']];
    if (d == null || d['is_archived'] == true) continue;
    final n = daysUntil(a['due_date']);
    if (n == null || n <= 14) {
      out.add({
        'doc': d,
        'actionId': a['id'],
        'days': n,
        'action': 'action',
        'problem': '${a['action_type']}${n == null ? ' pending' : n < 0 ? ' — overdue ${-n} days' : n == 0 ? ' — due today' : ' — due in $n days'}',
      });
    }
  }
  out.sort((a, b) => ((a['days'] as int?) ?? 9999).compareTo((b['days'] as int?) ?? 9999));
  return out;
}

// ---------- permissions ----------
const _vaultRba = {
  'view': 'view',
  'view_details': 'documents.view_details',
  'add_documents': 'documents.create',
  'edit_documents': 'documents.edit',
  'delete_documents': 'documents.delete',
  'download': 'documents.download',
  'share': 'documents.share',
  'upload_attachment': 'attachment.upload',
  'replace_attachment': 'attachment.replace',
  'view_transactions': 'transactions_view',
  'add_transactions': 'transactions_create',
  'transactions_edit': 'transactions_edit',
  'edit_transactions': 'transactions_edit',
  'manage_categories': 'categories_manage',
  'manage_folders': 'folders_manage',
};
const _legacyFallback = {'view_details': 'view', 'upload_attachment': 'add_documents', 'replace_attachment': 'edit_documents'};
const _ownable = {'edit_documents', 'delete_documents'};
String vaultRbaKey(String cap) => 'important_papers.${_vaultRba[cap] ?? cap}';

class VaultPerms {
  final Map<String, dynamic> legacy;
  final Map<String, dynamic> er;
  VaultPerms(this.legacy, this.er);

  static Future<VaultPerms> load() async {
    final r = await Future.wait<dynamic>([
      db.from('app_settings').select('vault_permissions').eq('id', 1).maybeSingle(),
      myEntryRules(),
    ]);
    return VaultPerms(((r[0] as Map?)?['vault_permissions'] as Map?)?.cast<String, dynamic>() ?? {}, (r[1] as EntryRules).module('company_vault'));
  }

  bool _erBlocks(String cap) {
    if (AppSession.instance.access!.isAdmin) return false;
    if (['add_documents', 'add_transactions', 'upload_attachment'].contains(cap)) return er['can_add'] == false;
    if (['edit_documents', 'edit_transactions', 'transactions_edit', 'replace_attachment'].contains(cap)) return er['can_edit'] == false;
    if (cap == 'delete_documents' || cap == 'delete_transactions') return er['can_delete'] == false;
    return false;
  }

  bool can(String cap, [Map? doc]) {
    final a = AppSession.instance.access!;
    if (a.isAdmin) return true;
    if (_erBlocks(cap)) return false;
    if (cap == 'delete_transactions') cap = 'edit_transactions';
    if (!a.rbaActive) {
      final c = _legacyFallback[cap] ?? cap;
      return a.roles.any((r) => ((legacy[c] as List?) ?? []).contains(r));
    }
    final key = vaultRbaKey(cap);
    final own = _ownable.contains(cap);
    final fileAlt = cap == 'add_documents' ? vaultRbaKey('upload_attachment') : null;
    return a.rba.assignments.any((x) {
      final has = x.keys.contains(key) ||
          (fileAlt != null && doc == null && x.keys.contains(fileAlt)) ||
          (own && x.keys.contains('${key}_own') && (doc == null || doc['created_by'] == a.userId));
      if (!has) return false;
      if (doc == null || doc['shop_id'] == null) return true;
      return x.scope == 'all_view' || (x.scope == 'specific' && x.shopIds.contains('${doc['shop_id']}'));
    });
  }
}

Future<({String path, String name, String mime})> uploadVaultFile(PickedFile f, String prefix) async {
  final path = '$prefix/${DateTime.now().millisecondsSinceEpoch}-${Random().nextInt(1 << 30).toRadixString(36)}.${f.ext}';
  await db.storage.from(vaultBucket).uploadBinary(path, f.bytes, fileOptions: FileOptions(contentType: f.contentType));
  return (path: path, name: f.name, mime: f.contentType);
}

Future<void> openVaultFile(String path, {String? docId}) async {
  try {
    final url = await db.storage.from(vaultBucket).createSignedUrl(path, 3600);
    if (docId != null) {
      try {
        await db.rpc('vault_log_event', params: {'_doc': docId, '_action': 'preview', '_info': {}});
      } catch (e, st) {
        logError('vault_screen:172', e, st);
      }
    }
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (e) {
    toastError(e);
  }
}

Map<String, dynamic>? currentVersion(VaultData d, dynamic docId) {
  final v = d.versions.where((x) => x['document_id'] == docId).toList();
  return v.where((x) => x['is_current'] == true).firstOrNull ?? v.firstOrNull;
}

bool isPicture(Map? v) =>
    RegExp(r'\.(png|jpe?g|webp|gif)$', caseSensitive: false).hasMatch('${v?['file_name'] ?? v?['file_path'] ?? ''}') ||
    '${v?['mime'] ?? ''}'.startsWith('image/');

/// Sends the current files of [docs] to the phone's share sheet (WhatsApp, mail, save to phone …).
Future<void> shareVaultDocs(VaultData d, List<Map<String, dynamic>> docs) async {
  toast('Preparing files…');
  final files = <({List<int> bytes, String name, String mime})>[], skipped = <String>[];
  for (final x in docs) {
    final v = currentVersion(d, x['id']);
    if (or(v?['file_path'], '').isEmpty) {
      skipped.add('${x['name']}');
      continue;
    }
    try {
      files.add((
        bytes: await db.storage.from(vaultBucket).download('${v!['file_path']}'),
        name: or(v['file_name'], '${x['name']}'),
        mime: or(v['mime'], 'application/octet-stream')
      ));
    } catch (e, st) {
      logError('vault share', e, st);
      skipped.add('${x['name']}');
    }
  }
  if (files.isEmpty) return toast('No file to share', error: true);
  if (skipped.isNotEmpty) toast('${tr('No file attached')}: ${skipped.join(', ')}', error: true);
  try {
    await shareManyBytes(files);
    for (final x in docs) {
      db.rpc('vault_log_event', params: {
        '_doc': x['id'],
        '_action': 'share',
        '_info': {'batch': docs.length}
      }).then((_) {}, onError: (Object e, StackTrace st) => logError('vault share log', e, st));
    }
  } catch (e) {
    toastError(e);
  }
}

class VaultData {
  final List<Map<String, dynamic>> docs, versions, txns, actions, categories, folders, shops;
  final Set<String> favorites;
  final Map<String, String> users;
  final VaultPerms perms;

  /// Parts that could not be read.
  List<String> failed = const [];
  VaultData(this.docs, this.versions, this.txns, this.actions, this.categories, this.folders, this.shops, this.favorites, this.users, this.perms);
  String catName(dynamic id) => '${categories.where((c) => c['id'] == id).firstOrNull?['name'] ?? '—'}';
  String shopName(dynamic id) => '${shops.where((c) => c['id'] == id).firstOrNull?['name'] ?? '—'}';
}

Future<VaultData> loadVault() async {
  final p = LoadParts();
  final r = await Future.wait<dynamic>([
    db.from('vault_documents').select().eq('is_deleted', false).order('updated_at', ascending: false),
    db.from('vault_document_versions').select().order('created_at', ascending: false),
    p.get('Vault money',
        () => fetchAllRows(() => db.from('vault_transactions').select().eq('is_deleted', false).order('txn_date', ascending: false).order('id'))),
    db.from('vault_actions').select().order('created_at', ascending: false),
    db.from('vault_favorites').select('document_id'),
    db.from('vault_categories').select().order('sort_order').order('name'),
    db.from('vault_folders').select().order('sort_order').order('name'),
    db.from('shops').select('id,name').eq('is_deleted', false).order('name'),
    profileNames(),
    VaultPerms.load(),
  ]);
  return VaultData(rows(r[0]), rows(r[1]), rows(r[2]), rows(r[3]), rows(r[5]), rows(r[6]), rows(r[7]), rows(r[4]).map((x) => '${x['document_id']}').toSet(),
      r[8] as Map<String, String>, r[9] as VaultPerms)
    ..failed = p.failed;
}

class VaultScreen extends StatefulWidget {
  const VaultScreen({super.key});
  @override
  State<VaultScreen> createState() => _VaultScreenState();
}
