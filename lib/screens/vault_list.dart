part of 'vault_screen.dart';

class _VaultScreenState extends State<VaultScreen> {
  final _k = GlobalKey<AsyncBodyState>();
  String tab = 'all', q = '', sort = 'urgent', fStatus = '', fCat = '', fShop = '', fWho = '', fExpFrom = '', fExpTo = '', fAdded = '';
  bool showFilters = false, selecting = false;
  final picked = <String>{};

  void _reload() => _k.currentState?.reload();

  @override
  Widget build(BuildContext context) {
    return AsyncBody<VaultData>(
      key: _k,
      load: loadVault,
      builder: (context, d, reload) {
        if (!d.perms.can('view')) return EmptyState('You do not have access to Company Vault.');
        if (d.failed.isNotEmpty && (tab == 'shops' || tab == 'txns'))
          return ListView(padding: const EdgeInsets.all(14), children: [MissingParts(d.failed, reload)]);
        final att = attentionItems(d.docs, d.actions, d.versions);
        final live = d.docs.where((x) => x['is_archived'] != true).toList();
        int? dd(Map x) => daysUntil(x['expiry_date']);
        final t = q.toLowerCase();
        final txns = d.txns
            .where((x) =>
                (tab != 'shops' || fShop.isEmpty || x['shop_id'] == fShop) &&
                (t.isEmpty ||
                    '${x['title']} ${x['party'] ?? ''} ${x['reference'] ?? ''} ${x['notes'] ?? ''} ${x['payment_method'] ?? ''} ${x['amount']} ${d.shopName(x['shop_id'])}'
                        .toLowerCase()
                        .contains(t)))
            .toList();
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
          if (fCat.isNotEmpty && x['category_id'] != fCat && d.categories.where((c) => c['id'] == x['category_id']).firstOrNull?['parent_id'] != fCat)
            return false;
          if (fShop.isNotEmpty && x['shop_id'] != fShop) return false;
          if (fWho.isNotEmpty && x['responsible_user_id'] != fWho) return false;
          if (fExpFrom.isNotEmpty && (x['expiry_date'] == null || '${x['expiry_date']}'.compareTo(fExpFrom) < 0)) return false;
          if (fExpTo.isNotEmpty && (x['expiry_date'] == null || '${x['expiry_date']}'.compareTo(fExpTo) > 0)) return false;
          if (fAdded.isNotEmpty && '${x['created_at'] ?? ''}'.substring(0, '${x['created_at'] ?? ''}'.length.clamp(0, 10)).compareTo(fAdded) < 0) return false;
          return t.isEmpty ||
              '${x['name']} ${x['doc_number'] ?? ''} ${x['issued_by'] ?? ''} ${(x['tags'] as List? ?? []).join(' ')} ${d.catName(x['category_id'])} ${d.shopName(x['shop_id'])} ${x['notes'] ?? ''}'
                  .toLowerCase()
                  .contains(t);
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
          [
            'expiring',
            'Expiring Soon',
            live.where((x) {
              final n = dd(x);
              return n != null && n >= 0 && n <= 90;
            }).length
          ],
          ['expired', 'Expired', live.where((x) => docStatus(x) == 'expired').length],
          ['attention', 'Needs Attention', att.map((a) => (a['doc'] as Map)['id']).toSet().length],
          ['shops', 'Shops', 0],
          if (d.perms.can('view_transactions')) ['txns', 'Transactions', d.txns.length],
          ['favorites', 'Favorites', d.favorites.length],
          ['noexp', 'No Expiry', live.where((x) => x['expiry_date'] == null).length],
          ['archived', 'Archived', d.docs.where((x) => x['is_archived'] == true).length],
        ];
        Widget sel(String v, List<List<String>> opts, ValueChanged<String> on) =>
            SelectBox(value: v, options: [for (final o in opts) (o[0], o[1])], onChanged: (x) => setState(() => on(x)));
        final shopOpts = [
          ['', 'All Shops'],
          for (final s in d.shops) ['${s['id']}', '${s['name']}']
        ];
        final chosen = [
          for (final x in docs)
            if (picked.contains('${x['id']}')) x
        ];
        final canPick = d.perms.can('share') || d.perms.can('download');
        final listTab = tab != 'txns' && tab != 'attention';
        double sum(String type) => txns.where((x) => x['txn_type'] == type).fold(0.0, (s, x) => s + toNum(x['amount']));
        Widget round(IconData icon, String tip, VoidCallback onTap, {Key? key, bool on = false}) => Padding(
              padding: const EdgeInsets.only(left: 7),
              child: Tooltip(
                message: tr(tip),
                child: InkWell(
                  key: key,
                  customBorder: const CircleBorder(),
                  onTap: onTap,
                  child: Container(
                      width: 42,
                      height: 42,
                      decoration:
                          BoxDecoration(shape: BoxShape.circle, color: on ? AppColors.soft : AppColors.card, border: Border.all(color: AppColors.border)),
                      child: Icon(icon, size: 17, color: AppColors.foreground)),
                ),
              ),
            );
        return Scaffold(
          floatingActionButton: selecting
              ? null
              : tab == 'txns'
                  ? (d.perms.can('add_transactions')
                      ? AddFab(
                          label: 'Add',
                          onPressed: () async {
                            if (await vaultTxnForm(context, d)) _reload();
                          })
                      : null)
                  : (d.perms.can('add_documents')
                      ? AddFab(
                          key: const Key('vault-add'),
                          label: 'Add',
                          onPressed: () async {
                            if (await vaultDocForm(context, d)) _reload();
                          })
                      : null),
          bottomNavigationBar: !selecting
              ? null
              : Container(
                  padding: const EdgeInsets.fromLTRB(16, 9, 8, 9),
                  decoration: BoxDecoration(color: AppColors.card, border: Border(top: BorderSide(color: AppColors.border))),
                  child: Row(children: [
                    Expanded(child: Text('${chosen.length} ${tr('Selected')}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
                    FilledButton.icon(
                        onPressed: chosen.isEmpty ? null : () => shareVaultDocs(d, chosen),
                        icon: const Icon(Lucide.share2, size: 16),
                        label: Text(tr('Share'))),
                    IconButton(
                        tooltip: tr('Clear'),
                        icon: const Icon(Lucide.x, size: 18),
                        onPressed: () => setState(() {
                              selecting = false;
                              picked.clear();
                            })),
                  ]),
                ),
          body: RefreshIndicator(
            onRefresh: reload,
            child: ListView(padding: const EdgeInsets.fromLTRB(14, 10, 14, 90), children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  for (final x in tabs)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoicePill(
                        label: Text((x[2] as int) > 0 ? '${tr('${x[1]}')} ${x[2]}' : tr('${x[1]}')),
                        selected: tab == x[0],
                        onSelected: (_) => setState(() => tab = '${x[0]}'),
                      ),
                    ),
                ]),
              ),
              if (tab == 'shops')
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(children: [
                    Icon(Lucide.store, size: 17, color: AppColors.primary),
                    const SizedBox(width: 8),
                    Expanded(child: sel(fShop, shopOpts, (v) => fShop = v))
                  ]),
                ),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                    child: TextField(
                        decoration: InputDecoration(
                            isDense: true,
                            prefixIcon: const Icon(Lucide.search, size: 17),
                            hintText: tr(tab == 'txns' ? 'Search transactions…' : 'Search papers and transactions…')),
                        onChanged: (v) => setState(() => q = v.trim()))),
                if (listTab) round(Lucide.slidersHorizontal, 'Filters', () => setState(() => showFilters = !showFilters), on: showFilters),
                if (AppSession.instance.access!.isAdmin)
                  round(Lucide.shieldCheck, 'Company Vault permissions', () async {
                    if (await _permsSheet(context, d)) _reload();
                  }, key: const Key('vault-perms')),
                if (d.perms.can('manage_categories'))
                  round(Lucide.folderCog, 'Categories', () async {
                    await pushSheet(context, (_) => _VaultCategories(d: d));
                    _reload();
                  }),
              ]),
              if (showFilters && listTab)
                BoxCard(children: [
                  _two(
                      sel(
                          sort,
                          [
                            ['urgent', 'Sort: Most urgent'],
                            ['expiry', 'Sort: Expiry'],
                            ['added', 'Sort: Added'],
                            ['updated', 'Sort: Updated'],
                            ['name', 'Sort: Name']
                          ],
                          (v) => sort = v),
                      sel(
                          fStatus,
                          [
                            ['', 'All statuses'],
                            ['valid', 'Valid'],
                            ['expiring', 'Expiring soon'],
                            ['expired', 'Expired'],
                            ['no_expiry', 'No expiry'],
                            ['archived', 'Archived']
                          ],
                          (v) => fStatus = v)),
                  _two(
                      sel(
                          fCat,
                          [
                            ['', 'All categories'],
                            for (final c in d.categories.where((c) => c['kind'] == null || c['kind'] == 'document'))
                              ['${c['id']}', '${c['parent_id'] != null ? '— ' : ''}${c['name']}']
                          ],
                          (v) => fCat = v),
                      sel(fShop, shopOpts, (v) => fShop = v)),
                  _two(
                      sel(
                          fWho,
                          [
                            ['', 'Anyone responsible'],
                            for (final e in d.users.entries) [e.key, e.value]
                          ],
                          (v) => fWho = v),
                      const SizedBox()),
                  _two(DateField(future: true, label: 'Expiry from', value: fExpFrom, onChanged: (v) => setState(() => fExpFrom = v)),
                      DateField(future: true, label: 'Expiry to', value: fExpTo, onChanged: (v) => setState(() => fExpTo = v))),
                  _two(
                    DateField(label: 'Added since', value: fAdded, onChanged: (v) => setState(() => fAdded = v)),
                    Padding(
                        padding: const EdgeInsets.only(top: 18),
                        child: TextButton(
                            onPressed: () => setState(() {
                                  fStatus = '';
                                  fCat = '';
                                  fShop = '';
                                  fWho = '';
                                  fExpFrom = '';
                                  fExpTo = '';
                                  fAdded = '';
                                }),
                            child: Text(tr('Clear filters')))),
                  ),
                ]),
              const SizedBox(height: 10),
              if (tab == 'attention') ...[
                if (att.isEmpty) _empty('Nothing needs attention right now.'),
                for (final a in att.where((a) => t.isEmpty || '${(a['doc'] as Map)['name']}'.toLowerCase().contains(t))) _attention(d, a),
              ] else if (tab == 'txns') ...[
                if (txns.isEmpty) _empty('No transactions yet.'),
                for (final x in txns) _txnCard(d, x),
                if (txns.isNotEmpty)
                  Padding(
                      padding: const EdgeInsets.all(6),
                      child: Text('${tr('Paid')} ${sar(sum('payment'))} · ${tr('Received')} ${sar(sum('receipt'))}',
                          textAlign: TextAlign.right, style: TextStyle(fontSize: 12, color: AppColors.muted))),
              ] else ...[
                if (docs.isEmpty) _empty(d.docs.isEmpty ? 'No documents yet. Tap Add to store your first paper.' : 'No documents match.'),
                if (docs.isNotEmpty && canPick)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(children: [
                      Expanded(child: Text('${docs.length} ${tr('documents')}', style: TextStyle(fontSize: 12, color: AppColors.muted))),
                      if (selecting)
                        TextButton(onPressed: () => setState(() => picked.addAll([for (final x in docs) '${x['id']}'])), child: Text(tr('Select all'))),
                      TextButton.icon(
                        onPressed: () => setState(() {
                          selecting = !selecting;
                          picked.clear();
                        }),
                        icon: Icon(selecting ? Lucide.check : Lucide.checkSquare, size: 15),
                        label: Text(tr(selecting ? 'Done' : 'Select')),
                      ),
                    ]),
                  ),
                for (final x in docs) _docTile(d, x),
                if (txns.isNotEmpty && (tab == 'shops' || t.isNotEmpty)) ...[
                  Padding(
                      padding: const EdgeInsets.fromLTRB(4, 10, 4, 8),
                      child: Align(alignment: Alignment.centerLeft, child: SmallCaps(t.isNotEmpty ? 'Matching transactions' : 'Transactions'))),
                  for (final x in txns) _txnCard(d, x),
                ],
              ],
            ]),
          ),
        );
      },
    );
  }

  Widget _two(Widget a, Widget b) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: a), const SizedBox(width: 8), Expanded(child: b)]));

  Widget _empty(String text) => DottedBox(
      child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 34, horizontal: 20),
          child: Center(child: Text(tr(text), textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: AppColors.muted)))));

  Widget _square(IconData icon, Color c, [double size = 40]) => Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: c.withValues(alpha: .1), borderRadius: BorderRadius.circular(16)),
      child: Icon(icon, size: size * .44, color: c));

  Widget _txnCard(VaultData d, Map<String, dynamic> x) {
    final c = x['txn_type'] == 'receipt' ? AppColors.success : AppColors.danger;
    final doc = d.docs.where((y) => y['id'] == x['document_id']).firstOrNull;
    return Panel(
      margin: const EdgeInsets.only(bottom: 8),
      onTap: () => _txnDetail(d, x),
      child: Row(children: [
        _square(Lucide.receipt, c),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${x['title']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            Text([fmtDate(x['txn_date']), if (x['shop_id'] != null) d.shopName(x['shop_id']), if (doc != null) '${doc['name']}'].join(' · '),
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
          ]),
        ),
        const SizedBox(width: 10),
        Text(sar(x['amount']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c)),
      ]),
    );
  }

  Widget _attention(VaultData d, Map<String, dynamic> a) {
    final doc = a['doc'] as Map<String, dynamic>, danger = (a['days'] as int? ?? 1) < 0, c = danger ? AppColors.danger : AppColors.warning;
    Future<void> act() async {
      final edit = d.perms.can('edit_documents', doc);
      switch (a['action']) {
        case 'renew' || 'update' when edit:
          if (await vaultRenewForm(context, doc, 'renew', d.perms.can('add_transactions'))) _reload();
        case 'pay' when d.perms.can('add_transactions'):
          if (await vaultTxnForm(context, d, docId: '${doc['id']}')) _reload();
        case 'edit' when edit:
          if (await vaultDocForm(context, d, doc: doc)) _reload();
        default:
          await _openDoc(d, doc);
      }
    }

    final label = tr(switch (a['action']) { 'renew' => 'Renew', 'update' => 'Update Document', 'pay' => 'Pay Fee', 'edit' => 'Complete', _ => 'Open' });
    return Panel(
      margin: const EdgeInsets.only(bottom: 8),
      borderColor: danger ? AppColors.danger.withValues(alpha: .4) : null,
      onTap: () => _openDoc(d, doc),
      child: Row(children: [
        _square(Lucide.triangleAlert, c),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${doc['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            Text(tr('${a['problem']}'), style: TextStyle(fontSize: 12, color: danger ? AppColors.danger : AppColors.muted)),
            Text('${tr('Responsible')}: ${d.users['${doc['responsible_user_id']}'] ?? '—'}',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
          ]),
        ),
        const SizedBox(width: 8),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 112),
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
                minimumSize: const Size(40, 34),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                foregroundColor: danger ? AppColors.danger : null,
                shape: const StadiumBorder()),
            onPressed: act,
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
          ),
        ),
      ]),
    );
  }

  Widget _docTile(VaultData d, Map<String, dynamic> x) {
    final s = docStatus(x), v = currentVersion(d, x['id']), id = '${x['id']}', on = picked.contains(id), fav = d.favorites.contains(id);
    final c = s == 'expired' || s == 'expiring' ? statusColor(s) : AppColors.muted;
    final n = daysUntil(x['expiry_date']);
    final small = TextStyle(fontSize: 12, color: AppColors.muted);
    return Panel(
      margin: const EdgeInsets.only(bottom: 9),
      padding: const EdgeInsets.fromLTRB(14, 13, 4, 13),
      borderColor: selecting && on
          ? AppColors.primary
          : s == 'expired'
              ? AppColors.danger.withValues(alpha: .5)
              : s == 'expiring'
                  ? AppColors.warning.withValues(alpha: .5)
                  : null,
      color: selecting && on ? AppColors.primary.withValues(alpha: .05) : null,
      onTap: () => selecting ? setState(() => on ? picked.remove(id) : picked.add(id)) : _openDoc(d, x),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (selecting)
          Container(
            width: 20,
            height: 20,
            margin: const EdgeInsets.only(right: 10, top: 12),
            decoration: BoxDecoration(
                color: on ? AppColors.primary : null,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(width: 2, color: on ? AppColors.primary : AppColors.muted.withValues(alpha: .4))),
            child: on ? const Icon(Lucide.check, size: 13, color: Colors.white) : null,
          ),
        _square(
            or(v?['file_path'], '').isEmpty
                ? Lucide.file
                : isPicture(v)
                    ? Lucide.image
                    : Lucide.fileText,
            c,
            44),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                  child: Text('${x['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
              if (x['is_sensitive'] == true) Padding(padding: const EdgeInsets.only(left: 5), child: Icon(Lucide.lock, size: 13, color: AppColors.muted)),
            ]),
            Text('${d.catName(x['category_id'])}${or(x['doc_number'], '').isEmpty ? '' : ' · #${x['doc_number']}'}',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: small),
            const SizedBox(height: 5),
            Wrap(spacing: 10, runSpacing: 3, children: [
              Text('📅 ${x['expiry_date'] == null ? tr('No expiry') : fmtDate(x['expiry_date'])}', style: small),
              if (n != null) Text(n < 0 ? '${-n} ${tr('days ago')}' : '$n ${tr('days left')}', style: small.copyWith(fontWeight: FontWeight.w600, color: c)),
              if (x['shop_id'] != null) Text('📍 ${d.shopName(x['shop_id'])}', style: small),
            ]),
            const SizedBox(height: 6),
            TonePill(tr(statusText(x)), statusColor(s), filled: true),
          ]),
        ),
        InkWell(
          customBorder: const CircleBorder(),
          onTap: () async {
            if (await toggleVaultFav(x['id'], fav)) _reload();
          },
          child: Padding(
              padding: const EdgeInsets.all(8),
              child:
                  Icon(fav ? Icons.star_rounded : Icons.star_border_rounded, size: 19, color: fav ? AppColors.warning : AppColors.muted.withValues(alpha: .6))),
        ),
        if (!selecting)
          PopupMenuButton<String>(
            icon: Icon(Lucide.ellipsisVertical, size: 17, color: AppColors.muted),
            onSelected: (k) => _docAction(d, x, k),
            itemBuilder: (_) {
              final p = d.perms, file = or(v?['file_path'], '').isNotEmpty;
              return [
                if (file) menuItem('open', Lucide.eye, 'Preview'),
                if (file && p.can('share', x)) menuItem('share', Lucide.share2, 'Share'),
                if (p.can('edit_documents', x)) menuItem('edit', Lucide.pencil, 'Edit'),
                if (p.can('edit_documents', x)) menuItem('renew', Lucide.refreshCw, 'Renew'),
                if (p.can('replace_attachment', x)) menuItem('replace', Lucide.upload, 'Replace'),
                if (p.can('add_transactions')) menuItem('txn', Lucide.receipt, 'Add Transaction'),
                if (p.can('delete_documents', x)) const PopupMenuDivider(),
                if (p.can('delete_documents', x) && p.can('edit_documents', x))
                  menuItem('archive', x['is_archived'] == true ? Lucide.archiveRestore : Lucide.archive, x['is_archived'] == true ? 'Unarchive' : 'Archive'),
                if (p.can('delete_documents', x)) menuItem('delete', Lucide.trash2, 'Delete', danger: true),
              ];
            },
          ),
      ]),
    );
  }

  Future<void> _docAction(VaultData d, Map<String, dynamic> x, String k) async {
    if (await vaultDocAction(context, d, x, k)) _reload();
  }

  Future<void> _toggleAction(Map a) async {
    try {
      await mustChange(db
          .from('vault_actions')
          .update(a['is_done'] == true
              ? {'is_done': false, 'done_at': null, 'done_by': null}
              : {'is_done': true, 'done_at': DateTime.now().toUtc().toIso8601String(), 'done_by': AppSession.instance.user!.id})
          .eq('id', a['id']));
      toast(a['is_done'] == true ? 'Marked as pending' : 'Marked as done');
    } catch (e) {
      toastError(e);
    }
  }

  Future<void> _openDoc(VaultData d, Map<String, dynamic> doc) async {
    await showSheet<void>(context, (_) => VaultDocDetail(data: d, doc: doc, onToggleAction: _toggleAction));
    _reload();
  }

  void _txnDetail(VaultData d, Map<String, dynamic> x) => vaultTxnDetail(context, d, x, _reload);
}

