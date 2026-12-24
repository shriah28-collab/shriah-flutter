part of 'rules_extra.dart';

class _LoginSecurityTabState extends State<LoginSecurityTab> {
  Map<String, dynamic>? data;
  bool loading = true, failed = false;
  String q = '';
  String? openDev;
  Timer? _timer;

  bool get isAdmin => AppSession.instance.access?.isAdmin == true;
  bool get isSuper => AppSession.instance.access?.isSuperAdmin == true;

  @override
  void initState() {
    super.initState();
    if (isAdmin) {
      _load();
      _timer = Timer.periodic(const Duration(seconds: 60), (_) => _load());
    } else {
      loading = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await callServer('flutter-employee', 'getLoginSecurity');
      safeSet(() {
        data = Map<String, dynamic>.from(r as Map);
        failed = false;
      });
    } catch (e, st) {
      logError('login security', e, st);
      safeSet(() => failed = true);
    }
    safeSet(() => loading = false);
  }

  List<Map<String, dynamic>> get users => [for (final u in (data?['users'] as List? ?? [])) Map<String, dynamic>.from(u as Map)];

  Future<void> _passwordSheet({required bool mine, String? userId, required String title}) async {
    final cur = TextEditingController(), pw = TextEditingController(), pw2 = TextEditingController();
    var out = true, busy = false;
    await showSheet(
        context,
        (c) => StatefulBuilder(builder: (c, set) {
              Future<void> go() async {
                if (pw.text.length < 6) return toast('At least 6 characters', error: true);
                if (pw.text != pw2.text) return toast('Passwords do not match', error: true);
                set(() => busy = true);
                try {
                  if (mine) {
                    await callServer('flutter-employee', 'changeMyPassword', {'current': cur.text, 'password': pw.text});
                  } else {
                    await callServer('flutter-employee', 'adminSetPassword', {'userId': userId, 'password': pw.text});
                    if (out) {
                      try {
                        await callServer('flutter-employee', 'forceLogoutUser', {'userId': userId});
                      } catch (e, st) {
                        logError('force logout after password', e, st);
                      }
                    }
                  }
                  toast('Password saved');
                  if (c.mounted) Navigator.of(c).pop();
                  _load();
                } catch (e) {
                  toastError(e);
                }
                if (c.mounted) set(() => busy = false);
              }

              return Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.of(c).viewInsets.bottom),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(tr(title), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 12),
                  if (mine) ...[
                    TextField(
                        key: const Key('ls-current'),
                        controller: cur,
                        obscureText: true,
                        autofillHints: const [AutofillHints.password],
                        decoration: InputDecoration(hintText: tr('Current password')),
                        onChanged: (_) => set(() {})),
                    const SizedBox(height: 10),
                  ],
                  TextField(
                      key: const Key('ls-new'),
                      controller: pw,
                      obscureText: true,
                      autofillHints: const [AutofillHints.newPassword],
                      decoration: InputDecoration(hintText: tr('New password')),
                      onChanged: (_) => set(() {})),
                  const SizedBox(height: 10),
                  TextField(key: const Key('ls-new2'), controller: pw2, obscureText: true, decoration: InputDecoration(hintText: tr('Repeat new password'))),
                  if (!mine) CheckLine(tr('Sign out from all devices'), out, (v) => set(() => out = v)),
                  const SizedBox(height: 10),
                  FilledButton(
                      key: const Key('ls-save'),
                      onPressed: busy || pw.text.length < 6 || (mine && cur.text.isEmpty) ? null : go,
                      child: Text(tr('Save password'))),
                  if (!mine) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(color: const Color(0xFFFFFBEB), borderRadius: BorderRadius.circular(12)),
                      child: Text(tr('Give this password to the employee now. It cannot be read again later.'),
                          style: const TextStyle(fontSize: 12, color: AppColors.warning)),
                    ),
                  ],
                ]),
              );
            }));
  }

  Future<void> _logout(Map<String, dynamic> u) async {
    final name = '${u['full_name'] ?? u['email'] ?? ''}';
    if (!await confirm(context, 'Sign out this user?',
        message: '$name ${tr('will be signed out from all devices and must log in again.')}', ok: 'Sign out', danger: true)) {
      return;
    }
    try {
      final r = await callServer('flutter-employee', 'forceLogoutUser', {'userId': u['user_id']});
      final n = toNum((r as Map)['sessions']).toInt();
      toast('${tr('Signed out')} ($n device${n == 1 ? '' : 's'})');
      _load();
    } catch (e) {
      toastError(e);
    }
  }

  Widget _stat(String label, String value, {Color? color}) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr(label).toUpperCase(), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: .4, color: AppColors.muted)),
            Text(value, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: color)),
          ]),
        ),
      );

  /// Nobody can read a password, not even a Super Admin; a forgotten one is replaced.
  Widget _passwordView() => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          Icon(Lucide.lock, size: 14, color: AppColors.muted),
          const SizedBox(width: 8),
          Expanded(child: Text(tr('Nobody can see a password. If it is forgotten, set a new one.'), style: TextStyle(fontSize: 12, color: AppColors.muted))),
        ]),
      );

  Widget _user(Map<String, dynamic> u) {
    final id = '${u['user_id']}';
    final on = _online(u['last_active']);
    final devs = [for (final d in (u['devices'] as List? ?? [])) Map<String, dynamic>.from(d as Map)];
    final name = '${u['full_name'] ?? ''}'.isNotEmpty ? '${u['full_name']}' : '${u['email'] ?? ''}';
    final failedN = toNum(u['failed_logins']).toInt();
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Stack(clipBehavior: Clip.none, children: [
            CircleAvatar(
                radius: 20,
                backgroundColor: AppColors.primary.withValues(alpha: .15),
                child: Text(_initials(name), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.primary))),
            Positioned(
                right: -1,
                bottom: -1,
                child: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: on ? const Color(0xFF10B981) : AppColors.muted.withValues(alpha: .4),
                        border: Border.all(color: AppColors.card, width: 2)))),
          ]),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              Text(
                  '${on ? tr('Active now') : '${tr('Last activity')} ${_ago(u['last_active'])}'}${devs.isNotEmpty ? ' · ${_device(devs.first['agent'])}' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: AppColors.muted)),
            ]),
          ),
          if (u['banned'] == true)
            Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: AppColors.danger.withValues(alpha: .1), borderRadius: BorderRadius.circular(99)),
                child: Text(tr('Blocked'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.danger)))
          else
            InkWell(
              borderRadius: BorderRadius.circular(99),
              onTap: devs.isEmpty ? null : () => setState(() => openDev = openDev == id ? null : id),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: devs.isEmpty ? AppColors.soft : const Color(0x1A10B981), borderRadius: BorderRadius.circular(99)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(devs.isEmpty ? tr('offline') : '${devs.length} device${devs.length == 1 ? '' : 's'}',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: devs.isEmpty ? AppColors.muted : AppColors.success)),
                  if (devs.isNotEmpty) Icon(openDev == id ? Lucide.chevronUp : Lucide.chevronDown, size: 12, color: AppColors.success),
                ]),
              ),
            ),
        ]),
        if (openDev == id && devs.isNotEmpty) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
            child: Column(children: [
              for (final d in devs)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(children: [
                    Icon(RegExp(r'Android|iPhone|iPad', caseSensitive: false).hasMatch('${d['agent'] ?? ''}') ? Lucide.smartphone : Lucide.monitor,
                        size: 14, color: AppColors.muted),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text.rich(
                        TextSpan(children: [
                          TextSpan(text: _device(d['agent']), style: const TextStyle(fontWeight: FontWeight.w500)),
                          if ('${d['ip'] ?? ''}'.isNotEmpty) TextSpan(text: ' · ${d['ip']}', style: TextStyle(color: AppColors.muted)),
                        ]),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    Text(_ago(d['last']), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  ]),
                ),
            ]),
          ),
        ],
        const SizedBox(height: 10),
        _passwordView(),
        if (u['locked_until'] != null)
          Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('${tr('Login locked until')} ${_riyadhTime(u['locked_until'])} (${tr('3 wrong passwords')})',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.danger))),
        if (failedN > 0)
          Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('${tr('Failed password attempts')}: $failedN${u['last_failed_at'] != null ? ' (last ${_ago(u['last_failed_at'])})' : ''}',
                  style: const TextStyle(fontSize: 12, color: AppColors.warning))),
        if (isSuper) ...[
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
                child: OutlinedButton.icon(
                    onPressed: () => _passwordSheet(mine: false, userId: id, title: '${tr('New password')} — $name'),
                    icon: const Icon(Lucide.key, size: 16),
                    label: Text(tr('New password')))),
            if (toNum(u['sessions']) > 0) ...[
              const SizedBox(width: 8),
              Expanded(
                  child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
                      onPressed: () => _logout(u),
                      icon: const Icon(Lucide.logOut, size: 16),
                      label: Text(tr('Sign out')))),
            ],
          ]),
        ],
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final meId = data?['me'];
    final all = users;
    final mine = all.where((u) => u['user_id'] == meId).toList();
    final me = mine.isEmpty ? null : mine.first;
    final ql = q.trim().toLowerCase();
    final list = all.where((u) => u['user_id'] != meId && (ql.isEmpty || '${u['full_name'] ?? ''} ${u['email'] ?? ''}'.toLowerCase().contains(ql))).toList();
    final onlineCount = all.where((u) => _online(u['last_active'])).length;
    final devCount = all.fold<int>(0, (a, u) => a + toNum(u['sessions']).toInt());
    final myEmail = me?['email'] ?? AppSession.instance.user?.email ?? '';
    final myName = '${me?['full_name'] ?? ''}'.isNotEmpty ? '${me!['full_name']}' : '$myEmail';
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.all(12), children: [
        if (isAdmin)
          Row(children: [
            _stat('Accounts', '${all.length}'),
            const SizedBox(width: 8),
            _stat('Online now', '$onlineCount', color: AppColors.success),
            const SizedBox(width: 8),
            _stat('Devices', '$devCount')
          ]),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(gradient: primaryGradient(), borderRadius: BorderRadius.circular(16)),
          child: Row(children: [
            CircleAvatar(
                radius: 20,
                backgroundColor: Colors.white.withValues(alpha: .2),
                child: Text(_initials(myName.isEmpty ? 'Me' : myName), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Colors.white))),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('My account'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white)),
                Text('$myEmail${me != null ? ' · ${me['sessions']} device${toNum(me['sessions']) == 1 ? '' : 's'}' : ''}',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Colors.white70)),
              ]),
            ),
            FilledButton.icon(
              key: const Key('ls-change-mine'),
              style: FilledButton.styleFrom(
                      backgroundColor: Colors.white.withValues(alpha: .2),
                      foregroundColor: Colors.white,
                      minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 10))
                  .copyWith(backgroundBuilder: (context, states, child) => child ?? const SizedBox.shrink()),
              onPressed: () => _passwordSheet(mine: true, title: 'Change my password'),
              icon: const Icon(Lucide.key, size: 14),
              label: Text(tr('Change password'), style: const TextStyle(fontSize: 12)),
            ),
          ]),
        ),
        if (isAdmin) ...[
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
                child: TextField(
                    decoration: InputDecoration(prefixIcon: const Icon(Lucide.search), hintText: tr('Search staff name or email…')),
                    onChanged: (v) => setState(() => q = v))),
            const SizedBox(width: 8),
            IconButton.outlined(tooltip: tr('Refresh'), onPressed: _load, icon: const Icon(Lucide.refreshCw)),
          ]),
          const SizedBox(height: 10),
          if (loading) Text(tr('Loading…'), style: TextStyle(fontSize: 13, color: AppColors.muted)),
          if (failed) Text(tr('Could not load login information.'), style: const TextStyle(fontSize: 13, color: AppColors.danger)),
          for (final u in list) _user(u),
          if (!loading && list.isEmpty)
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
              child: Text(tr('No match'), textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: AppColors.muted)),
            ),
          const SizedBox(height: 8),
          Text(
              tr('Signing a user out ends their sessions on all devices. They can log in again with their password. To stop a person for good, deactivate them from Employees or Rules & Permission.'),
              style: TextStyle(fontSize: 12, color: AppColors.muted)),
        ],
      ]),
    );
  }
}
