part of 'rules_extra.dart';

class EntryRulesTab extends StatefulWidget {
  const EntryRulesTab({super.key});
  @override
  State<EntryRulesTab> createState() => _EntryRulesTabState();
}

class _EntryRulesTabState extends State<EntryRulesTab> {
  String tab = 'shop', scope = 'default';
  List<Map<String, dynamic>> users = [], ruleRows = [], cats = [], pending = [];
  Map<String, dynamic> rules = {};
  bool loading = true, saving = false;
  int formKey = 0;

  String get mod => _erTabs.firstWhere((t) => t[0] == tab)[2];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait<dynamic>([
        db.rpc('er_page_users', params: {'_page': tab}),
        db.from('entry_rules').select('user_id,rules'),
        db.from('vault_categories').select('id,name,kind').eq('is_active', true).order('sort_order'),
        db.from('entry_approvals').select('*').eq('status', 'pending').order('created_at', ascending: false),
        profileNames(),
      ]);
      users = rows(r[0]);
      ruleRows = rows(r[1]);
      cats = rows(r[2]);
      final names = r[4] as Map<String, String>;
      pending = [
        for (final a in rows(r[3])) {...a, 'who': names['${a['requested_by']}'] ?? '${a['requested_by']}'.substring(0, 8)}
      ];
      _merge();
    } catch (e) {
      toastError(e);
    }
    safeSet(() => loading = false);
  }

  void _merge() {
    Map<String, dynamic> of(String? uid) => ((ruleRows.where((x) => x['user_id'] == uid).firstOrNull?['rules'] as Map?) ?? {}).cast<String, dynamic>();
    final def = of(null), own = scope == 'default' ? <String, dynamic>{} : of(scope);
    rules = {...EntryRules.shopDefaults, ...def, ...own};
    rules['types'] = {...(EntryRules.shopDefaults['types'] as Map), ...((def['types'] as Map?) ?? {}), ...((own['types'] as Map?) ?? {})};
    rules['modules'] = {
      for (final m in EntryRules.moduleDefaults.keys)
        m: {...EntryRules.moduleDefaults[m]!, ...(((def['modules'] as Map?)?[m] as Map?) ?? {}), ...(((own['modules'] as Map?)?[m] as Map?) ?? {})},
    };
    formKey++;
  }

  Map<String, dynamic> get m => mod.isEmpty ? <String, dynamic>{} : Map<String, dynamic>.from(((rules['modules'] as Map?)?[mod] as Map?) ?? {});
  void setMod(Map<String, dynamic> p) => setState(() => (rules['modules'] as Map)[mod] = {...m, ...p});
  void setModKey(String k, dynamic v) => (rules['modules'] as Map)[mod] = {...m, k: v};
  void set(String k, dynamic v) => setState(() => rules[k] = v);

  Future<void> _save() async {
    setState(() => saving = true);
    try {
      final patch = mod.isNotEmpty
          ? {
              'modules': {mod: m}
            }
          : {for (final k in EntryRules.shopDefaults.keys) k: rules[k]};
      await db.rpc('er_save_rules', params: {'_user': scope == 'default' ? null : scope, '_patch': patch});
      toast('Saved');
      if (mounted) UnsavedGuard.saved(context);
      ruleRows = rows(await db.from('entry_rules').select('user_id,rules'));
    } catch (e) {
      toastError(e);
    }
    safeSet(() => saving = false);
  }

  Future<void> _resetUser() async {
    try {
      await db.from('entry_rules').delete().eq('user_id', scope);
      toast('This user now follows the default rules');
      ruleRows = rows(await db.from('entry_rules').select('user_id,rules'));
      safeSet(_merge);
    } catch (e) {
      toastError(e);
    }
  }

  Future<void> _decide(String id, bool ok) async {
    try {
      await db.rpc('er_decide_approval', params: {'_id': id, '_approve': ok, '_hours': 24});
      toast(ok ? 'Approved for 24 hours (one use)' : 'Rejected');
      pending.removeWhere((a) => a['id'] == id);
      safeSet(() {});
    } catch (e) {
      toastError(e);
    }
  }

  Widget _sw(String label, bool v, ValueChanged<bool> on, {String? detail}) => SwitchRow(
        title: Text(tr(label)),
        subtitle: detail == null ? null : Text(tr(detail), style: const TextStyle(fontSize: 12)),
        value: v,
        onChanged: on,
      );

  Widget _num(String label, dynamic v, ValueChanged<num?> on, {String? hint, String? suffix}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Labeled(tr(label),
            child: TextFormField(
              key: ValueKey('$formKey/$tab/$label'),
              initialValue: v == null ? '' : num2(v).replaceAll(',', ''),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: numInput,
              decoration: InputDecoration(helperText: hint == null ? null : tr(hint), hintText: tr('No limit'), suffixText: suffix == null ? null : tr(suffix)),
              onChanged: (s) => on(s.trim().isEmpty ? null : (num.tryParse(s) ?? 0).clamp(0, 1e12)),
            )),
      );

  Widget _sec(String t, List<Widget> c) => Panel(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr(t).toUpperCase(), style: TextStyle(fontSize: 12, letterSpacing: .5, color: AppColors.muted, fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        ...c
      ]));

  @override
  Widget build(BuildContext context) {
    if (loading) return const Loading();
    final hasOverride = scope != 'default' && ruleRows.any((r) => r['user_id'] == scope);
    final types = (rules['types'] as Map);
    final picked = ((m['visible_categories'] as List?) ?? const []).map((e) => '$e').toList();
    return Scaffold(
      bottomNavigationBar: FooterBar([
        FilledButton(
            onPressed: saving ? null : _save,
            child: Text(tr(saving
                ? 'Saving…'
                : scope == 'default'
                    ? 'Save default rules'
                    : 'Save rules for this user'))),
        if (hasOverride) OutlinedButton(onPressed: _resetUser, child: Text(tr('Use default'))),
      ]),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Text(tr('Limits for staff. Admins are never limited. Empty number = no limit.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
        if (pending.isNotEmpty)
          Panel(
              color: AppColors.warning.withValues(alpha: .06),
              padding: const EdgeInsets.all(10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${tr('Waiting for your approval')} (${pending.length})', style: const TextStyle(fontWeight: FontWeight.w700)),
                for (final a in pending)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(
                              '${a['who']} · ${a['action']} ${a['entry_type'] == 'suppliers' ? 'supplier' : '${a['entry_type'] ?? ''}'.replaceAll('_', ' ')}${a['amount'] != null ? ' · ${sar(a['amount'])}' : ''}',
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                          if ('${a['reason'] ?? ''}'.isNotEmpty) Text('${a['reason']}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                        ]),
                      ),
                      IconButton(
                          tooltip: tr('Allow'), color: AppColors.success, icon: const Icon(Lucide.circleCheck), onPressed: () => _decide('${a['id']}', true)),
                      IconButton(tooltip: tr('Deny'), color: AppColors.danger, icon: const Icon(Lucide.circleX), onPressed: () => _decide('${a['id']}', false)),
                    ]),
                  ),
              ])),
        const SizedBox(height: 8),
        Labeled(tr('Page'),
            child: DropdownButtonFormField<String>(
              icon: const Icon(Lucide.chevronDown, size: 16),
              isExpanded: true,
              initialValue: tab,
              decoration: InputDecoration(),
              items: [for (final t in _erTabs) DropdownMenuItem(value: t[0], child: Text(tr(t[1])))],
              onChanged: (v) async {
                setState(() {
                  tab = v ?? 'shop';
                  scope = 'default';
                  loading = true;
                });
                await _load();
              },
            )),
        const SizedBox(height: 8),
        Labeled(tr('Rules for'),
            child: DropdownButtonFormField<String>(
              icon: const Icon(Lucide.chevronDown, size: 16),
              key: ValueKey('scope/$tab'),
              isExpanded: true,
              initialValue: scope,
              decoration: InputDecoration(),
              items: [
                DropdownMenuItem(value: 'default', child: Text(tr('Everyone (default)'))),
                for (final u in users)
                  DropdownMenuItem(
                      value: '${u['id']}',
                      child:
                          Text('${u['full_name'] ?? u['email']}${ruleRows.any((r) => r['user_id'] == u['id']) ? ' ★' : ''}', overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => setState(() {
                scope = v ?? 'default';
                _merge();
              }),
            )),
        if (scope != 'default')
          Text(tr(hasOverride ? 'This user has their own rules (★).' : 'This user follows the default rules. Saving creates their own.'),
              style: TextStyle(fontSize: 12, color: AppColors.muted)),
        const SizedBox(height: 8),
        if (tab == 'shop') ...[
          _sec('Entry types allowed', [
            for (final t in const [
              ['sale', 'Sale'],
              ['purchase', 'Purchase'],
              ['expense', 'Expense'],
              ['withdraw', 'Withdraw']
            ])
              _sw(t[1], types[t[0]] != false, (v) => setState(() => types[t[0]] = v)),
          ]),
          _sec('Edit & delete', [
            _num('Can edit entries up to', rules['edit_days'], (v) => rules['edit_days'] = v, hint: "0 = only today's entries", suffix: 'days old'),
            _num('Can delete entries up to', rules['delete_days'], (v) => rules['delete_days'] = v, hint: "0 = only today's entries", suffix: 'days old'),
            _sw('Own entries only', rules['own_only'] == true, (v) => set('own_only', v), detail: 'Staff can change only entries they added'),
            _sw('Reason required to delete', rules['delete_reason'] == true, (v) => set('delete_reason', v)),
            _sw('Lock a date after daily closing', rules['lock_after_closing'] == true, (v) => set('lock_after_closing', v),
                detail: 'No add / edit / delete on a closed date'),
          ]),
          _sec('Limits', [
            _num('Max amount per entry', rules['max_amount'], (v) => rules['max_amount'] = v,
                hint: 'Above this, staff must ask for admin approval', suffix: 'SAR'),
            Row(children: [
              Expanded(child: _time('Work hours from (Saudi time)', 'work_from')),
              const SizedBox(width: 8),
              Expanded(child: _time('to', 'work_to')),
            ]),
            Text(tr('Entries are blocked outside these hours. Leave empty for any time.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
          ]),
          _sec('What staff can see', [
            _sw('Cash balance', rules['view_cash'] != false, (v) => set('view_cash', v)),
            _sw('Reports', rules['can_view_reports'] != false, (v) => set('can_view_reports', v)),
            _sw('Export / download', rules['can_export'] != false, (v) => set('can_export', v), detail: 'PDF, Excel and share on the Shop page'),
            _num('Show only the last', rules['view_days'], (v) => rules['view_days'] = v, hint: 'Older entries are hidden from the shop page', suffix: 'days'),
          ]),
          _sec('App security', [
            _num('Auto sign-out after being idle', rules['idle_logout_min'], (v) => rules['idle_logout_min'] = v, suffix: 'minutes'),
            _sw('Ask for a PIN when the app opens', rules['require_pin'] == true, (v) => set('require_pin', v),
                detail: 'Each staff member sets their own PIN on their phone'),
          ]),
        ],
        if (tab == 'price-compare')
          _sec('What they can do', [
            _sw('Can add', m['can_add'] != false, (v) => setMod({'can_add': v}), detail: 'Products and price records. Off hides the Add buttons'),
            _sw('Can edit', m['can_edit'] != false, (v) => setMod({'can_edit': v}), detail: 'Off hides the Edit buttons'),
            _sw('Can delete', m['can_delete'] != false, (v) => setMod({'can_delete': v}), detail: 'Off hides the Delete buttons'),
            if (m['can_edit'] != false)
              _sw('Admin approval needed to edit', m['edit_needs_approval'] == true, (v) => setMod({'edit_needs_approval': v}),
                  detail: 'Products and price records. Not changed until you approve'),
            if (m['can_delete'] != false) ...[
              _sw('Admin approval needed to delete', m['delete_needs_approval'] == true, (v) => setMod({'delete_needs_approval': v}),
                  detail: 'Products and price records. Not deleted until you approve'),
              _sw('Reason required to delete', m['delete_reason'] == true, (v) => setMod({'delete_reason': v})),
            ],
          ]),
        if (tab == 'purchase-tax') ...[
          _sec('Edit & delete', [
            _num('Can edit entries up to', m['edit_days'], (v) => setModKey('edit_days', v),
                hint: "0 = only today's entries. Older ones need admin approval", suffix: 'days old'),
            _num('Can delete entries up to', m['delete_days'], (v) => setModKey('delete_days', v),
                hint: "0 = only today's entries. Older ones need admin approval", suffix: 'days old'),
            _num('Max amount per entry', m['max_amount'], (v) => setModKey('max_amount', v),
                hint: 'Above this, staff must ask for admin approval', suffix: 'SAR'),
          ]),
          _sec('Reports & export', [
            _sw('Cash Received entry', m['can_cash_in'] != false, (v) => setMod({'can_cash_in': v}),
                detail: 'Off = Purchase entries only. No cash needed in hand, and Cash Received / Cash Remaining are hidden in the summary'),
            _sw('Their entries need verification', m['needs_verify'] != false, (v) => setMod({'needs_verify': v}),
                detail: 'Off = their entries count as verified straight away, and they can still edit or delete their own'),
            _sw('Tax Ledger (report) tab', m['can_report'] == true, (v) => setMod({'can_report': v})),
            _sw('Export', m['can_export'] == true, (v) => setMod({'can_export': v}), detail: 'Supplier list download'),
          ]),
          _sec('Suppliers tab', [
            _sw('Can see the Suppliers tab', m['sup_view'] == true, (v) => setMod({'sup_view': v})),
            if (m['sup_view'] == true) ...[
              _sw('Add supplier', m['sup_add'] == true, (v) => setMod({'sup_add': v})),
              _sw('Edit supplier', m['sup_edit'] == true, (v) => setMod({'sup_edit': v})),
              _sw('Delete (deactivate) supplier', m['sup_delete'] == true, (v) => setMod({'sup_delete': v})),
              if (m['sup_add'] == true || m['sup_edit'] == true || m['sup_delete'] == true)
                _sw('Admin review needed', m['sup_needs_approval'] == true, (v) => setMod({'sup_needs_approval': v}),
                    detail: 'Add / edit saves at once, but entries cannot be added to that supplier until you approve it on the Review page'),
            ],
          ]),
        ],
        if (tab == 'company-vault') ...[
          _sec('Which shops they can see', [
            DropdownButtonFormField<String>(
              icon: const Icon(Lucide.chevronDown, size: 16),
              key: ValueKey('vs/$formKey/$scope'),
              isExpanded: true,
              initialValue: m['shop_scope'] == 'own' ? 'own' : 'all',
              items: [DropdownMenuItem(value: 'all', child: Text(tr('All shops'))), DropdownMenuItem(value: 'own', child: Text(tr('Only their own shop')))],
              onChanged: (v) => setMod({'shop_scope': v ?? 'all'}),
            ),
            Text(tr('"Own shop" hides other shops\' papers and also stops adding, editing or deleting them. Papers with no shop are hidden too.'),
                style: TextStyle(fontSize: 12, color: AppColors.muted)),
          ]),
          _sec('What they can do', [
            _sw('Add', m['can_add'] != false, (v) => setMod({'can_add': v})),
            _sw('Edit', m['can_edit'] != false, (v) => setMod({'can_edit': v})),
            _sw('Delete', m['can_delete'] != false, (v) => setMod({'can_delete': v})),
          ]),
          _sec('Delete', [
            _sw('Reason required to delete a document', m['delete_reason'] == true, (v) => setMod({'delete_reason': v})),
            _sw('Admin approval needed to delete', m['delete_needs_approval'] == true, (v) => setMod({'delete_needs_approval': v})),
          ]),
          _sec('Document types they can see', [
            Text(tr('Leave all unticked to show every type.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
            for (final c in cats)
              CheckLine('${c['name']}', picked.contains('${c['id']}'), (v) {
                final next = v ? [...picked, '${c['id']}'] : picked.where((x) => x != '${c['id']}').toList();
                setMod({'visible_categories': next.isEmpty ? null : next});
              }),
            if (cats.isEmpty) Text(tr('No document types yet.')),
          ]),
        ],
        const SizedBox(height: 80),
      ]),
    );
  }

  Widget _time(String label, String key) => OutlinedButton(
        onPressed: () async {
          final cur = '${rules[key] ?? ''}';
          final init =
              cur.contains(':') ? TimeOfDay(hour: int.parse(cur.split(':')[0]), minute: int.parse(cur.split(':')[1])) : const TimeOfDay(hour: 8, minute: 0);
          final t = await showTimePicker(context: context, initialTime: init);
          if (t != null) set(key, '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}');
        },
        onLongPress: () => set(key, null),
        child: Text('${tr(label)}: ${rules[key] ?? '—'}', overflow: TextOverflow.ellipsis),
      );
}

// ---------------- Login & Security (port of web components/settings/login-security-settings.tsx) ----------------
class LoginSecurityTab extends StatefulWidget {
  const LoginSecurityTab({super.key});
  @override
  State<LoginSecurityTab> createState() => _LoginSecurityTabState();
}

String _ago(dynamic v) {
  final t = DateTime.tryParse('${v ?? ''}');
  if (v == null) return 'never';
  if (t == null) return '—';
  final m = (DateTime.now().difference(t).inSeconds / 60).round();
  if (m < 2) return 'just now';
  if (m < 60) return '$m min ago';
  final h = (m / 60).round();
  if (h < 24) return '$h h ago';
  final d = (h / 24).round();
  if (d < 7) return '$d day${d == 1 ? '' : 's'} ago';
  return plain(fmtDate(v)).split(' ').take(2).join(' ');
}

bool _online(dynamic v) {
  final t = DateTime.tryParse('${v ?? ''}');
  return t != null && DateTime.now().difference(t).inMinutes < 10;
}

String _device(dynamic ua) {
  final s = '${ua ?? ''}';
  if (s.isEmpty) return 'Unknown device';
  bool has(String p) => RegExp(p, caseSensitive: false).hasMatch(s);
  final os = has('Android')
      ? 'Android'
      : has(r'iPhone|iPad|iOS')
          ? 'iPhone'
          : has('Windows')
              ? 'Windows'
              : has('Mac OS')
                  ? 'Mac'
                  : has('Linux')
                      ? 'Linux'
                      : 'Unknown';
  final app = has(r'; wv\)|Capacitor|Dart/')
      ? 'ShRiAh app'
      : RegExp(r'Edg/').hasMatch(s)
          ? 'Edge'
          : RegExp(r'Chrome/').hasMatch(s)
              ? 'Chrome'
              : RegExp(r'Firefox/').hasMatch(s)
                  ? 'Firefox'
                  : RegExp(r'Safari/').hasMatch(s)
                      ? 'Safari'
                      : 'Browser';
  return '$app · $os';
}

String _initials(String s) {
  final w = s.trim().split(RegExp(r'[\s@._]+')).where((x) => x.isNotEmpty).take(2).map((x) => x[0].toUpperCase()).join();
  return w.isEmpty ? '?' : w;
}

String _riyadhTime(dynamic v) {
  final t = DateTime.tryParse('${v ?? ''}')?.toUtc().add(const Duration(hours: 3));
  if (t == null) return '';
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '$h:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'AM' : 'PM'}';
}
