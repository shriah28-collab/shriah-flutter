// AI credit card (web components/ai-usage-panel.tsx): what Claude cost today and this month. Admins only.
import 'package:flutter/material.dart';

import '../core/ai.dart';
import '../core/calc.dart' show fetchAllRows;
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../logic/ai_usage.dart';
import 'lucide.dart';
import 'popup.dart';
import 'widgets.dart';

class AiUsageCard extends StatefulWidget {
  const AiUsageCard({super.key});
  @override
  State<AiUsageCard> createState() => _AiUsageCardState();
}

class _AiUsageCardState extends State<AiUsageCard> {
  final _k = GlobalKey<AsyncBodyState>();

  Future<(Map<String, dynamic>, AiUsage, bool)> _load() async {
    final cfg = await db.from('ai_config').select().eq('id', 1).maybeSingle() ?? {};
    final month = DateTime.parse('${riyadhToday().substring(0, 7)}-01T00:00:00+03:00');
    final since = DateTime.tryParse('${cfg['credit_since'] ?? ''}');
    final from = since != null && toNum(cfg['credit_loaded_usd']) > 0 && since.isBefore(month) ? since : month;
    final log = await fetchAllRows(() => db.from('ai_usage_log').select('id,feature,cost_usd,ok,created_at').gte('created_at', from.toUtc().toIso8601String()).order('id'));
    final key = await callAi('ai_status').then((r) => r['claude'] == true);
    return (cfg, sumAiUsage(log, today: riyadhToday(), since: since), key);
  }

  Future<void> _edit(Map<String, dynamic> cfg) async {
    final loaded = TextEditingController(text: '${cfg['credit_loaded_usd'] ?? 0}'), limit = TextEditingController(text: '${cfg['monthly_limit_usd'] ?? 0}');
    var stop = cfg['hard_stop'] == true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => SheetDialog(
          title: Text(tr('Credit & limit settings')),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Labeled(tr('Credit loaded (USD) — a new amount starts the counter again'), child: TextField(controller: loaded, keyboardType: const TextInputType.numberWithOptions(decimal: true))),
            Labeled(tr('Monthly limit (USD, 0 = none)'), child: TextField(controller: limit, keyboardType: const TextInputType.numberWithOptions(decimal: true))),
            SwitchRow(title: Text(tr('Stop AI when the monthly limit is reached')), value: stop, onChanged: (v) => set(() => stop = v)),
          ]),
          actions: [OutlinedButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel'))), FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Save')))],
        ),
      ),
    );
    final usd = double.tryParse(loaded.text.trim()), max = double.tryParse(limit.text.trim());
    if (ok != true) return;
    if (usd == null || max == null || usd < 0 || max < 0) return toast('Enter a valid amount', error: true);
    try {
      final now = DateTime.now().toUtc().toIso8601String();
      await db.from('ai_config').update({'monthly_limit_usd': max, 'hard_stop': stop, 'updated_at': now, if (usd != toNum(cfg['credit_loaded_usd'])) ...{'credit_loaded_usd': usd, 'credit_since': now}}).eq('id', 1);
      toast('Saved');
      _k.currentState?.reload();
    } catch (e) {
      toastError(e);
    }
  }

  @override
  Widget build(BuildContext context) => !AppSession.instance.access!.isAdmin
      ? const SizedBox.shrink()
      : Panel(
          child: SizedBox(
            height: 330,
            child: AsyncBody<(Map<String, dynamic>, AiUsage, bool)>(
              key: _k,
              load: _load,
              builder: (context, d, _) {
                final (cfg, u, key) = d;
                final rate = toNum(cfg['usd_to_sar'] ?? 3.75), loaded = toNum(cfg['credit_loaded_usd']);
                String usd(num n) => '\$${n.toStringAsFixed(n.abs() < 1 ? 4 : 2)}';
                String both(num n) => '${usd(n)} (~${(n * rate).toStringAsFixed(2)} SAR)';
                final small = TextStyle(fontSize: 11.5, color: AppColors.muted);
                return ListView(children: [
                  if (!key) Text(tr('The Claude key is not added on the server yet. AI will not work.'), style: const TextStyle(fontSize: 12.5, color: AppColors.danger)),
                  if (loaded > 0) KV('Credit left', both(loaded - u.sinceLoad)),
                  KV('Today', both(u.today)),
                  KV('This month', both(u.month)),
                  KV('Requests this month', '${u.calls}'),
                  for (final f in u.byFeature.entries) KV('  ${f.key} ×${f.value.$1}', usd(f.value.$2)),
                  const SizedBox(height: 6),
                  Text(tr('Estimated from the words used. The real balance is in your Anthropic account.'), style: small),
                  if (AppSession.instance.access!.isSuperAdmin) TextButton.icon(onPressed: () => _edit(cfg), icon: const Icon(Lucide.settings, size: 16), label: Text(tr('Credit & limit settings'))),
                ]);
              },
            ),
          ),
        );
}
