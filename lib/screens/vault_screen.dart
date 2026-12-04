// Port of src/routes/_app/company-vault.tsx + lib/vault.ts + components/vault/*.
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FileOptions;
import 'package:url_launcher/url_launcher.dart';

import '../core/calc.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/rules.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/attachments.dart';
import '../ui/widgets.dart';
import '../core/log.dart';

const vaultBucket = 'company-vault';
const reminderOptions = [90, 60, 30, 15, 7, 1];
const actionTypes = ['Renew', 'Pay Fee', 'Submit Document', 'Collect Original', 'Contact Lawyer', 'Contact Bank', 'Update Information', 'Replace Document', 'Custom Action'];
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

Color statusColor(String s) => switch (s) { 'valid' => AppColors.success, 'expiring' => AppColors.warning, 'expired' => AppColors.danger, _ => AppColors.muted };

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
        'doc': d, 'actionId': a['id'], 'days': n, 'action': 'action',
        'problem': '${a['action_type']}${n == null ? ' pending' : n < 0 ? ' — overdue ${-n} days' : n == 0 ? ' — due today' : ' — due in $n days'}',
      });
    }
  }
  out.sort((a, b) => ((a['days'] as int?) ?? 9999).compareTo((b['days'] as int?) ?? 9999));
  return out;
}

