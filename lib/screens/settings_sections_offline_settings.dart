part of 'settings_sections.dart';

class OfflineSettingsScreen extends StatefulWidget {
  const OfflineSettingsScreen({super.key});
  @override
  State<OfflineSettingsScreen> createState() => _OfflineSettingsScreenState();
}

class _OfflineSettingsScreenState extends State<OfflineSettingsScreen> {
  bool? online;
  int? copyBytes;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    setState(() => online = null);
    final q = OfflineQueue.instance;
    await q.refresh();
    try {
      final r = await InternetAddress.lookup(q.base.host).timeout(const Duration(seconds: 5));
      safeSet(() => online = r.isNotEmpty);
    } catch (_) {
      safeSet(() => online = false);
    }
    try {
      final b = await q.savedCopySize() + await ImageStore.size();
      safeSet(() => copyBytes = b);
    } catch (e, st) {
      logError('settings:offline-size', e, st);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: OfflineQueue.instance,
        builder: (context, _) {
          final q = OfflineQueue.instance;
          return ListView(padding: const EdgeInsets.all(12), children: [
            Panel(
              child: Padding(
                padding: EdgeInsets.zero,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr('Offline entry is always on'), style: const TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text(
                      tr('Without internet you can keep adding Shop, Wholesale, Employee expense / My Wallet and Price Compare entries. They are saved on this phone and sent automatically when the internet returns. Tap Download for offline once a day while online so every list is available offline.'),
                      style: TextStyle(color: AppColors.muted, fontSize: 13)),
                  const SizedBox(height: 6),
                  Text(tr('Anything else (reports, settings, user and permission changes, deleting records) needs internet.'),
                      style: TextStyle(color: AppColors.muted, fontSize: 12)),
                ]),
              ),
            ),
            const OfflineDownloadCard(),
            Panel(
              child: Column(children: [
                KV('Connection', online == null ? tr('Checking…') : tr(online! ? 'Online' : 'Offline'),
                    bold: true, color: online == false ? AppColors.danger : AppColors.success),
                KV('Entries waiting to send', '${q.pending}'),
                KV('Entries rejected by the server', '${q.failed}', color: q.failed > 0 ? AppColors.danger : null),
                KV('Saved data copy on this phone', copyBytes == null ? '…' : '${(copyBytes! / 1024 / 1024).toStringAsFixed(1)} MB'),
              ]),
            ),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              OutlinedButton.icon(onPressed: _check, icon: const Icon(Lucide.refreshCw), label: Text(tr('Refresh status'))),
              OutlinedButton.icon(
                  key: const Key('offline-open-list'),
                  onPressed: () => showOfflineEntries(context),
                  icon: const Icon(Lucide.list),
                  label: Text(tr('Offline entries'))),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
                onPressed: () async {
                  if (!await confirm(context, 'Clear saved data copy?',
                      message:
                          'Removes the offline copy of lists and pages data from this device. Entries still waiting to be sent are NOT removed. The copy rebuilds while you use the app online.',
                      ok: 'Clear copy')) {
                    return;
                  }
                  await q.clearCache();
                  await ImageStore.clear();
                  toast('Offline data copy cleared');
                  _check();
                },
                icon: const Icon(Lucide.trash2),
                label: Text(tr('Clear saved data copy')),
              ),
            ]),
          ]);
        },
      );
}

/// Server-side sections (backup, delete-all, Google Sheets, image hosting) open in the web app.
class WebSectionScreen extends StatelessWidget {
  final String section, title, text;
  const WebSectionScreen({super.key, required this.section, required this.title, required this.text});
  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(16), children: [
        Icon(Lucide.externalLink, size: 48, color: AppColors.primary.withValues(alpha: .7)),
        const SizedBox(height: 10),
        Text(tr(text), textAlign: TextAlign.center),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: () => launchUrl(Uri.parse('https://shriah.shop/settings?section=$section'), mode: LaunchMode.externalApplication),
          icon: const Icon(Lucide.externalLink),
          label: Text('${tr('Open')} ${tr(title)}'),
        ),
      ]);
}
