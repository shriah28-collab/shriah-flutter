part of 'rules_screen.dart';

class _UserAccess extends StatefulWidget {
  final Map<String, dynamic> user;
  final RbaData initial;
  final void Function(Map<String, dynamic>, RbaData) onEffective;
  const _UserAccess({required this.user, required this.initial, required this.onEffective});
  @override
  State<_UserAccess> createState() => _UserAccessState();
}

class _UserAccessState extends State<_UserAccess> {
  late RbaData d = widget.initial;

  Future<void> _refresh() async {
    final n = await loadRba();
    if (mounted) setState(() => d = n);
  }

  Future<void> _edit([Map<String, dynamic>? a]) async {
    if (await _assignForm(context, d, widget.user, assign: a)) await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.user;
    final as = d.assigns.where((a) => a['user_id'] == u['id']).toList();
    final emp = d.employees.where((e) => e['user_id'] != null && e['user_id'] == u['id']).firstOrNull;
    final contact = [u['mobile'], u['username']].where((x) => '${x ?? ''}'.isNotEmpty).firstOrNull;
    return Scaffold(
      appBar: SheetBar(title: Text('${u['name']}')),
      bottomNavigationBar: FooterBar([
        OutlinedButton.icon(
          onPressed: () {
            Navigator.pop(context);
            widget.onEffective(u, d);
          },
          icon: const Icon(Lucide.eye, size: 16),
          label: FitText(tr('Preview access')),
        ),
        FilledButton.icon(
            key: const Key('rba-add-role'), onPressed: d.roles.isEmpty ? null : _edit, icon: const Icon(Lucide.plus, size: 16), label: FitText(tr('Add role'))),
      ]),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), children: [
        Text('${contact ?? tr('Access & roles')}', style: TextStyle(fontSize: 13, color: AppColors.muted)),
        const SizedBox(height: 8),
        Wrap(spacing: 5, runSpacing: 5, children: [
          if (emp != null)
            TonePill(
                tr(emp['status'] == 'inactive' ? 'Inactive employee' : 'Active employee'), emp['status'] == 'inactive' ? AppColors.muted : AppColors.primary),
          TonePill('${as.length} ${tr(as.length == 1 ? 'role' : 'roles')}', AppColors.muted, icon: Lucide.shieldCheck),
          TonePill(tr('+ Price Compare & My Wallet'), AppColors.muted),
        ]),
        const SizedBox(height: 12),
        if (emp?['status'] == 'inactive')
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(12)),
            child: Text(tr('Login blocked while Employee is inactive.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
          ),
        if (as.isEmpty)
          DottedBox(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Column(children: [
                Icon(Lucide.users, size: 24, color: AppColors.muted),
                const SizedBox(height: 8),
                Text(tr('No role yet'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                const SizedBox(height: 2),
                Text(tr('This user only has Price Compare and My Wallet. Tap “Add role” to give more.'),
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ]),
            ),
          ),
        for (final a in as) _role(a),
      ]),
    );
  }

