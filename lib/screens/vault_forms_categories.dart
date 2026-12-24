part of 'vault_screen.dart';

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
        await mustChange(db.from('vault_categories').update({'is_active': false}).eq('id', c['id']));
      } else {
        await mustChange(db.from('vault_categories').delete().eq('id', c['id']));
      }
      toast(used ? 'Category is in use — archived instead' : 'Category deleted');
      await _refresh();
    } catch (e) {
      toastError(e);
    }
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final list = cats.where((c) => c['kind'] == kind).toList();
    final roots = list.where((c) => c['parent_id'] == null && c['is_active'] != false).toList();
    final ordered = [
      for (final r in list.where((c) => c['parent_id'] == null)) ...[r, ...list.where((s) => s['parent_id'] == r['id'])]
    ];
    return Scaffold(
      appBar: SheetBar(title: Text(tr('Categories'))),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        SegmentTabs(
            items: [
              ['document', 'Doc categories'],
              ['transaction', 'Txn categories']
            ],
            value: kind,
            onChanged: (s) => setState(() {
                  kind = s;
                  parent = '';
                })),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: TextField(controller: name, decoration: InputDecoration(isDense: true, hintText: tr('New category')), onSubmitted: (_) => _add())),
          const SizedBox(width: 6),
          SizedBox(
            width: 140,
            child: DropdownButtonFormField<String>(
              icon: const Icon(Lucide.chevronDown, size: 16),
              key: ValueKey('p/$kind/$parent'),
              isExpanded: true,
              initialValue: parent,
              items: [
                DropdownMenuItem(value: '', child: Text(tr('Top level'))),
                for (final r in roots) DropdownMenuItem(value: '${r['id']}', child: Text('${tr('Sub of')} ${r['name']}', overflow: TextOverflow.ellipsis))
              ],
              onChanged: (v) => setState(() => parent = v ?? ''),
            ),
          ),
          IconButton.filled(tooltip: tr('Add'), onPressed: _add, icon: const Icon(Lucide.plus)),
        ]),
        const SizedBox(height: 8),
        if (ordered.isEmpty) EmptyState('Nothing yet'),
        for (final c in ordered)
          Container(
            margin: EdgeInsets.only(bottom: 6, left: c['parent_id'] != null ? 18 : 0),
            padding: const EdgeInsets.fromLTRB(14, 3, 4, 3),
            decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
            child: Row(children: [
              Expanded(
                  child: Text('${c['name']}${c['is_active'] == false ? ' (${tr('archived')})' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: c['is_active'] == false ? AppColors.muted : null))),
              if (c['is_active'] != false)
                IconButton(tooltip: tr('Delete'), icon: const Icon(Lucide.trash2, size: 16, color: AppColors.danger), onPressed: () => _remove(c))
              else
                const SizedBox(height: 44),
            ]),
          ),
      ]),
    );
  }
}

const _vaultCaps = [
  ['view', 'View Company Vault'],
  ['add_documents', 'Add Documents'],
  ['edit_documents', 'Edit / Renew Documents'],
  ['delete_documents', 'Delete / Archive Documents'],
  ['download', 'Download Documents'],
  ['share', 'Share Documents'],
  ['view_transactions', 'View Transactions'],
  ['add_transactions', 'Add Transactions'],
  ['edit_transactions', 'Edit / Delete Transactions'],
  ['manage_categories', 'Manage Categories'],
  ['manage_folders', 'Manage Shops'],
  ['view_sensitive', 'View Sensitive Documents'],
];
const _vaultRoles = ['manager', 'accountant', 'purchaser', 'verifier', 'cashier', 'deliveryman', 'sales_delivery', 'salesman', 'staff', 'viewer'];