// ---------- permissions ----------
const _vaultRba = {
  'view': 'view', 'view_details': 'documents.view_details', 'add_documents': 'documents.create', 'edit_documents': 'documents.edit',
  'delete_documents': 'documents.delete', 'download': 'documents.download', 'share': 'documents.share',
  'upload_attachment': 'attachment.upload', 'replace_attachment': 'attachment.replace',
  'view_transactions': 'transactions_view', 'add_transactions': 'transactions_create', 'transactions_edit': 'transactions_edit',
  'edit_transactions': 'transactions_edit', 'manage_categories': 'categories_manage', 'manage_folders': 'folders_manage',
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
      final has = x.keys.contains(key) || (fileAlt != null && doc == null && x.keys.contains(fileAlt)) ||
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

class VaultData {
  final List<Map<String, dynamic>> docs, versions, txns, actions, categories, folders, shops;
  final Set<String> favorites;
  final Map<String, String> users;
  final VaultPerms perms;
  VaultData(this.docs, this.versions, this.txns, this.actions, this.categories, this.folders, this.shops, this.favorites, this.users, this.perms);
  String catName(dynamic id) => '${categories.where((c) => c['id'] == id).firstOrNull?['name'] ?? '—'}';
  String shopName(dynamic id) => '${shops.where((c) => c['id'] == id).firstOrNull?['name'] ?? '—'}';
}

Future<List<dynamic>> _safeTxns() async {
  try {
    return await db.from('vault_transactions').select().eq('is_deleted', false).order('txn_date', ascending: false);
  } catch (_) {
    return [];
  }
}

Future<VaultData> loadVault() async {
  final r = await Future.wait<dynamic>([
    db.from('vault_documents').select().eq('is_deleted', false).order('updated_at', ascending: false),
    db.from('vault_document_versions').select().order('created_at', ascending: false),
    _safeTxns(),
    db.from('vault_actions').select().order('created_at', ascending: false),
    db.from('vault_favorites').select('document_id'),
    db.from('vault_categories').select().order('sort_order').order('name'),
    db.from('vault_folders').select().order('sort_order').order('name'),
    db.from('shops').select('id,name').eq('is_deleted', false).order('name'),
    profileNames(),
    VaultPerms.load(),
  ]);
  return VaultData(rows(r[0]), rows(r[1]), rows(r[2]), rows(r[3]), rows(r[5]), rows(r[6]), rows(r[7]),
      rows(r[4]).map((x) => '${x['document_id']}').toSet(), r[8] as Map<String, String>, r[9] as VaultPerms);
}

class VaultScreen extends StatefulWidget {
  const VaultScreen({super.key});
  @override
  State<VaultScreen> createState() => _VaultScreenState();
}

class _VaultScreenState extends State<VaultScreen> {
  final _k = GlobalKey<AsyncBodyState>();
  String tab = 'all', q = '', sort = 'urgent', fStatus = '', fCat = '', fShop = '', fWho = '', fExpFrom = '', fExpTo = '', fAdded = '';
  bool showFilters = false;

  void _reload() => _k.currentState?.reload();

  @override
  Widget build(BuildContext context) {
    return AsyncBody<VaultData>(
      key: _k,
      load: loadVault,
      builder: (context, d, reload) {
        if (!d.perms.can('view')) return EmptyState('You do not have access to Company Vault.');
        final att = attentionItems(d.docs, d.actions, d.versions);
        final live = d.docs.where((x) => x['is_archived'] != true).toList();
        int? dd(Map x) => daysUntil(x['expiry_date']);
        final t = q.toLowerCase();
        final txns = d.txns.where((x) => (tab != 'shops' || fShop.isEmpty || x['shop_id'] == fShop) &&
            (t.isEmpty || '${x['title']} ${x['party'] ?? ''} ${x['reference'] ?? ''} ${x['notes'] ?? ''} ${x['payment_method'] ?? ''} ${x['amount']} ${d.shopName(x['shop_id'])}'.toLowerCase().contains(t))).toList();
        var docs = d.docs.where((x) {
          if (tab == 'archived') {
            if (x['is_archived'] != true) return false;
          } else if (x['is_archived'] == true && !(t.isNotEmpty && tab == 'all')) {
            return false;
          }
          if (tab == 'favorites' && !d.favorites.contains(x['id'])) return false;
          if (tab == 'expiring') {
            final n = dd(x);
            if (n == null || n < 0 || n > 90) return false;
          }
          if (tab == 'expired' && docStatus(x) != 'expired') return false;
          if (tab == 'noexp' && x['expiry_date'] != null) return false;
          if (fStatus.isNotEmpty && docStatus(x) != fStatus) return false;
          if (fCat.isNotEmpty && x['category_id'] != fCat && d.categories.where((c) => c['id'] == x['category_id']).firstOrNull?['parent_id'] != fCat) return false;
          if (fShop.isNotEmpty && x['shop_id'] != fShop) return false;
          if (fWho.isNotEmpty && x['responsible_user_id'] != fWho) return false;
          if (fExpFrom.isNotEmpty && (x['expiry_date'] == null || '${x['expiry_date']}'.compareTo(fExpFrom) < 0)) return false;
          if (fExpTo.isNotEmpty && (x['expiry_date'] == null || '${x['expiry_date']}'.compareTo(fExpTo) > 0)) return false;
          if (fAdded.isNotEmpty && '${x['created_at'] ?? ''}'.substring(0, '${x['created_at'] ?? ''}'.length.clamp(0, 10)).compareTo(fAdded) < 0) return false;
          return t.isEmpty || '${x['name']} ${x['doc_number'] ?? ''} ${x['issued_by'] ?? ''} ${(x['tags'] as List? ?? []).join(' ')} ${d.catName(x['category_id'])} ${d.shopName(x['shop_id'])} ${x['notes'] ?? ''}'.toLowerCase().contains(t);
        }).toList();
        docs.sort((a, b) => switch (sort) {
              'expiry' => '${a['expiry_date'] ?? '9999'}'.compareTo('${b['expiry_date'] ?? '9999'}'),
              'added' => '${b['created_at']}'.compareTo('${a['created_at']}'),
              'updated' => '${b['updated_at']}'.compareTo('${a['updated_at']}'),
              'name' => '${a['name']}'.compareTo('${b['name']}'),
              _ => (dd(a) ?? 99999).compareTo(dd(b) ?? 99999),
            });
        docs = [...docs.where((x) => d.favorites.contains(x['id'])), ...docs.where((x) => !d.favorites.contains(x['id']))];
        final tabs = [
          ['all', 'All Papers', live.length],
          ['expiring', 'Expiring Soon', live.where((x) { final n = dd(x); return n != null && n >= 0 && n <= 90; }).length],
          ['expired', 'Expired', live.where((x) => docStatus(x) == 'expired').length],
          ['attention', 'Needs Attention', att.map((a) => (a['doc'] as Map)['id']).toSet().length],
          ['shops', 'Shops', 0],
          if (d.perms.can('view_transactions')) ['txns', 'Transactions', d.txns.length],
          ['favorites', 'Favorites', d.favorites.length],
          ['noexp', 'No Expiry', live.where((x) => x['expiry_date'] == null).length],
          ['archived', 'Archived', d.docs.where((x) => x['is_archived'] == true).length],
        ];
        DropdownButtonFormField<String> sel(String label, String v, List<List<String>> opts, ValueChanged<String> on) => DropdownButtonFormField<String>(
              key: ValueKey('$label/$v'),
              isExpanded: true,
              initialValue: v,
              decoration: InputDecoration(isDense: true, labelText: tr(label)),
              items: [for (final o in opts) DropdownMenuItem(value: o[0], child: Text(tr(o[1]), overflow: TextOverflow.ellipsis))],
              onChanged: (x) => setState(() => on(x ?? '')),
            );
        final shopOpts = [['', 'All Shops'], for (final s in d.shops) ['${s['id']}', '${s['name']}']];
        return Scaffold(
          floatingActionButton: tab == 'txns'
              ? (d.perms.can('add_transactions') ? FloatingActionButton.extended(heroTag: null, onPressed: () async { if (await vaultTxnForm(context, d)) _reload(); }, icon: const Icon(Icons.add), label: Text(tr('Add Transaction'))) : null)
              : (d.perms.can('add_documents') ? FloatingActionButton.extended(heroTag: null, key: const Key('vault-add'), onPressed: () async { if (await vaultDocForm(context, d)) _reload(); }, icon: const Icon(Icons.add), label: Text(tr('Add'))) : null),
          body: RefreshIndicator(
            onRefresh: reload,
            child: ListView(padding: const EdgeInsets.fromLTRB(12, 10, 12, 90), children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  for (final x in tabs)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text((x[2] as int) > 0 ? '${tr('${x[1]}')} ${x[2]}' : tr('${x[1]}')),
                        selected: tab == x[0],
                        onSelected: (_) => setState(() => tab = '${x[0]}'),
                      ),
                    ),
                ]),
              ),
              if (tab == 'shops') Padding(padding: const EdgeInsets.only(top: 6), child: sel('Shop', fShop, shopOpts, (v) => fShop = v)),
              const SizedBox(height: 6),
              Row(children: [
                Expanded(child: TextField(decoration: InputDecoration(isDense: true, prefixIcon: const Icon(Icons.search, size: 19), hintText: tr(tab == 'txns' ? 'Search transactions…' : 'Search papers and transactions…')), onChanged: (v) => setState(() => q = v.trim()))),
                if (tab != 'txns' && tab != 'attention')
                  IconButton(tooltip: tr('Filters'), isSelected: showFilters, icon: const Icon(Icons.tune), onPressed: () => setState(() => showFilters = !showFilters)),
                if (AppSession.instance.access!.isAdmin)
                  IconButton(key: const Key('vault-perms'), tooltip: tr('Company Vault permissions'), icon: const Icon(Icons.admin_panel_settings_outlined), onPressed: () async {
                    if (await _permsSheet(context, d)) _reload();
                  }),
                if (d.perms.can('manage_categories'))
                  IconButton(tooltip: tr('Categories'), icon: const Icon(Icons.folder_copy_outlined), onPressed: () async {
                    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _VaultCategories(d: d)));
                    _reload();
                  }),
              ]),
              if (showFilters && tab != 'txns' && tab != 'attention')
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(children: [
                      sel('Sort', sort, [['urgent', 'Most urgent'], ['expiry', 'Expiry date'], ['added', 'Recently added'], ['updated', 'Recently updated'], ['name', 'Name']], (v) => sort = v.isEmpty ? 'urgent' : v),
                      const SizedBox(height: 8),
                      sel('Status', fStatus, [['', 'All statuses'], ['valid', 'Valid'], ['expiring', 'Expiring soon'], ['expired', 'Expired'], ['no_expiry', 'No expiry'], ['archived', 'Archived']], (v) => fStatus = v),
                      const SizedBox(height: 8),
                      sel('Category', fCat, [['', 'All categories'], for (final c in d.categories.where((c) => c['kind'] == null || c['kind'] == 'document')) ['${c['id']}', '${c['parent_id'] != null ? '— ' : ''}${c['name']}']], (v) => fCat = v),
                      const SizedBox(height: 8),
                      sel('Shop', fShop, shopOpts, (v) => fShop = v),
                      const SizedBox(height: 8),
                      sel('Responsible', fWho, [['', 'Anyone responsible'], for (final e in d.users.entries) [e.key, e.value]], (v) => fWho = v),
                      const SizedBox(height: 8),
                      Row(children: [
                        Expanded(child: DateField(label: 'Expiry from', value: fExpFrom.isEmpty ? '' : fExpFrom, onChanged: (v) => setState(() => fExpFrom = v))),
                        const SizedBox(width: 8),
                        Expanded(child: DateField(label: 'Expiry to', value: fExpTo, onChanged: (v) => setState(() => fExpTo = v))),
                      ]),
                      const SizedBox(height: 8),
                      DateField(label: 'Added since', value: fAdded, onChanged: (v) => setState(() => fAdded = v)),
                      Align(alignment: Alignment.centerRight, child: TextButton(onPressed: () => setState(() { fStatus = ''; fCat = ''; fShop = ''; fWho = ''; fExpFrom = ''; fExpTo = ''; fAdded = ''; }), child: Text(tr('Clear filters')))),
                    ]),
                  ),
                ),
              if (tab == 'attention') ...[
                if (att.isEmpty) EmptyState('Nothing needs attention.'),
                for (final a in att)
                  Card(
                    child: ListTile(
                      leading: Icon(Icons.warning_amber, color: (a['days'] as int? ?? 1) < 0 ? AppColors.danger : AppColors.warning),
                      title: Text('${(a['doc'] as Map)['name']}'),
                      subtitle: Text(tr('${a['problem']}')),
                      trailing: a['action'] == 'action'
                          ? IconButton(
                              icon: const Icon(Icons.check_circle_outline),
                              onPressed: () async {
                                await _toggleAction(d.actions.firstWhere((x) => x['id'] == a['actionId']));
                                _reload();
                              },
                            )
                          : null,
                      onTap: () => _openDoc(d, a['doc'] as Map<String, dynamic>),
                    ),
                  ),
              ] else if (tab == 'txns') ...[
                if (txns.isEmpty) EmptyState('No transactions'),
                for (final x in txns)
                  ListTile(
                    leading: Icon(x['txn_type'] == 'receipt' ? Icons.call_received : Icons.call_made, color: x['txn_type'] == 'receipt' ? AppColors.success : AppColors.danger),
                    title: Text('${x['title']}'),
                    subtitle: Text('${x['txn_date']} · ${x['payment_method']}${x['party'] != null ? ' · ${x['party']}' : ''}'),
                    trailing: Text(sar(x['amount']), style: const TextStyle(fontWeight: FontWeight.w700)),
                    onTap: () => _txnDetail(d, x),
                  ),
              ] else ...[
                if (docs.isEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: DottedBox(child: Padding(padding: const EdgeInsets.symmetric(vertical: 34, horizontal: 20), child: Center(child: Text(tr('No documents yet. Tap Add to store your first paper.'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 13)))))),
                if (tab == 'shops' && txns.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(tr('Transactions'), style: const TextStyle(fontWeight: FontWeight.w700)),
                  for (final x in txns) ListTile(title: Text('${x['title']}'), subtitle: Text('${x['txn_date']} · ${d.shopName(x['shop_id'])}'), trailing: Text(sar(x['amount'])), onTap: () => _txnDetail(d, x)),
                ],
                for (final x in docs) _docTile(d, x),
              ],
            ]),
          ),
        );
      },
    );
  }

  Widget _docTile(VaultData d, Map<String, dynamic> x) {
    final s = docStatus(x);
    return Card(
      child: ListTile(
        leading: CircleAvatar(backgroundColor: statusColor(s).withValues(alpha: .12), child: Icon(Icons.description_outlined, color: statusColor(s))),
        title: Row(children: [
          Expanded(child: Text('${x['name']}', maxLines: 1, overflow: TextOverflow.ellipsis)),
          if (x['is_sensitive'] == true) const Icon(Icons.lock_outline, size: 14),
          if (d.favorites.contains(x['id'])) const Icon(Icons.star, size: 16, color: Colors.amber),
        ]),
        subtitle: Text('${d.catName(x['category_id'])}${x['shop_id'] != null ? ' · ${d.shopName(x['shop_id'])}' : ''}${x['expiry_date'] != null ? ' · ${tr('Expiry')} ${x['expiry_date']}' : ''}'),
        trailing: Pill(tr(statusText(x)), color: statusColor(s)),
        onTap: () => _openDoc(d, x),
      ),
    );
  }

  Future<void> _toggleAction(Map a) async {
    try {
      await db.from('vault_actions').update(a['is_done'] == true
          ? {'is_done': false, 'done_at': null, 'done_by': null}
          : {'is_done': true, 'done_at': DateTime.now().toUtc().toIso8601String(), 'done_by': AppSession.instance.user!.id}).eq('id', a['id']);
      toast(a['is_done'] == true ? 'Marked as pending' : 'Marked as done');
    } catch (e) {
      toastError(e);
    }
  }

  Future<void> _openDoc(VaultData d, Map<String, dynamic> doc) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => VaultDocDetail(data: d, doc: doc, onToggleAction: _toggleAction)));
    _reload();
  }

  void _txnDetail(VaultData d, Map<String, dynamic> x) {
    showSheet(
      context,
      (c) => ListView(shrinkWrap: true, padding: const EdgeInsets.all(14), children: [
        Text('${x['title']}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        KV('Type', tr(x['txn_type'] == 'receipt' ? 'Received (in)' : 'Payment (out)')),
        KV('Amount', sar(x['amount']), bold: true),
        KV('Date', '${x['txn_date']}'),
        KV('Method', '${x['payment_method']}'),
        if (x['party'] != null) KV('Party', '${x['party']}'),
        if (x['reference'] != null) KV('Reference', '${x['reference']}'),
        KV('Category', d.catName(x['category_id'])),
        if (x['shop_id'] != null) KV('Shop', d.shopName(x['shop_id'])),
        if (x['notes'] != null) KV('Notes', '${x['notes']}'),
        KV('Added by', d.users['${x['created_by']}'] ?? '—'),
        if (x['receipt_path'] != null) TextButton.icon(onPressed: () => openVaultFile('${x['receipt_path']}'), icon: const Icon(Icons.receipt), label: Text(tr('Open receipt'))),
        Row(children: [
          if (d.perms.can('edit_transactions'))
            Expanded(
              child: OutlinedButton(
                onPressed: () async {
                  Navigator.pop(c);
                  if (await vaultTxnForm(context, d, txn: x)) _reload();
                },
                child: Text(tr('Edit')),
              ),
            ),
          const SizedBox(width: 8),
          if (d.perms.can('delete_transactions'))
            Expanded(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
                onPressed: () async {
                  if (!await confirm(c, 'Delete transaction?', danger: true)) return;
                  try {
                    await db.from('vault_transactions').update({'is_deleted': true, 'deleted_at': DateTime.now().toUtc().toIso8601String(), 'deleted_by': AppSession.instance.user!.id}).eq('id', x['id']);
                    toast('Transaction deleted');
                    if (c.mounted) Navigator.pop(c);
                    _reload();
                  } catch (e) {
                    toastError(e);
                  }
                },
                child: Text(tr('Delete')),
              ),
            ),
        ]),
      ]),
    );
  }
}