  Widget _role(Map<String, dynamic> a) {
    final r = d.roles.where((r) => r['id'] == a['role_id']).firstOrNull;
    final on = a['status'] == 'active', scope = '${a['scope']}';
    final keys = d.keysOf(a['role_id']);
    final shopRole = keys.any((k) => isShopKey(k) || isPaperKey(k)), cashierRole = keys.any(isShopKey);
    String shop(String id) => '${d.shops.where((s) => '${s['id']}' == id).firstOrNull?['name'] ?? 'Shop'}';
    String cashier(String id) => '${d.cashiers.where((s) => '${s['id']}' == id).firstOrNull?['name'] ?? 'Cashier'}';
    final small = TextButton.styleFrom(minimumSize: const Size(40, 34), padding: const EdgeInsets.symmetric(horizontal: 10));
    return Opacity(
      opacity: on ? 1 : .75,
      child: Panel(
        padding: const EdgeInsets.fromLTRB(12, 12, 8, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            IconTile(Lucide.shieldCheck, size: 36, bg: AppColors.accent, color: AppColors.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${r?['name'] ?? 'Role'}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                if (r?['status'] == 'disabled') Text(tr('Role disabled'), style: const TextStyle(fontSize: 12, color: AppColors.danger)),
                if ('${r?['description'] ?? ''}'.isNotEmpty)
                  Text('${r!['description']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ]),
            ),
            Switch(
              value: on,
              onChanged: (v) async {
                try {
                  await mustChange(db.from('rba_user_roles').update({'status': v ? 'active' : 'disabled'}).eq('id', a['id']));
                  await _refresh();
                } catch (e) {
                  showActionError(e);
                }
              },
            ),
          ]),
          if (shopRole)
            Container(
              margin: const EdgeInsets.only(top: 10, right: 4),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: AppColors.soft.withValues(alpha: .5), borderRadius: BorderRadius.circular(12)),
              child: Wrap(spacing: 5, runSpacing: 5, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Icon(Lucide.store, size: 14, color: AppColors.muted),
                if (scope == 'all_view')
                  TonePill(tr('All shops'), AppColors.primary)
                else if (scope == 'hide')
                  TonePill(tr('No shops'), AppColors.muted)
                else if ((a['shopIds'] as List).isEmpty)
                  Text(tr('No shop chosen yet — tap “Edit shops”'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.warning))
                else
                  for (final s in (a['shopIds'] as List)) TonePill(shop('$s'), AppColors.primary),
                if (cashierRole && scope != 'hide')
                  if ((a['cashierIds'] as List).isEmpty)
                    TonePill(tr('All cashiers'), AppColors.muted)
                  else
                    for (final c in (a['cashierIds'] as List)) TonePill(cashier('$c'), AppColors.muted),
              ]),
            ),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            if (shopRole) TextButton.icon(style: small, onPressed: () => _edit(a), icon: const Icon(Lucide.pencil, size: 14), label: Text(tr('Edit shops'))),
            TextButton.icon(
              style: small.copyWith(foregroundColor: const WidgetStatePropertyAll(AppColors.danger)),
              onPressed: () async {
                if (!await confirm(context, '${tr('Remove')} ${r?['name'] ?? tr('role')}?',
                    message: "${widget.user['name']} ${tr("will lose this role's permissions.")}", ok: 'Remove')) {
                  return;
                }
                try {
                  await mustChange(db.from('rba_user_roles').delete().eq('id', a['id']));
                  toast('Role removed');
                  await _refresh();
                } catch (e) {
                  showActionError(e);
                }
              },
              icon: const Icon(Lucide.trash2, size: 14),
              label: Text(tr('Remove')),
            ),
          ]),
        ]),
      ),
    );
  }
}

