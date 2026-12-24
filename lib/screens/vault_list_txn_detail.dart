part of 'vault_screen.dart';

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