class VaultDocDetail extends StatefulWidget {
  final VaultData data;
  final Map<String, dynamic> doc;
  final Future<void> Function(Map) onToggleAction;
  const VaultDocDetail({super.key, required this.data, required this.doc, required this.onToggleAction});
  @override
  State<VaultDocDetail> createState() => _VaultDocDetailState();
}

class _VaultDocDetailState extends State<VaultDocDetail> {
  late VaultData d = widget.data;
  late Map<String, dynamic> doc = widget.doc;

  Future<void> _refresh() async {
    final n = await loadVault();
    final x = n.docs.where((e) => e['id'] == doc['id']).firstOrNull;
    if (!mounted) return;
    if (x == null) return Navigator.pop(context);
    setState(() {
      d = n;
      doc = x;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = d.perms;
    final versions = d.versions.where((v) => v['document_id'] == doc['id']).toList();
    final current = versions.where((v) => v['is_current'] == true).firstOrNull ?? versions.firstOrNull;
    final actions = d.actions.where((a) => a['document_id'] == doc['id']).toList();
    final txns = d.txns.where((t) => t['document_id'] == doc['id']).toList();
    final fav = d.favorites.contains(doc['id']);
    final s = docStatus(doc);
    return Scaffold(
      appBar: AppBar(title: Text('${doc['name']}'), actions: [
        IconButton(
          icon: Icon(fav ? Icons.star : Icons.star_border, color: fav ? Colors.amber : null),
          onPressed: () async {
            try {
              if (fav) {
                await db.from('vault_favorites').delete().eq('document_id', doc['id']).eq('user_id', AppSession.instance.user!.id);
              } else {
                await db.from('vault_favorites').insert({'document_id': doc['id']});
              }
              await _refresh();
            } catch (e) {
              toastError(e);
            }
          },
        ),
        PopupMenuButton<String>(
          onSelected: _menu,
          itemBuilder: (_) => [
            if (p.can('edit_documents', doc)) PopupMenuItem(value: 'edit', child: Text(tr('Edit'))),
            if (p.can('edit_documents', doc)) PopupMenuItem(value: 'renew', child: Text(tr('Renew'))),
            if (p.can('replace_attachment', doc)) PopupMenuItem(value: 'replace', child: Text(tr('Replace file'))),
            if (p.can('edit_documents', doc)) PopupMenuItem(value: 'action', child: Text(tr('Add next action'))),
            if (p.can('delete_documents', doc) && p.can('edit_documents', doc)) PopupMenuItem(value: 'archive', child: Text(tr(doc['is_archived'] == true ? 'Unarchive' : 'Archive'))),
            if (p.can('delete_documents', doc)) PopupMenuItem(value: 'delete', child: Text(tr('Delete'), style: const TextStyle(color: AppColors.danger))),
          ],
        ),
      ]),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(padding: const EdgeInsets.all(12), children: [
          SectionCard(
            title: 'Details',
            trailing: Pill(tr(statusText(doc)), color: statusColor(s)),
            child: Column(children: [
              KV('Category', d.catName(doc['category_id'])),
              if (doc['shop_id'] != null) KV('Shop', d.shopName(doc['shop_id'])),
              if (doc['doc_number'] != null) KV('Document No.', '${doc['doc_number']}'),
              if (doc['issued_by'] != null) KV('Issued by', '${doc['issued_by']}'),
              KV('Issue date', '${doc['issue_date'] ?? '—'}'),
              KV('Expiry date', '${doc['expiry_date'] ?? '—'}'),
              if (doc['renewal_date'] != null) KV('Renewal date', '${doc['renewal_date']}'),
              KV('Responsible', d.users['${doc['responsible_user_id']}'] ?? '—'),
              if (nextReminder(doc) != null) KV('Next reminder', nextReminder(doc)!),
              if ((doc['tags'] as List?)?.isNotEmpty == true) KV('Tags', (doc['tags'] as List).join(', ')),
              if (doc['renewal_fee_pending'] == true) KV('Renewal fee', tr('Pending'), color: AppColors.warning),
              if (doc['notes'] != null) KV('Notes', '${doc['notes']}'),
            ]),
          ),
          if (current?['file_path'] != null && (p.can('view_details', doc) || p.can('download', doc)))
            FilledButton.icon(onPressed: () => openVaultFile('${current!['file_path']}', docId: '${doc['id']}'), icon: const Icon(Icons.open_in_new), label: Text(tr('Open current file'))),
          SectionCard(
            title: 'Next actions',
            child: Column(children: [
              if (actions.isEmpty) Text(tr('No actions')),
              for (final a in actions)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: a['is_done'] == true,
                  title: Text('${a['action_type']}'),
                  subtitle: Text('${a['due_date'] ?? ''} · ${d.users['${a['responsible_user_id']}'] ?? '—'}${a['notes'] != null ? '\n${a['notes']}' : ''}'),
                  onChanged: p.can('edit_documents', doc)
                      ? (_) async {
                          await widget.onToggleAction(a);
                          await _refresh();
                        }
                      : null,
                ),
            ]),
          ),
          SectionCard(
            title: 'Version history',
            child: Column(children: [
              for (final v in versions)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(v['is_current'] == true ? Icons.check_circle : Icons.history, color: v['is_current'] == true ? AppColors.success : AppColors.muted),
                  title: Text('${v['version_label'] ?? v['kind']}'),
                  subtitle: Text('${v['issue_date'] ?? ''} → ${v['expiry_date'] ?? ''}${v['renewal_cost'] != null ? ' · ${sar(v['renewal_cost'])}' : ''}'),
                  trailing: v['file_path'] == null ? null : IconButton(icon: const Icon(Icons.open_in_new, size: 18), onPressed: () => openVaultFile('${v['file_path']}', docId: '${doc['id']}')),
                ),
            ]),
          ),
          if (p.can('view_transactions') && txns.isNotEmpty)
            SectionCard(
              title: 'Transactions',
              child: Column(children: [for (final t in txns) KV('${t['title']} · ${t['txn_date']}', sar(t['amount']))]),
            ),
        ]),
      ),
    );
  }

  Future<void> _menu(String v) async {
    switch (v) {
      case 'edit':
        if (await vaultDocForm(context, d, doc: doc)) await _refresh();
      case 'renew':
      case 'replace':
        if (await vaultRenewForm(context, doc, v, d.perms.can('add_transactions'))) await _refresh();
      case 'action':
        if (await vaultActionForm(context, d, doc)) await _refresh();
      case 'archive':
        try {
          await db.from('vault_documents').update({'is_archived': doc['is_archived'] != true}).eq('id', doc['id']);
          toast(doc['is_archived'] == true ? 'Unarchived' : 'Archived');
          await _refresh();
        } catch (e) {
          toastError(e);
        }
      case 'delete':
        if (!await confirm(context, 'Delete this document?', message: tr('It moves to the Recycle Bin.'), danger: true)) return;
        try {
          await db.from('vault_documents').update({'is_deleted': true, 'deleted_at': DateTime.now().toUtc().toIso8601String(), 'deleted_by': AppSession.instance.user!.id}).eq('id', doc['id']);
          toast('Document deleted');
          if (mounted) Navigator.pop(context);
        } catch (e) {
          toastError(e);
        }
    }
  }
}