Future<bool> toggleVaultFav(dynamic id, bool fav) async {
  try {
    if (fav) {
      await db.from('vault_favorites').delete().eq('document_id', id).eq('user_id', AppSession.instance.user!.id);
    } else {
      await db.from('vault_favorites').insert({'document_id': id});
    }
    return true;
  } catch (e) {
    toastError(e);
    return false;
  }
}

/// The ⋮ actions of a paper; true when something changed.
Future<bool> vaultDocAction(BuildContext context, VaultData d, Map<String, dynamic> doc, String v) async {
  switch (v) {
    case 'open':
      await openVaultFile('${currentVersion(d, doc['id'])?['file_path']}', docId: '${doc['id']}');
      return false;
    case 'share':
      await shareVaultDocs(d, [doc]);
      return false;
    case 'edit':
      return vaultDocForm(context, d, doc: doc);
    case 'renew' || 'replace':
      return vaultRenewForm(context, doc, v, d.perms.can('add_transactions'));
    case 'action':
      return vaultActionForm(context, d, doc);
    case 'txn':
      return vaultTxnForm(context, d, docId: '${doc['id']}');
    case 'archive':
      try {
        await mustChange(db.from('vault_documents').update({'is_archived': doc['is_archived'] != true}).eq('id', doc['id']));
        toast(doc['is_archived'] == true ? 'Unarchived' : 'Archived');
        return true;
      } catch (e) {
        toastError(e);
      }
    case 'delete':
      if (!await confirm(context, 'Delete this document?', message: tr('It moves to the Recycle Bin.'), danger: true)) return false;
      try {
        await mustChange(db.from('vault_documents').update(
            {'is_deleted': true, 'deleted_at': DateTime.now().toUtc().toIso8601String(), 'deleted_by': AppSession.instance.user!.id}).eq('id', doc['id']));
        toast('Document deleted');
        return true;
      } catch (e) {
        toastError(e);
      }
  }
  return false;
}

