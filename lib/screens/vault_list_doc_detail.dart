part of 'vault_screen.dart';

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