Widget _dateBtn(BuildContext c, String label, String? v, void Function(String?) set) => OutlinedButton(
      onPressed: () async {
        final x = await pickDate(c, v == null || v.isEmpty ? DateTime.now() : DateTime.parse(v));
        set(x == null ? v : ymd(x));
      },
      onLongPress: () => set(null),
      child: Text('${tr(label)}: ${v ?? '—'}', style: const TextStyle(fontSize: 12)),
    );

Future<bool> vaultDocForm(BuildContext context, VaultData d, {Map<String, dynamic>? doc}) async {
  final e = doc ?? {};
  TextEditingController c(String k) => TextEditingController(text: e[k] == null ? '' : '${e[k]}');
  final name = c('name'), number = c('doc_number'), issuedBy = c('issued_by'), notes = c('notes');
  final tags = TextEditingController(text: ((e['tags'] as List?) ?? []).join(', '));
  String? cat = e['category_id']?.toString(), folder = e['folder_id']?.toString(), shop = e['shop_id']?.toString(), who = e['responsible_user_id']?.toString();
  String? issue = e['issue_date']?.toString(), expiry = e['expiry_date']?.toString(), renewal = e['renewal_date']?.toString();
  final reminders = <int>{...((e['reminder_days'] as List?) ?? (doc == null ? [30, 7] : [])).map((x) => toNum(x).toInt())};
  var sensitive = e['is_sensitive'] == true, feePending = e['renewal_fee_pending'] == true;
  PickedFile? file;
  final docCats = d.categories.where((x) => x['kind'] == 'document' && (x['is_active'] != false || x['id'] == cat)).toList();
  final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
    builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
      Future<void> save() async {
        if (name.text.trim().isEmpty) return toast('Document name is required', error: true);
        if (issue != null && expiry != null && expiry!.compareTo(issue!) < 0) return toast('Expiry date cannot be before issue date', error: true);
        String? t(TextEditingController x) => x.text.trim().isEmpty ? null : x.text.trim();
        final payload = {
          'name': name.text.trim(), 'category_id': cat, 'folder_id': folder, 'shop_id': shop, 'doc_number': t(number), 'issued_by': t(issuedBy),
          'issue_date': issue, 'expiry_date': expiry, 'renewal_date': renewal, 'responsible_user_id': who,
          'tags': tags.text.split(',').map((x) => x.trim()).where((x) => x.isNotEmpty).toList(), 'notes': t(notes),
          'reminder_days': reminders.toList()..sort((a, b) => b.compareTo(a)), 'custom_reminders': e['custom_reminders'] ?? [],
          'is_sensitive': sensitive, 'allowed_roles': sensitive ? (e['allowed_roles'] ?? []) : [], 'allowed_users': sensitive ? (e['allowed_users'] ?? []) : [],
          'renewal_fee_pending': feePending,
        };
        try {
          if (doc != null) {
            await db.from('vault_documents').update(payload).eq('id', doc['id']);
            if (file != null) {
              final up = await uploadVaultFile(file!, 'docs/${doc['id']}');
              await db.rpc('vault_add_version', params: {
                '_doc': doc['id'], '_file_path': up.path, '_file_name': up.name, '_mime': up.mime, '_issue': issue, '_expiry': expiry, '_cost': null, '_notes': null,
                '_label': 'Replaced file', '_kind': 'upload', '_create_txn': false, '_txn_method': null,
              });
            }
          } else {
            final row = await db.from('vault_documents').insert(payload).select('id').single();
            final up = file == null ? null : await uploadVaultFile(file!, 'docs/${row['id']}');
            await db.rpc('vault_add_version', params: {
              '_doc': row['id'], '_file_path': up?.path, '_file_name': up?.name, '_mime': up?.mime, '_issue': issue, '_expiry': expiry, '_cost': null, '_notes': null,
              '_label': issue != null ? '${issue!.substring(0, 4)} Version' : 'Original', '_kind': 'initial', '_create_txn': false, '_txn_method': null,
            });
          }
          toast(doc != null ? 'Document updated' : 'Document added');
          if (ctx.mounted) Navigator.pop(ctx, true);
        } catch (err) {
          toastError(err);
        }
      }

      return Scaffold(
        appBar: AppBar(title: Text(tr(doc == null ? 'Add Document' : 'Edit Document'))),
        body: ListView(padding: const EdgeInsets.all(14), children: [
          TextField(key: const Key('vd-name'), controller: name, decoration: InputDecoration(labelText: tr('Document name *'))),
          DropdownButtonFormField<String?>(isExpanded: true, 
            initialValue: cat,
            decoration: InputDecoration(labelText: tr('Category')),
            items: [DropdownMenuItem(value: null, child: Text('—')), for (final x in docCats) DropdownMenuItem(value: '${x['id']}', child: Text('${x['name']}'))],
            onChanged: (v) => set(() => cat = v),
          ),
          DropdownButtonFormField<String?>(isExpanded: true, 
            initialValue: shop,
            decoration: InputDecoration(labelText: tr('Shop')),
            items: [DropdownMenuItem(value: null, child: Text('—')), for (final x in d.shops) DropdownMenuItem(value: '${x['id']}', child: Text('${x['name']}'))],
            onChanged: (v) => set(() => shop = v),
          ),
          if (d.folders.isNotEmpty)
            DropdownButtonFormField<String?>(isExpanded: true, 
              initialValue: folder,
              decoration: InputDecoration(labelText: tr('Folder')),
              items: [DropdownMenuItem(value: null, child: Text('—')), for (final x in d.folders) DropdownMenuItem(value: '${x['id']}', child: Text('${x['name']}'))],
              onChanged: (v) => set(() => folder = v),
            ),
          TextField(controller: number, decoration: InputDecoration(labelText: tr('Document number'))),
          TextField(controller: issuedBy, decoration: InputDecoration(labelText: tr('Issued by'))),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            _dateBtn(ctx, 'Issue date', issue, (v) => set(() => issue = v)),
            _dateBtn(ctx, 'Expiry date', expiry, (v) => set(() => expiry = v)),
            _dateBtn(ctx, 'Renewal date', renewal, (v) => set(() => renewal = v)),
          ]),
          DropdownButtonFormField<String?>(isExpanded: true, 
            initialValue: who,
            decoration: InputDecoration(labelText: tr('Responsible')),
            items: [DropdownMenuItem(value: null, child: Text('—')), for (final u in d.users.entries) DropdownMenuItem(value: u.key, child: Text(u.value))],
            onChanged: (v) => set(() => who = v),
          ),
          const SizedBox(height: 8),
          FieldLabel('Reminders (days before expiry)'),
          Wrap(spacing: 6, children: [
            for (final n in reminderOptions) FilterChip(label: Text('$n'), selected: reminders.contains(n), onSelected: (v) => set(() => v ? reminders.add(n) : reminders.remove(n))),
          ]),
          TextField(controller: tags, decoration: InputDecoration(labelText: tr('Tags (comma separated)'))),
          TextField(controller: notes, maxLines: 2, decoration: InputDecoration(labelText: tr('Notes'))),
          SwitchListTile(title: Text(tr('Renewal fee pending')), value: feePending, onChanged: (v) => set(() => feePending = v)),
          SwitchListTile(title: Text(tr('Sensitive document')), value: sensitive, onChanged: (v) => set(() => sensitive = v)),
          if ((doc == null && d.perms.can('upload_attachment')) || (doc != null && d.perms.can('replace_attachment', doc)))
            OutlinedButton.icon(
              onPressed: () async {
                final f = await pickAttachment(ctx);
                if (f != null) set(() => file = f);
              },
              icon: Icon(file == null ? Icons.attach_file : Icons.check_circle),
              label: Text(file == null ? tr(doc == null ? 'Attach file' : 'Replace file') : file!.name),
            ),
        ]),
        bottomNavigationBar: SafeArea(child: Padding(padding: const EdgeInsets.all(12), child: FilledButton(key: const Key('vd-save'), onPressed: save, child: Text(tr('Save'))))),
      );
    }),
  ));
  return ok == true;
}

