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
        if (d.failed.isNotEmpty && (tab == 'shops' || tab == 'txns')) {
          return ListView(padding: const EdgeInsets.all(14), children: [MissingParts(d.failed, reload)]);
        }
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
          if (fCat.isNotEmpty && x['category_id'] != fCat && d.categories.where((c) => c['id'] == x['category_id']).firstOrNull?['parent_id'] != fCat) {
            return false;
          }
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
