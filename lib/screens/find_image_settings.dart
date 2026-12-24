// Settings → Find Image & AI (web components/settings/find-image-settings.tsx). Admins only; the server checks it again.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/ai.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/ai_usage.dart';
import '../ui/find_image.dart' show imageSources;
import '../ui/lucide.dart';
import '../ui/popup.dart';
import '../ui/widgets.dart';

const _keyPages = {'serper': 'https://serper.dev', 'serpapi': 'https://serpapi.com/manage-api-key', 'brave': 'https://api-dashboard.search.brave.com'};

String _state(Map p) {
  if (p['limitReached'] == true) return tr('Limit reached');
  if (p['needsKey'] != true) return tr('Free');
  if (p['hasKey'] != true) return tr('Add key');
  return p['balance'] == null ? tr('Key saved') : '${p['balance']} ${tr('searches left')}';
}

class FindImageSettingsScreen extends StatefulWidget {
  const FindImageSettingsScreen({super.key});
  @override
  State<FindImageSettingsScreen> createState() => _FindImageSettingsScreenState();
}

class _FindImageSettingsScreenState extends State<FindImageSettingsScreen> {
  List<Map<String, dynamic>>? providers;
  Map<String, dynamic> settings = {};
  Object? error;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    if (AppSession.instance.access!.isAdmin) _load();
  }

  Future<void> _load() async {
    try {
      final r = await callAi('img_config');
      safeSet(() {
        providers = [for (final p in r['providers'] as List) Map<String, dynamic>.from(p as Map)];
        settings = Map<String, dynamic>.from(r['settings'] as Map);
        error = null;
      });
    } catch (e) {
      safeSet(() => error = e);
    }
  }

  Future<void> _do(String action, Map<String, dynamic> data, {String? ok}) async {
    setState(() => busy = true);
    try {
      await callAi(action, data);
      if (ok != null) toast(ok);
    } catch (e) {
      toastError(e);
    }
    await _load();
    safeSet(() => busy = false);
  }

  Future<void> _move(int from, int to) async {
    final l = providers!;
    if (to > from) to--;
    if (to == from) return;
    setState(() => l.insert(to, l.removeAt(from)));
    await _do('img_save_order', {'order': [for (final p in l) p['provider']]});
  }

  Widget _choice(String title, String key, List<int> options, String field, {String unit = ''}) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(children: [
          Expanded(child: Text(tr(title), style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500))),
          SizedBox(
            width: 130,
            child: SelectBox(
              value: '${settings[key]}',
              options: [for (final n in {...options, toNum(settings[key]).toInt()}.toList()..sort()) ('$n', '$n${unit.isEmpty ? '' : ' ${tr(unit)}'}')],
              onChanged: (v) => _do('img_save_settings', {field: int.parse(v)}),
            ),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    if (!AppSession.instance.access!.isAdmin) return EmptyState('Only administrators can open this page.', icon: Lucide.lock);
    if (error != null && providers == null) return ErrorView(error!, onRetry: _load);
    final l = providers;
    if (l == null) return const Loading();
    return ListView(padding: const EdgeInsets.all(14), children: [
      Row(children: [
        const Expanded(child: FieldLabel('Search order')),
        IconButton(tooltip: tr('Refresh credits'), onPressed: busy ? null : () => _do('img_balances', {}, ok: 'Updated'), icon: const Icon(Lucide.refreshCw, size: 19)),
      ]),
      Panel(
        padding: EdgeInsets.zero,
        child: ReorderableListView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          onReorder: _move,
          children: [
            for (final p in l)
              ListTile(
                key: ValueKey('fi-${p['provider']}'),
                title: Text(imageSources[p['provider']] ?? '${p['provider']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text(_state(p), style: TextStyle(fontSize: 12.5, color: p['limitReached'] == true ? AppColors.danger : AppColors.muted)),
                trailing: Switch(value: p['enabled'] == true, onChanged: busy ? null : (v) => _do('img_save_provider', {'provider': p['provider'], 'enabled': v})),
                onTap: () async {
                  await pushSheet<void>(context, (_) => _Source(p));
                  await _load();
                },
              ),
          ],
        ),
      ),
      Text(tr('The first source is asked first. Hold and drag to change the order.'), style: TextStyle(fontSize: 11.5, color: AppColors.muted)),
      FieldLabel('Save credit'),
      SwitchRow(title: Text(tr('Try next source by itself')), value: settings['auto_fallback'] == true, onChanged: busy ? null : (v) => _do('img_save_settings', {'autoFallback': v})),
      _choice('Pictures per search', 'results_per_search', const [6, 8, 10, 15, 20], 'resultsPerSearch'),
      _choice('Keep results', 'cache_days', const [7, 15, 30, 60, 90], 'cacheDays', unit: 'days'),
      TextButton(
        style: TextButton.styleFrom(foregroundColor: AppColors.danger),
        onPressed: busy
            ? null
            : () async {
                if (await confirm(context, 'Clear saved results?', message: 'Pictures you attached before are kept.', ok: 'Clear')) await _do('img_clear_cache', {}, ok: 'Cleared');
              },
        child: Text(tr('Clear saved results')),
      ),
      FieldLabel('Claude usage'),
      const AiUsageCard(),
    ]);
  }
}