Future<bool> vaultRenewForm(BuildContext context, Map<String, dynamic> doc, String mode, bool canAddTxn) async {
  PickedFile? file;
  String? issue = mode == 'renew' ? riyadhToday() : doc['issue_date']?.toString();
  String? expiry = mode == 'renew' ? null : doc['expiry_date']?.toString();
  final cost = TextEditingController(), notes = TextEditingController();
  var createTxn = canAddTxn;
  var method = 'cash';
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: Text(tr(mode == 'renew' ? 'Renew Document' : 'Replace File')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('${doc['name']} — ${tr('previous version is kept in history')}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
            OutlinedButton.icon(
              onPressed: () async {
                final f = await pickAttachment(c);
                if (f != null) set(() => file = f);
              },
              icon: Icon(file == null ? Icons.attach_file : Icons.check_circle),
              label: Text(file?.name ?? tr('Choose file')),
            ),
            _dateBtn(c, 'Issue date', issue, (v) => set(() => issue = v)),
            _dateBtn(c, 'Expiry date', expiry, (v) => set(() => expiry = v)),
            if (mode == 'renew') ...[
              TextField(controller: cost, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: tr('Renewal cost'))),
              if (canAddTxn) CheckboxListTile(contentPadding: EdgeInsets.zero, value: createTxn, title: Text(tr('Also record payment transaction')), onChanged: (v) => set(() => createTxn = v ?? false)),
              if (createTxn)
                DropdownButtonFormField<String>(isExpanded: true, 
                  initialValue: method,
                  decoration: InputDecoration(labelText: tr('Payment method')),
                  items: [for (final m in paymentMethods) DropdownMenuItem(value: m, child: Text(tr(m)))],
                  onChanged: (v) => set(() => method = v ?? 'cash'),
                ),
            ],
            TextField(controller: notes, decoration: InputDecoration(labelText: tr('Notes'))),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel'))),
          FilledButton(
            onPressed: () async {
              if (mode == 'replace' && file == null) return toast('Choose the new file', error: true);
              if (mode == 'renew' && expiry == null) return toast('Enter the new expiry date', error: true);
              if (issue != null && expiry != null && expiry!.compareTo(issue!) < 0) return toast('Expiry date cannot be before issue date', error: true);
              try {
                final up = file == null ? null : await uploadVaultFile(file!, 'docs/${doc['id']}');
                await db.rpc('vault_add_version', params: {
                  '_doc': doc['id'], '_file_path': up?.path, '_file_name': up?.name, '_mime': up?.mime, '_issue': issue, '_expiry': expiry,
                  '_cost': cost.text.isEmpty ? null : double.tryParse(cost.text), '_notes': notes.text.trim().isEmpty ? null : notes.text.trim(),
                  '_label': mode == 'renew' ? '${(issue ?? riyadhToday()).substring(0, 4)} Version' : 'Replaced file',
                  '_kind': mode == 'renew' ? 'renewal' : 'upload', '_create_txn': mode == 'renew' && createTxn, '_txn_method': method,
                });
                toast(mode == 'renew' ? 'Document renewed' : 'New file uploaded');
                if (c.mounted) Navigator.pop(c, true);
              } catch (err) {
                toastError(err);
              }
            },
            child: Text(tr('Save')),
          ),
        ],
      ),
    ),
  );
  return r == true;
}

