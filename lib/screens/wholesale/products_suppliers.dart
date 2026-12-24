part of 'products_screen.dart';

class SuppliersScreen extends StatefulWidget {
  const SuppliersScreen({super.key});
  @override
  State<SuppliersScreen> createState() => _SuppliersScreenState();
}

class _SuppliersScreenState extends State<SuppliersScreen> {
  final _k = GlobalKey<AsyncBodyState>();
  String type = 'supplier', q = '';

  Future<void> _form([_Row? p]) async {
    if (await showDialog<bool>(context: context, builder: (_) => _PartyForm(p)) == true) _k.currentState?.reload();
  }

  Future<void> _delete(_Row p) async {
    if (!await confirm(context, 'Move party to Recycle Bin?',
        message: 'Linked ledger history is preserved. You can restore this party anytime from the Recycle Bin.',
        ok: 'Move to Bin',
        tone: ConfirmTone.warning,
        icon: Lucide.archiveRestore)) {
      return;
    }
    try {
      await softDelete('parties', '${p['id']}');
      toast('Moved to Recycle Bin');
      _k.currentState?.reload();
    } catch (e) {
      showActionError(e);
    }
  }

  Widget _row(int i, _Row p) {
    final muted = TextStyle(fontSize: 12, color: AppColors.muted);
    final t = _partyTypes[p['party_type']] ?? ('${p['party_type']}', null);
    Widget fact(IconData ic, dynamic v) => Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(ic, size: 12, color: AppColors.muted),
          const SizedBox(width: 4),
          Flexible(child: Text('$v', maxLines: 1, overflow: TextOverflow.ellipsis, style: muted))
        ]);
    return Padding(
      key: Key('party-row-$i'),
      padding: const EdgeInsets.fromLTRB(12, 11, 2, 11),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Flexible(
                  child: Text('${p['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500))),
              const SizedBox(width: 8),
              TonePill(tr(t.$1), t.$2 ?? AppColors.primary, filled: true)
            ]),
            if ('${p['phone'] ?? ''}${p['address'] ?? ''}'.isNotEmpty)
              Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Wrap(spacing: 12, runSpacing: 2, children: [
                    if ('${p['phone'] ?? ''}'.isNotEmpty) fact(Lucide.phone, p['phone']),
                    if ('${p['address'] ?? ''}'.isNotEmpty) fact(Lucide.mapPin, p['address'])
                  ])),
            Wrap(spacing: 12, children: [
              for (final x in [('opening_due', 'Opening Due', _amber), ('opening_advance', 'Advance', _green), ('opening_payable', 'Payable', _rose)])
                if (toNum(p[x.$1]) > 0)
                  Padding(padding: const EdgeInsets.only(top: 3), child: Text('${tr(x.$2)} ${sar(p[x.$1])}', style: TextStyle(fontSize: 12, color: x.$3))),
            ]),
          ]),
        ),
        IconButton(
            tooltip: tr('Edit'), visualDensity: VisualDensity.compact, icon: Icon(Lucide.pencil, size: 16, color: AppColors.muted), onPressed: () => _form(p)),
        if (AppSession.instance.access!.isAdmin)
          IconButton(
              tooltip: tr('Delete'),
              visualDensity: VisualDensity.compact,
              icon: Icon(Lucide.trash2, size: 16, color: AppColors.muted),
              onPressed: () => _delete(p)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => AsyncBody<List<_Row>>(
        key: _k,
        load: () async => rows(await db.from('parties').select().eq('is_deleted', false).order('name')),
        builder: (context, all, reload) {
          final list = all.where((p) => (type == 'all' || p['party_type'] == type) && '${p['name']} ${p['phone'] ?? ''}'.toLowerCase().contains(q)).toList();
          return ListView(padding: const EdgeInsets.fromLTRB(14, 10, 14, 90), children: [
            Panel(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Icon(Lucide.users, size: 16, color: AppColors.primary),
                  const SizedBox(width: 8),
                  Expanded(child: Text(tr('Parties'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
                  FilledButton.icon(
                      key: const Key('party-add'),
                      style: FilledButton.styleFrom(minimumSize: const Size(0, 38)),
                      onPressed: _form,
                      icon: const Icon(Lucide.plus, size: 16),
                      label: Text(tr('Add party'))),
                ]),
                const SizedBox(height: 14),
                TextField(
                    decoration: InputDecoration(prefixIcon: const Icon(Lucide.search, size: 16), hintText: tr('Search by name or phone…')),
                    onChanged: (v) => setState(() => q = v.trim().toLowerCase())),
                const SizedBox(height: 8),
                SelectBox(
                    value: type,
                    options: [('all', 'All types'), for (final e in _partyTypes.entries) (e.key, e.value.$1)],
                    onChanged: (v) => setState(() => type = v)),
                const SizedBox(height: 12),
                if (list.isEmpty)
                  Padding(
                      padding: const EdgeInsets.symmetric(vertical: 28),
                      child: Text(tr('No parties yet.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: AppColors.muted)))
                else
                  Container(
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
                    child: Column(children: [
                      for (final (i, p) in list.indexed) ...[if (i > 0) Divider(height: 1, color: AppColors.border), _row(i, p)]
                    ]),
                  ),
              ]),
            ),
          ]);
        },
      );
}

class _PartyForm extends StatefulWidget {
  final _Row? old;
  const _PartyForm(this.old);
  @override
  State<_PartyForm> createState() => _PartyFormState();
}

class _PartyFormState extends State<_PartyForm> {
  late final c = {
    for (final f in const ['name', 'phone', 'address', 'opening_due', 'opening_advance', 'opening_payable', 'opening_notes'])
      f: TextEditingController(text: '${widget.old?[f] ?? (const ['opening_due', 'opening_advance', 'opening_payable'].contains(f) ? '0' : '')}'),
  };
  late String type = '${widget.old?['party_type'] ?? 'supplier'}';
  bool busy = false;

  @override
  void dispose() {
    for (final x in c.values) {
      x.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    String? t(String f) => c[f]!.text.trim().isEmpty ? null : c[f]!.text.trim();
    double n(String f) => needNum(c[f]!.text, tr('Amount'));
    if (t('name') == null) return toast('Name required', error: true);
    final Map<String, dynamic> payload;
    try {
      payload = {
        'name': t('name'),
        'party_type': type,
        'phone': t('phone'),
        'address': t('address'),
        'opening_due': n('opening_due'),
        'opening_advance': n('opening_advance'),
        'opening_payable': n('opening_payable'),
        'opening_notes': t('opening_notes'),
      };
    } on InputError catch (err) {
      return toastError(err);
    }
    setState(() => busy = true);
    try {
      if (widget.old == null) {
        await db.from('parties').insert({...payload, 'created_by': AppSession.instance.user!.id});
      } else {
        await mustChange(db.from('parties').update(payload).eq('id', widget.old!['id']));
      }
      toast(widget.old == null ? 'Added' : 'Updated');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      showActionError(e);
      safeSet(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget f(String label, String k, {Key? key, String? hint, bool number = false, int lines = 1}) => Labeled(
          tr(label),
          child: TextField(
            key: key,
            controller: c[k],
            minLines: lines,
            maxLines: lines == 1 ? 1 : 4,
            keyboardType: number
                ? const TextInputType.numberWithOptions(decimal: true)
                : k == 'phone'
                    ? TextInputType.phone
                    : null,
            inputFormatters: number ? numInput : null,
            decoration: InputDecoration(hintText: hint),
          ),
        );
    return SheetDialog(
      title: Text(tr(widget.old == null ? 'New party' : 'Edit party')),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          f('Name', 'name', key: const Key('party-name'), hint: 'e.g. Bata Quraish'),
          Labeled(tr('Type'),
              child: SelectBox(value: type, options: [for (final e in _partyTypes.entries) (e.key, e.value.$1)], onChanged: (v) => setState(() => type = v))),
          f('Phone', 'phone', hint: '+966…'),
          f('Address', 'address'),
          BoxCard(title: 'Opening balance', soft: true, children: [
            f('Opening Due', 'opening_due', number: true),
            f('Opening Advance', 'opening_advance', number: true),
            f('Opening Payable', 'opening_payable', number: true),
            f('Opening Notes', 'opening_notes', lines: 2)
          ]),
        ]),
      ),
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('Cancel'))),
        FilledButton(key: const Key('party-save'), onPressed: busy ? null : _save, child: Text(tr(busy ? 'Saving…' : 'Save')))
      ],
    );
  }
}