void vaultTxnDetail(BuildContext context, VaultData d, Map<String, dynamic> x, VoidCallback reload) => showSheet<void>(
      context,
      (c) => ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), children: [
        MoneyHead('${x['title']}', toNum(x['amount']), isIn: x['txn_type'] == 'receipt', tag: tr(x['txn_type'] == 'receipt' ? 'Received' : 'Payment')),
        BoxCard(children: [
          FactList([
            ('Date', fmtDate(x['txn_date'])),
            ('Method', '${x['payment_method']}'),
            if (or(x['party'], '').isNotEmpty) ('Party', '${x['party']}'),
            if (or(x['reference'], '').isNotEmpty) ('Reference', '${x['reference']}'),
            ('Category', d.catName(x['category_id'])),
            if (x['shop_id'] != null) ('Shop', d.shopName(x['shop_id'])),
            if (x['document_id'] != null) ('Linked document', '${d.docs.where((y) => y['id'] == x['document_id']).firstOrNull?['name'] ?? '—'}'),
            if (or(x['notes'], '').isNotEmpty) ('Notes', '${x['notes']}'),
            ('Added by', d.users['${x['created_by']}'] ?? '—'),
          ]),
        ]),
        const SizedBox(height: 12),
        if (x['receipt_path'] != null)
          Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: OutlinedButton.icon(
                  onPressed: () => openVaultFile('${x['receipt_path']}'), icon: const Icon(Lucide.receipt, size: 16), label: Text(tr('Open receipt')))),
        Row(children: [
          if (d.perms.can('edit_transactions'))
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () async {
                  Navigator.pop(c);
                  if (await vaultTxnForm(context, d, txn: x)) reload();
                },
                icon: const Icon(Lucide.pencil, size: 16),
                label: Text(tr('Edit')),
              ),
            ),
          if (d.perms.can('edit_transactions') && d.perms.can('delete_transactions')) const SizedBox(width: 10),
          if (d.perms.can('delete_transactions'))
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
                onPressed: () async {
                  if (!await confirm(c, 'Delete transaction?', danger: true)) return;
                  try {
                    await Books.vault.remove(x['id']);
                    toast('Transaction deleted');
                    if (c.mounted) Navigator.pop(c);
                    reload();
                  } catch (e) {
                    toastError(e);
                  }
                },
                icon: const Icon(Lucide.trash2, size: 16),
                label: Text(tr('Delete')),
              ),
            ),
        ]),
      ]),
    );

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

  String? open;

  Future<void> _do(String k) async {
    if (await vaultDocAction(context, d, doc, k)) await _refresh();
  }

  Widget _quick(IconData icon, String label, VoidCallback onTap, {bool on = false}) => InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          width: (MediaQuery.sizeOf(context).width - 32 - 18) / 4,
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(color: AppColors.soft.withValues(alpha: .5), borderRadius: BorderRadius.circular(16)),
          child: Column(children: [
            Icon(icon, size: 17, color: on ? AppColors.warning : AppColors.foreground),
            const SizedBox(height: 4),
            Text(tr(label), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
          ]),
        ),
      );

  Widget _acc(String k, IconData icon, String title, String summary, List<Widget> children) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
          onTap: () => setState(() => open = open == k ? null : k),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(children: [
              Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.soft),
                  child: Icon(icon, size: 15, color: AppColors.muted)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr(title), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                  Text(summary, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                ]),
              ),
              Icon(open == k ? Lucide.chevronDown : Lucide.chevronRight, size: 16, color: AppColors.muted),
            ]),
          ),
        ),
        if (open == k)
          Padding(padding: const EdgeInsets.fromLTRB(14, 2, 14, 14), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children)),
        Divider(height: 1, color: AppColors.border.withValues(alpha: .6)),
      ]);

  Widget _none(String t) => Text(tr(t), style: TextStyle(fontSize: 13, color: AppColors.muted));

  Widget _link(IconData icon, String text, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Align(
          alignment: Alignment.centerLeft,
          child: InkWell(
            borderRadius: BorderRadius.circular(99),
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: .1), borderRadius: BorderRadius.circular(99)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 14, color: AppColors.primary),
                const SizedBox(width: 5),
                Text(tr(text), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.primary))
              ]),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final p = d.perms;
    final versions = d.versions.where((v) => v['document_id'] == doc['id']).toList();
    final current = currentVersion(d, doc['id']), older = versions.where((v) => v['id'] != current?['id']).toList();
    final actions = d.actions.where((a) => a['document_id'] == doc['id']).toList();
    final pending = actions.where((a) => a['is_done'] != true).toList()..sort((a, b) => or(a['due_date'], '9999').compareTo(or(b['due_date'], '9999')));
    final txns = d.txns.where((t) => t['document_id'] == doc['id']).toList();
    final fav = d.favorites.contains(doc['id']), s = docStatus(doc);
    final edit = p.can('edit_documents', doc),
        hasFile = or(current?['file_path'], '').isNotEmpty,
        mayOpen = hasFile && (p.can('view_details', doc) || p.can('download', doc));
    String who(dynamic id) => id == null ? '—' : d.users['$id'] ?? '—';
    final cat = doc['category_id'] == null ? null : d.catName(doc['category_id']), shop = doc['shop_id'] == null ? null : d.shopName(doc['shop_id']);
    final next = nextReminder(doc), tags = (doc['tags'] as List? ?? []).map((x) => '$x').toList();
    final renewed = versions.where((v) => v['kind'] == 'renewal').firstOrNull;
    final days = daysUntil(doc['expiry_date']);
    // The most pressing thing about this paper, with its button.
    ({String text, Color c, String? button, VoidCallback? onTap})? alert;
    if (doc['is_archived'] != true) {
      final due = pending.isEmpty ? null : daysUntil(pending.first['due_date']);
      if (s == 'expired' || s == 'expiring') {
        alert = (text: tr(statusText(doc)), c: statusColor(s), button: edit ? 'Renew Now' : null, onTap: () => _do('renew'));
      } else if (doc['renewal_fee_pending'] == true) {
        alert = (text: tr('Renewal fee pending'), c: AppColors.warning, button: p.can('add_transactions') ? 'Add Payment' : null, onTap: () => _do('txn'));
      } else if (due != null && due <= 7) {
        alert = (
          text:
              '${pending.first['action_type']} · ${due < 0 ? '${tr('overdue')} ${-due} ${tr('days')}' : due == 0 ? tr('due today') : '${tr('due in')} $due ${tr('days')}'}',
          c: due < 0 ? AppColors.danger : AppColors.warning,
          button: edit ? 'Mark Complete' : null,
          onTap: () async {
            await widget.onToggleAction(pending.first);
            await _refresh();
          },
        );
      }
    }
    return ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 0, 16, 20), children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.primary.withValues(alpha: .1)),
            child: Icon(Lucide.fileText, size: 20, color: AppColors.primary)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${doc['name']}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontFamily: UiPrefs.instance.displayFont, fontSize: 16, fontWeight: FontWeight.w700, height: 1.2)),
            const SizedBox(height: 2),
            Text(
                [if (cat != null) cat, if (shop != null) shop].join(' • ').isEmpty
                    ? tr('Uncategorized')
                    : [if (cat != null) cat, if (shop != null) shop].join(' • '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: AppColors.muted)),
            const SizedBox(height: 5),
            Wrap(spacing: 6, children: [
              TonePill(tr(statusText(doc)), statusColor(s), filled: true),
              if (doc['is_sensitive'] == true) TonePill(tr('Restricted'), AppColors.muted, icon: Lucide.lock),
              if (fav) const Icon(Icons.star_rounded, size: 17, color: AppColors.warning),
            ]),
          ]),
        ),
        RoundClose(onTap: () => Navigator.maybePop(context)),
      ]),
      const SizedBox(height: 12),
      InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: mayOpen ? () => _do('open') : null,
        child: Container(
          height: 170,
          clipBehavior: Clip.antiAlias,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: AppColors.soft.withValues(alpha: .5), borderRadius: BorderRadius.circular(16)),
          child: !mayOpen
              ? _none(hasFile ? 'Preview unavailable' : 'No file attached')
              : isPicture(current)
                  ? _VaultPicture('${current!['file_path']}', key: ValueKey(current['id']))
                  : Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Lucide.fileText, size: 34, color: AppColors.muted),
                      const SizedBox(height: 8),
                      Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Text(or(current?['file_name'], tr('File')),
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted))),
                      const SizedBox(height: 4),
                      Text(tr('Open'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.primary)),
                    ]),
        ),
      ),
      const SizedBox(height: 12),
      Wrap(spacing: 6, runSpacing: 6, children: [
        if (mayOpen) _quick(Lucide.eye, 'Preview', () => _do('open')),
        if (hasFile && p.can('share', doc)) _quick(Lucide.share2, 'Share', () => _do('share')),
        _quick(fav ? Icons.star_rounded : Icons.star_border_rounded, fav ? 'Unpin' : 'Favorite', () async {
          if (await toggleVaultFav(doc['id'], fav)) await _refresh();
        }, on: fav),
        if (edit) _quick(Lucide.pencil, 'Edit', () => _do('edit')),
        if (edit) _quick(Lucide.refreshCw, 'Renew', () => _do('renew')),
        if (p.can('replace_attachment', doc)) _quick(Lucide.upload, 'Replace', () => _do('replace')),
        if (p.can('add_transactions')) _quick(Lucide.receipt, 'Add Txn', () => _do('txn')),
      ]),
      if (alert != null)
        Container(
          margin: const EdgeInsets.only(top: 12),
          padding: const EdgeInsets.fromLTRB(12, 7, 7, 7),
          decoration: BoxDecoration(
              color: alert.c.withValues(alpha: .1), borderRadius: BorderRadius.circular(16), border: Border.all(color: alert.c.withValues(alpha: .35))),
          child: Row(children: [
            Icon(Lucide.bell, size: 16, color: alert.c),
            const SizedBox(width: 9),
            Expanded(
                child: Text(alert.text,
                    maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: alert.c))),
            if (alert.button != null) TextButton(onPressed: alert.onTap, child: Text(tr(alert.button!), style: const TextStyle(fontSize: 12))),
          ]),
        ),
      const SizedBox(height: 12),
      Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(24), border: Border.all(color: AppColors.border)),
        child: Material(
          type: MaterialType.transparency,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _acc('overview', Lucide.folderOpen, 'Overview',
                [doc['expiry_date'] == null ? tr('No expiry') : fmtDate(doc['expiry_date']), if (shop != null) shop, if (cat != null) cat].join(' • '), [
              FactList([
                ('Status', tr(statusText(doc))),
                if (or(doc['doc_number'], '').isNotEmpty) ('Document No.', '${doc['doc_number']}'),
                if (cat != null) ('Category', cat),
                if (shop != null) ('Shop', shop),
                if (or(doc['issued_by'], '').isNotEmpty) ('Issued By', '${doc['issued_by']}'),
                if (doc['issue_date'] != null) ('Issue Date', fmtDate(doc['issue_date'])),
                ('Expiry Date', doc['expiry_date'] == null ? tr('No expiry') : fmtDate(doc['expiry_date'])),
                if (days != null) ('Remaining', days < 0 ? '${-days} ${tr('days ago')}' : '$days ${tr('days left')}'),
                if (doc['renewal_date'] != null)
                  ('Last Renewed', '${fmtDate(doc['renewal_date'])}${toNum(renewed?['renewal_cost']) > 0 ? ' · ${sar(renewed!['renewal_cost'])}' : ''}'),
                if (doc['responsible_user_id'] != null) ('Responsible', who(doc['responsible_user_id'])),
              ]),
            ]),
            _acc(
                'rem',
                Lucide.bell,
                'Reminders & Actions',
                '${next == null ? tr('No reminders') : '${tr('Next')} ${fmtDate(next)}'} • ${pending.isEmpty ? tr('No pending action') : '${pending.length} ${tr('pending actions')}'}',
                [
                  const Align(alignment: Alignment.centerLeft, child: SmallCaps('Reminder schedule')),
                  const SizedBox(height: 6),
                  if (reminderDates(doc).isEmpty)
                    _none('No reminders configured')
                  else
                    Wrap(spacing: 6, runSpacing: 6, children: [for (final r in reminderDates(doc)) TonePill(fmtDate(r), AppColors.muted)]),
                  const SizedBox(height: 12),
                  const Align(alignment: Alignment.centerLeft, child: SmallCaps('Actions')),
                  const SizedBox(height: 4),
                  if (actions.isEmpty) _none('No actions'),
                  for (final a in actions)
                    Row(children: [
                      Expanded(
                        child: CheckLine(
                          '${a['action_type']}',
                          a['is_done'] == true,
                          edit
                              ? (_) async {
                                  await widget.onToggleAction(a);
                                  await _refresh();
                                }
                              : null,
                          sub: [
                            a['due_date'] == null ? tr('No due date') : '${tr('Due')} ${fmtDate(a['due_date'])}',
                            if (a['responsible_user_id'] != null) who(a['responsible_user_id']),
                            if (or(a['notes'], '').isNotEmpty) '${a['notes']}'
                          ].join(' · '),
                        ),
                      ),
                      if (edit)
                        InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () async {
                            if (await vaultActionForm(context, d, doc, action: a)) await _refresh();
                          },
                          child: Padding(padding: const EdgeInsets.all(9), child: Icon(Lucide.pencil, size: 14, color: AppColors.muted)),
                        ),
                    ]),
                  if (edit) _link(Lucide.plus, 'Add Action', () => _do('action')),
                ]),
            if (p.can('view_transactions'))
              _acc('txn', Lucide.receipt, 'Transactions',
                  txns.isEmpty ? tr('No linked transactions') : '${txns.length} • ${sar(txns.fold<double>(0, (a, t) => a + toNum(t['amount'])))}', [
                if (txns.isEmpty) _none('No transactions linked'),
                for (final t in txns)
                  InkWell(
                    onTap: () => vaultTxnDetail(context, d, t, _refresh),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(children: [
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('${t['title']}',
                                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                            Text([fmtDate(t['txn_date']), if (or(t['party'], '').isNotEmpty) '${t['party']}', '${t['payment_method']}'].join(' · '),
                                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                          ]),
                        ),
                        Text(sar(t['amount']),
                            style:
                                TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: t['txn_type'] == 'receipt' ? AppColors.success : AppColors.danger)),
                      ]),
                    ),
                  ),
                if (p.can('add_transactions')) _link(Lucide.plus, 'Add Transaction', () => _do('txn')),
              ]),
            _acc('notes', Lucide.tags, 'Notes & Tags',
                [if (tags.isNotEmpty) '${tags.length} ${tr('tags')}', tr(or(doc['notes'], '').isEmpty ? 'No notes' : 'Notes available')].join(' • '), [
              if (tags.isNotEmpty)
                Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Wrap(spacing: 6, runSpacing: 6, children: [for (final t in tags) TonePill(t, AppColors.primary, filled: true)])),
              if (or(doc['notes'], '').isEmpty) _none('No notes added yet.') else Text('${doc['notes']}', style: const TextStyle(fontSize: 14)),
            ]),
            _acc('ver', Lucide.history, 'Versions & Files',
                older.isEmpty ? tr(versions.isEmpty ? 'No file' : 'Original version') : '${tr('Current')} + ${older.length} ${tr('previous')}', [
              if (current != null)
                FactList([
                  ('File', or(current['file_name'], tr('No file'))),
                  ('Version', or(current['version_label'], tr('Current'))),
                  ('Uploaded', '${fmtDate(current['created_at'])} · ${who(current['created_by'])}'),
                ]),
              if (older.isEmpty) _none('No previous versions'),
              for (final v in older)
                Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(or(v['version_label'], tr('Version')), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                      Text(
                          [
                            fmtDate(v['created_at']),
                            who(v['created_by']),
                            if (v['expiry_date'] != null) 'exp ${fmtDate(v['expiry_date'])}',
                            if (toNum(v['renewal_cost']) > 0) sar(v['renewal_cost'])
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: AppColors.muted)),
                    ]),
                  ),
                  if (or(v['file_path'], '').isNotEmpty && p.can('download', doc))
                    IconButton(
                        tooltip: tr('Download'),
                        icon: const Icon(Lucide.download, size: 17),
                        onPressed: () => openVaultFile('${v['file_path']}', docId: '${doc['id']}')),
                ]),
            ]),
            _acc('access', Lucide.lock, 'Access & Security', tr(doc['is_sensitive'] == true ? 'Restricted' : 'Standard Access'), [
              FactList([
                ('Access', tr(doc['is_sensitive'] == true ? 'Restricted / Sensitive' : 'Standard')),
                if (doc['is_sensitive'] == true)
                  ('Roles', (doc['allowed_roles'] as List? ?? []).isEmpty ? tr('Admins only') : (doc['allowed_roles'] as List).join(', ')),
                if (doc['is_sensitive'] == true)
                  ('Users', (doc['allowed_users'] as List? ?? []).isEmpty ? '—' : (doc['allowed_users'] as List).map(who).join(', ')),
              ]),
              _none(doc['is_sensitive'] == true
                  ? "Admins and the uploader always have access. Download and share follow each person's Company Vault permissions."
                  : "Anyone with Company Vault access can view. Download and share follow each person's permissions."),
            ]),
            _acc('activity', Lucide.clock, 'Activity & History', '${tr('Updated')} ${fmtDate(doc['updated_at'])}', [
              FactList([
                ('Created', '${fmtDate(doc['created_at'])} · ${who(doc['created_by'])}'),
                ('Last updated', '${fmtDate(doc['updated_at'])} · ${who(doc['updated_by'])}'),
                if (renewed != null) ('Renewed', '${fmtDate(renewed['created_at'])} · ${who(renewed['created_by'])}'),
              ]),
            ]),
          ]),
        ),
      ),
      if (p.can('delete_documents', doc)) ...[
        const SizedBox(height: 14),
        Row(children: [
          if (edit) ...[
            Expanded(
                child: OutlinedButton.icon(
                    onPressed: () => _do('archive'),
                    icon: Icon(doc['is_archived'] == true ? Lucide.archiveRestore : Lucide.archive, size: 16),
                    label: Text(tr(doc['is_archived'] == true ? 'Unarchive' : 'Archive')))),
            const SizedBox(width: 12),
          ],
          Expanded(
              child: FilledButton.icon(
                  style: solidButton(AppColors.danger), onPressed: () => _do('delete'), icon: const Icon(Lucide.trash2, size: 16), label: Text(tr('Delete')))),
        ]),
      ],
    ]);
  }
}

