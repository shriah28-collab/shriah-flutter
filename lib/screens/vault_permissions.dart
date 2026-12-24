part of 'vault_screen.dart';

Future<bool> _permsSheet(BuildContext context, VaultData d) async {
  final raw = await db.from('app_settings').select('vault_permissions').eq('id', 1).maybeSingle();
  final draft = <String, Set<String>>{
    for (final e in (((raw?['vault_permissions'] as Map?) ?? {}).entries)) '${e.key}': {...((e.value as List?) ?? []).map((x) => '$x')},
  };
  var saving = false, saved = false;
  if (!context.mounted) return false;
  await showSheet(
      context,
      (ctx) => StatefulBuilder(
          builder: (ctx, set) => DraggableScrollableSheet(
                expand: false,
                initialChildSize: .9,
                builder: (ctx, sc) => ListView(controller: sc, padding: const EdgeInsets.all(16), children: [
                  SheetTitle(tr('Company Vault permissions')),
                  const SizedBox(height: 6),
                  Text(
                      tr('Admins always have full access. Tick the roles allowed for each action. A user with several roles gets every right any of their roles has. Users also need the "Company Vault" page turned on in Rules & Permission.'),
                      style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  const SizedBox(height: 10),
                  for (final c in _vaultCaps)
                    Panel(
                      padding: const EdgeInsets.all(12),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(tr(c[1]), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                        const SizedBox(height: 8),
                        Wrap(spacing: 6, runSpacing: 6, children: [
                          for (final r in _vaultRoles)
                            ChoicePill(
                              label: Text(r.replaceAll('_', ' & '), style: const TextStyle(fontSize: 12)),
                              selected: draft[c[0]]?.contains(r) ?? false,
                              onSelected: (v) => set(() => v ? (draft[c[0]] ??= {}).add(r) : draft[c[0]]?.remove(r)),
                            ),
                        ]),
                      ]),
                    ),
                  const SizedBox(height: 10),
                  GradientButton(tr(saving ? 'Saving…' : 'Save permissions'),
                      height: 48,
                      onPressed: saving
                          ? null
                          : () async {
                              set(() => saving = true);
                              try {
                                try {
                                  await db.rpc('ensure_app_settings');
                                } catch (e, st) {
                                  logError('vault_screen:1096', e, st);
                                }
                                await mustChange(db.from('app_settings').update({
                                  'vault_permissions': {for (final e in draft.entries) e.key: e.value.toList()}
                                }).eq('id', 1));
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