Future<bool> _assignForm(BuildContext context, RbaData d, Map user, {Map<String, dynamic>? assign}) async {
  String? roleId = assign?['role_id']?.toString();
  var scope = '${assign?['scope'] ?? 'specific'}';
  final shopIds = <String>{...((assign?['shopIds'] as List?) ?? []).map((e) => '$e')};
  final cashierIds = <String>{...((assign?['cashierIds'] as List?) ?? []).map((e) => '$e')};
  final taken = {for (final a in d.assigns.where((a) => a['user_id'] == user['id'])) '${a['role_id']}'};
  var shopQ = '', cashQ = '', busy = false;
  final r = await pushSheet<bool>(
      context,
      (ctx) => StatefulBuilder(builder: (ctx, set) {
            final cashierRole = roleId != null && d.keysOf(roleId).any(isShopKey);
            final cashierOpts = scope == 'hide' || !cashierRole
                ? <Map<String, dynamic>>[]
                : d.cashiers.where((c) => scope == 'all_view' || shopIds.contains('${c['shop_id']}')).toList();
            Widget row(bool on, VoidCallback? tap, Widget child) => Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: tap,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                          color: on ? AppColors.primary.withValues(alpha: .05) : null,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: on ? AppColors.primary : AppColors.border)),
                      child: child,
                    ),
                  ),
                );
            Widget tick(String text, bool on, ValueChanged<bool> f, {String? sub}) => Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
                  child: CheckLine(text, on, f, sub: sub),
                );
            return Scaffold(
              appBar: SheetBar(title: Text(tr(assign == null ? 'Assign role' : 'Edit assignment'))),
              bottomNavigationBar: FormFooter(SaveButton(
                key: const Key('rba-assign-save'),
                onPressed: busy || roleId == null
                    ? null
                    : () async {
                        set(() => busy = true);
                        try {
                          var id = assign?['id']?.toString();
                          final all = scope == 'all_view';
                          if (id != null) {
                            await mustChange(db.from('rba_user_roles').update({'all_shops': all, 'shop_scope': scope}).eq('id', id));
                          } else {
                            id = '${(await db.from('rba_user_roles').insert({
                                      'user_id': user['id'],
                                      'role_id': roleId,
                                      'status': 'active',
                                      'all_shops': all,
                                      'shop_scope': scope,
                                      'assigned_by': AppSession.instance.user!.id
                                    }).select('id').single())['id']}';
                          }
                          final s = scope == 'specific' ? shopIds.toList() : <String>[];
                          final c = scope != 'hide' ? cashierIds.where((x) => cashierOpts.any((o) => '${o['id']}' == x)).toList() : <String>[];
                          await db.rpc('set_role_scope', params: {'_user_role': id, '_shops': s, '_cashiers': c});
                          toast('Assignment saved');
                          if (ctx.mounted) Navigator.pop(ctx, true);
                        } catch (e) {
                          showActionError(e);
                          set(() => busy = false);
                        }
                      },
                child: Text(tr(busy
                    ? 'Saving…'
                    : assign == null
                        ? 'Save Assignment'
                        : 'Save Scope')),
              )),
              body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 20), children: [
                SmallCaps('1 · Choose role'),
                const SizedBox(height: 6),
                for (final r in d.roles.where((r) => '${r['id']}' == roleId || !taken.contains('${r['id']}')))
                  row(
                    roleId == '${r['id']}',
                    assign != null ? null : () => set(() => roleId = '${r['id']}'),
                    Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${r['name']}${r['status'] == 'disabled' ? ' (${tr('disabled')})' : ''}',
                              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                          if ('${r['description'] ?? ''}'.isNotEmpty)
                            Text('${r['description']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                        ]),
                      ),
                      if (roleId == '${r['id']}') Icon(Lucide.check, size: 16, color: AppColors.primary),
                    ]),
                  ),
                const SizedBox(height: 12),
                SmallCaps('2 · Which shops?'),
                const SizedBox(height: 4),
                Text(tr('This user can use the role only in the shops you choose.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                const SizedBox(height: 6),
                for (final s in const [('specific', 'Selected shops'), ('all_view', 'All shops'), ('hide', 'No shops')])
                  row(
                    scope == s.$1,
                    () => set(() => scope = s.$1),
                    Row(children: [
                      Container(
                          width: 15,
                          height: 15,
                          decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(color: scope == s.$1 ? AppColors.primary : AppColors.muted, width: scope == s.$1 ? 5 : 1))),
                      const SizedBox(width: 10),
                      Text(tr(s.$2), style: const TextStyle(fontSize: 14)),
                    ]),
                  ),
                if (scope == 'specific') ...[
                  TextField(
                      decoration: InputDecoration(isDense: true, hintText: tr('Search Shops...')), onChanged: (v) => set(() => shopQ = v.trim().toLowerCase())),
                  const SizedBox(height: 6),
                  for (final s in d.shops.where((s) => '${s['name']}'.toLowerCase().contains(shopQ)))
                    tick('${s['name']}', shopIds.contains('${s['id']}'), (v) => set(() => v ? shopIds.add('${s['id']}') : shopIds.remove('${s['id']}'))),
                ],
                if (scope != 'hide' && cashierRole) ...[
                  const SizedBox(height: 12),
                  SmallCaps('Allowed cashiers'),
                  const SizedBox(height: 4),
                  Text(tr('None ticked = any cashier of the chosen shops.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  const SizedBox(height: 6),
                  if (cashierOpts.isEmpty)
                    Text(tr('Choose a shop to see its cashiers.'), style: TextStyle(fontSize: 12, color: AppColors.muted))
                  else ...[
                    TextField(
                        decoration: InputDecoration(isDense: true, hintText: tr('Search Cashiers...')),
                        onChanged: (v) => set(() => cashQ = v.trim().toLowerCase())),
                    const SizedBox(height: 6),
                    for (final c in cashierOpts.where((c) => '${c['name']}'.toLowerCase().contains(cashQ)))
                      tick('${c['name']}', cashierIds.contains('${c['id']}'),
                          (v) => set(() => v ? cashierIds.add('${c['id']}') : cashierIds.remove('${c['id']}')),
                          sub: '${d.shops.where((s) => s['id'] == c['shop_id']).firstOrNull?['name'] ?? ''}'),
                  ],
                ],
              ]),
            );
          }));
  return r == true;
}