Future<bool> vaultActionForm(BuildContext context, VaultData d, Map<String, dynamic> doc, {Map<String, dynamic>? action}) async {
  var type = '${action?['action_type'] ?? 'Renew'}';
  if (!actionTypes.contains(type)) type = 'Custom Action';
  final custom = TextEditingController(text: actionTypes.contains(action?['action_type']) ? '' : '${action?['action_type'] ?? ''}');
  String? due = action?['due_date']?.toString(), who = action?['responsible_user_id']?.toString();
  final notes = TextEditingController(text: '${action?['notes'] ?? ''}');
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: Text(tr(action == null ? 'Add Next Action' : 'Edit Next Action')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<String>(isExpanded: true, initialValue: type, items: [for (final a in actionTypes) DropdownMenuItem(value: a, child: Text(tr(a)))], onChanged: (v) => set(() => type = v ?? type)),
            if (type == 'Custom Action') TextField(controller: custom, decoration: InputDecoration(labelText: tr('Custom action'))),
            _dateBtn(c, 'Due date', due, (v) => set(() => due = v)),
            DropdownButtonFormField<String?>(isExpanded: true, 
              initialValue: who,
              decoration: InputDecoration(labelText: tr('Responsible')),
              items: [DropdownMenuItem(value: null, child: Text('—')), for (final u in d.users.entries) DropdownMenuItem(value: u.key, child: Text(u.value))],
              onChanged: (v) => set(() => who = v),
            ),
            TextField(controller: notes, decoration: InputDecoration(labelText: tr('Notes'))),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel'))),
          FilledButton(
            onPressed: () async {
              final t = type == 'Custom Action' ? custom.text.trim() : type;
              if (t.isEmpty) return toast('Enter the action', error: true);
              final payload = {'document_id': doc['id'], 'action_type': t, 'due_date': due, 'responsible_user_id': who, 'notes': notes.text.trim().isEmpty ? null : notes.text.trim()};
              try {
                if (action == null) {
                  await db.from('vault_actions').insert(payload);
                } else {
                  await db.from('vault_actions').update(payload).eq('id', action['id']);
                }
                toast('Next action saved');
                if (c.mounted) Navigator.pop(c, true);
              } catch (err) {
                toastError(err);
              }
            },
            child: Text(tr('Save action')),
          ),
        ],
      ),
    ),
  );
  return r == true;
}