/// Picture of a stored paper (signed link).
class _VaultPicture extends StatefulWidget {
  final String path;
  const _VaultPicture(this.path, {super.key});
  @override
  State<_VaultPicture> createState() => _VaultPictureState();
}

class _VaultPictureState extends State<_VaultPicture> {
  late final Future<String> url = db.storage.from(vaultBucket).createSignedUrl(widget.path, 3600);
  @override
  Widget build(BuildContext context) => FutureBuilder<String>(
        future: url,
        builder: (c, s) => s.hasError
            ? Text(tr('Preview unavailable'), style: TextStyle(fontSize: 13, color: AppColors.muted))
            : s.data == null
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : Image.network(s.data!, height: 170, fit: BoxFit.contain, errorBuilder: (a, b, x) => Icon(Lucide.image, color: AppColors.muted)),
      );
}

/// Labelled date box; the ✕ empties it.
Widget _dateBtn(BuildContext c, String label, String? v, void Function(String?) set) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        FormLabel(label),
        Row(children: [
          Expanded(child: DateField(future: true, label: '', value: v ?? '', onChanged: set)),
          if (v != null && v.isNotEmpty)
            InkWell(
                customBorder: const CircleBorder(),
                onTap: () => set(null),
                child: Padding(padding: const EdgeInsets.all(9), child: Icon(Lucide.x, size: 15, color: AppColors.muted))),
        ]),
      ]),
    );