class _Source extends StatefulWidget {
  final Map<String, dynamic> p;
  const _Source(this.p);
  @override
  State<_Source> createState() => _SourceState();
}

class _SourceState extends State<_Source> {
  late final p = widget.p;
  late final limit = TextEditingController(text: '${p['creditLimit'] ?? ''}');
  final key = TextEditingController(), term = TextEditingController();
  bool busy = false;
  Map<String, dynamic>? result;

  @override
  void dispose() {
    for (final c in [limit, key, term]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => busy = true);
    try {
      final k = key.text.trim();
      await callAi('img_save_provider', {'provider': p['provider'], if (k.isNotEmpty) 'apiKey': k, 'creditLimit': int.tryParse(limit.text)});
      toast('Saved');
      if (mounted) Navigator.pop(context);
      return;
    } catch (e) {
      toastError(e);
    }
    safeSet(() => busy = false);
  }

  Future<void> _test() async {
    FocusScope.of(context).unfocus();
    setState(() => busy = true);
    try {
      final r = await callAi('img_test', {'provider': p['provider'], if (term.text.trim().isNotEmpty) 'query': term.text.trim()});
      safeSet(() => result = r);
    } catch (e) {
      toastError(e);
    }
    safeSet(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final needs = p['needsKey'] == true, pics = (result?['pictures'] as List? ?? const []).whereType<Map>().toList();
    return Scaffold(
      appBar: SheetBar(title: Text(imageSources[p['provider']] ?? '${p['provider']}')),
      bottomNavigationBar: needs ? FormFooter(FilledButton(onPressed: busy ? null : _save, child: Text(tr('Save')))) : null,
      body: ListView(padding: const EdgeInsets.all(16), children: [
        KV('Used this month', '${p['usedThisMonth']} ${tr('searches')}'),
        KV('Credits left', needs ? '${p['balance'] ?? '—'}' : tr('Free')),
        if ('${p['lastError'] ?? ''}'.isNotEmpty) Text('${p['lastError']}', style: const TextStyle(fontSize: 12, color: AppColors.danger)),
        if (needs) ...[
          Labeled(tr('API key'), child: TextField(controller: key, obscureText: true, autocorrect: false, enableSuggestions: false, decoration: InputDecoration(hintText: p['hasKey'] == true ? '•••• ${p['keyTail']} — ${tr('paste a new key to change it')}' : tr('Paste key')))),
          Align(alignment: AlignmentDirectional.centerStart, child: TextButton(onPressed: () => launchUrl(Uri.parse(_keyPages[p['provider']]!), mode: LaunchMode.externalApplication), child: Text(tr('Get a key')))),
          Labeled(tr('Stop after (per month)'), child: TextField(controller: limit, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly], decoration: InputDecoration(hintText: tr('No limit')))),
        ],
        Labeled(tr('Try a search'), child: Row(children: [
          Expanded(child: TextField(controller: term, decoration: InputDecoration(hintText: tr('Type a product')))),
          const SizedBox(width: 8),
          IconButton.filled(tooltip: tr('Test'), onPressed: busy || (needs && p['hasKey'] != true) ? null : _test, icon: const Icon(Lucide.search, size: 20)),
        ])),
        if (needs) Text(tr('1 test = 1 credit'), style: TextStyle(fontSize: 11.5, color: AppColors.muted)),
        if (busy) const Padding(padding: EdgeInsets.all(16), child: Loading()),
        if (!busy && result != null) ...[
          Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(pics.isEmpty ? '${tr('No pictures returned.')} ${result!['message'] ?? ''}' : '${result!['count']} ${tr('pictures')}', style: TextStyle(fontWeight: FontWeight.w600, color: pics.isEmpty ? AppColors.danger : AppColors.success))),
          GridView.count(
            crossAxisCount: 3,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            children: [for (final x in pics) Image.network('${x['thumbnail']}', fit: BoxFit.cover, errorBuilder: (_, __, ___) => Icon(Lucide.imageOff, color: AppColors.muted))],
          ),
        ],
      ]),
    );
  }
}