Future<bool> vaultTxnForm(BuildContext context, VaultData d, {Map<String, dynamic>? txn}) async {
  final e = txn ?? {};
  final title = TextEditingController(text: '${e['title'] ?? ''}'), amount = TextEditingController(text: e['amount'] == null ? '' : '${e['amount']}');
  final party = TextEditingController(text: '${e['party'] ?? ''}'), ref = TextEditingController(text: '${e['reference'] ?? ''}'), notes = TextEditingController(text: '${e['notes'] ?? ''}');
  var type = '${e['txn_type'] ?? 'payment'}', method = '${e['payment_method'] ?? 'cash'}';
  String date = '${e['txn_date'] ?? riyadhToday()}';
  String? cat = e['category_id']?.toString(), shop = e['shop_id']?.toString(), docId = e['document_id']?.toString();
  PickedFile? file;
  final txCats = d.categories.where((x) => x['kind'] == 'transaction' && (x['is_active'] != false || x['id'] == cat)).toList();
  final r = await Navigator.of(context).push<bool>(MaterialPageRoute(
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => Scaffold(
        appBar: AppBar(title: Text(tr(txn == null ? 'Add Transaction' : 'Edit Transaction'))),
        body: ListView(padding: const EdgeInsets.all(14), children: [
          TextField(controller: title, decoration: InputDecoration(labelText: tr('Title *'))),
          SegmentedButton<String>(
            segments: [ButtonSegment(value: 'payment', label: Text(tr('Payment (out)'))), ButtonSegment(value: 'receipt', label: Text(tr('Received (in)')))],
            selected: {type},
            onSelectionChanged: (s) => set(() => type = s.first),
          ),
          TextField(controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: tr('Amount *'))),
          _dateBtn(ctx, 'Date', date, (v) => set(() => date = v ?? date)),
          DropdownButtonFormField<String>(isExpanded: true, initialValue: method, decoration: InputDecoration(labelText: tr('Payment method')), items: [for (final m in paymentMethods) DropdownMenuItem(value: m, child: Text(tr(m)))], onChanged: (v) => set(() => method = v ?? 'cash')),
          DropdownButtonFormField<String?>(isExpanded: true, initialValue: cat, decoration: InputDecoration(labelText: tr('Category')), items: [DropdownMenuItem(value: null, child: Text('—')), for (final x in txCats) DropdownMenuItem(value: '${x['id']}', child: Text('${x['name']}'))], onChanged: (v) => set(() => cat = v)),
          DropdownButtonFormField<String?>(isExpanded: true, initialValue: shop, decoration: InputDecoration(labelText: tr('Shop')), items: [DropdownMenuItem(value: null, child: Text('—')), for (final x in d.shops) DropdownMenuItem(value: '${x['id']}', child: Text('${x['name']}'))], onChanged: (v) => set(() => shop = v)),
          DropdownButtonFormField<String?>(initialValue: docId, isExpanded: true, decoration: InputDecoration(labelText: tr('Linked document')), items: [DropdownMenuItem(value: null, child: Text('—')), for (final x in d.docs) DropdownMenuItem(value: '${x['id']}', child: Text('${x['name']}', overflow: TextOverflow.ellipsis))], onChanged: (v) => set(() => docId = v)),
          TextField(controller: party, decoration: InputDecoration(labelText: tr('Party'))),
          TextField(controller: ref, decoration: InputDecoration(labelText: tr('Reference'))),
          TextField(controller: notes, decoration: InputDecoration(labelText: tr('Notes'))),
          OutlinedButton.icon(
            onPressed: () async {
              final f = await pickAttachment(ctx);
              if (f != null) set(() => file = f);
            },
            icon: Icon(file == null ? Icons.receipt_long : Icons.check_circle),
            label: Text(file?.name ?? tr('Attach receipt')),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () async {
              final amt = double.tryParse(amount.text);
              if (title.text.trim().isEmpty) return toast('Title is required', error: true);
              if (amt == null || amt < 0) return toast('Enter a valid amount', error: true);
              String? t(TextEditingController x) => x.text.trim().isEmpty ? null : x.text.trim();
              try {
                final up = file == null ? null : await uploadVaultFile(file!, 'receipts');
                final payload = <String, dynamic>{
                  'title': title.text.trim(), 'txn_type': type, 'category_id': cat, 'amount': amt, 'txn_date': date, 'party': t(party), 'payment_method': method,
                  'reference': t(ref), 'shop_id': shop, 'document_id': docId, 'notes': t(notes),
                  if (up != null) 'receipt_path': up.path,
                  if (up != null) 'receipt_mime': up.mime,
                };
                if (txn == null) {
                  await db.from('vault_transactions').insert(payload);
                } else {
                  await db.from('vault_transactions').update(payload).eq('id', txn['id']);
                }
                toast(txn == null ? 'Transaction added' : 'Transaction updated');
                if (ctx.mounted) Navigator.pop(ctx, true);
              } catch (err) {
                toastError(err);
              }
            },
            child: Text(tr('Save')),
          ),
        ]),
      ),
    ),
  ));
  return r == true;
}


