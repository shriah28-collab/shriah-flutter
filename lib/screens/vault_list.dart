part of 'vault_screen.dart';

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