/// ManageDialog in components/vault/vault-forms.tsx — document / transaction categories.
class _VaultCategories extends StatefulWidget {
  final VaultData d;
  const _VaultCategories({required this.d});
  @override
  State<_VaultCategories> createState() => _VaultCategoriesState();
}

class _VaultCategoriesState extends State<_VaultCategories> {
  String kind = 'document', parent = '';
  final name = TextEditingController();
  late List<Map<String, dynamic>> cats = widget.d.categories;

  Future<void> _refresh() async {
    cats = rows(await db.from('vault_categories').select().order('sort_order').order('name'));
    safeSet(() {});
  }

  Future<void> _add() async {
    if (name.text.trim().isEmpty) return;
    try {
      await db.from('vault_categories').insert({'name': name.text.trim(), 'kind': kind, 'parent_id': parent.isEmpty ? null : parent, 'sort_order': 100});
      name.clear();
      parent = '';
      await _refresh();
    } catch (e) {
      toastError(e);
    }
  }

  Future<void> _remove(Map c) async {
    final used = widget.d.docs.any((x) => x['category_id'] == c['id']) || widget.d.txns.any((t) => t['category_id'] == c['id']);
    try {
      if (used) {
        await db.from('vault_categories').update({'is_active': false}).eq('id', c['id']);
      } else {
        await db.from('vault_categories').delete().eq('id', c['id']);
      }
      toast(used ? 'Category is in use — archived instead' : 'Category deleted');
      await _refresh();
    } catch (e) {
      toastError(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = cats.where((c) => c['kind'] == kind).toList();
    final roots = list.where((c) => c['parent_id'] == null && c['is_active'] != false).toList();
    final ordered = [for (final r in list.where((c) => c['parent_id'] == null)) ...[r, ...list.where((s) => s['parent_id'] == r['id'])]];
    return Scaffold(
      appBar: AppBar(title: Text(tr('Categories'))),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        SegmentedButton<String>(
          segments: [ButtonSegment(value: 'document', label: Text(tr('Doc categories'))), ButtonSegment(value: 'transaction', label: Text(tr('Txn categories')))],
          selected: {kind},
          onSelectionChanged: (s) => setState(() { kind = s.first; parent = ''; }),
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: TextField(controller: name, decoration: InputDecoration(isDense: true, hintText: tr('New category')), onSubmitted: (_) => _add())),
          const SizedBox(width: 6),
          SizedBox(
            width: 140,
            child: DropdownButtonFormField<String>(
              key: ValueKey('p/$kind/$parent'),
              isExpanded: true,
              initialValue: parent,
              items: [DropdownMenuItem(value: '', child: Text(tr('Top level'))), for (final r in roots) DropdownMenuItem(value: '${r['id']}', child: Text('${tr('Sub of')} ${r['name']}', overflow: TextOverflow.ellipsis))],
              onChanged: (v) => setState(() => parent = v ?? ''),
            ),
          ),
          IconButton.filled(onPressed: _add, icon: const Icon(Icons.add)),
        ]),
        const SizedBox(height: 8),
        if (ordered.isEmpty) EmptyState('Nothing yet'),
        for (final c in ordered)
          ListTile(
            dense: true,
            title: Text('${c['parent_id'] != null ? '— ' : ''}${c['name']}${c['is_active'] == false ? ' (${tr('archived')})' : ''}',
                style: TextStyle(color: c['is_active'] == false || c['parent_id'] != null ? AppColors.muted : null)),
            trailing: c['is_active'] == false ? null : IconButton(icon: const Icon(Icons.delete_outline, size: 18), onPressed: () => _remove(c)),
          ),
      ]),
    );
  }
}


const _vaultCaps = [
  ['view', 'View Company Vault'], ['add_documents', 'Add Documents'], ['edit_documents', 'Edit / Renew Documents'], ['delete_documents', 'Delete / Archive Documents'],
  ['download', 'Download Documents'], ['share', 'Share Documents'], ['view_transactions', 'View Transactions'], ['add_transactions', 'Add Transactions'],
  ['edit_transactions', 'Edit / Delete Transactions'], ['manage_categories', 'Manage Categories'], ['manage_folders', 'Manage Shops'], ['view_sensitive', 'View Sensitive Documents'],
];
const _vaultRoles = ['manager', 'accountant', 'purchaser', 'verifier', 'cashier', 'deliveryman', 'sales_delivery', 'salesman', 'staff', 'viewer'];

Future<bool> _permsSheet(BuildContext context, VaultData d) async {
  final raw = await db.from('app_settings').select('vault_permissions').eq('id', 1).maybeSingle();
  final draft = <String, Set<String>>{
    for (final e in (((raw?['vault_permissions'] as Map?) ?? {}).entries)) '${e.key}': {...((e.value as List?) ?? []).map((x) => '$x')},
  };
  var saving = false, saved = false;
  if (!context.mounted) return false;
  await showSheet(context, (ctx) => StatefulBuilder(builder: (ctx, set) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: .9,
        builder: (ctx, sc) => ListView(controller: sc, padding: const EdgeInsets.all(16), children: [
          Text(tr('Company Vault permissions'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(tr('Admins always have full access. Tick the roles allowed for each action. A user with several roles gets every right any of their roles has. Users also need the "Company Vault" page turned on in Rules & Permission.'),
              style: TextStyle(fontSize: 12, color: AppColors.muted)),
          const SizedBox(height: 10),
          for (final c in _vaultCaps)
            Panel(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr(c[1]), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                const SizedBox(height: 8),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final r in _vaultRoles)
                    FilterChip(
                      label: Text(r.replaceAll('_', ' & '), style: const TextStyle(fontSize: 11.5)),
                      selected: draft[c[0]]?.contains(r) ?? false,
                      onSelected: (v) => set(() => v ? (draft[c[0]] ??= {}).add(r) : draft[c[0]]?.remove(r)),
                    ),
                ]),
              ]),
            ),
          const SizedBox(height: 10),
          GradientButton(tr(saving ? 'Saving…' : 'Save permissions'), height: 48, onPressed: saving
              ? null
              : () async {
                  set(() => saving = true);
                  try {
                    try {
                      await db.rpc('ensure_app_settings');
                    } catch (e, st) {
                      logError('vault_screen:1096', e, st);
                    }
                    await db.from('app_settings').update({'vault_permissions': {for (final e in draft.entries) e.key: e.value.toList()}}).eq('id', 1);
                    toast('Company Vault permissions saved');
                    saved = true;
                    if (ctx.mounted) Navigator.pop(ctx);
                  } catch (e) {
                    toastError(e);
                    set(() => saving = false);
                  }
                }),
        ]),
      )));
  return saved;
}
