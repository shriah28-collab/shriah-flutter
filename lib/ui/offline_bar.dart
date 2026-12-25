// Port of src/components/offline-manager.tsx: the status pill and the list of entries saved on the phone.

import 'package:flutter/material.dart';

import 'lucide.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/log.dart';
import '../core/offline.dart';
import '../core/offline_query.dart';
import '../core/session.dart';
import '../core/theme.dart';
import 'widgets.dart';

/// Small pill above the bottom bar: "Offline", "3 waiting to send", "1 rejected". Hidden when all is sent.
class OfflinePill extends StatelessWidget {
  const OfflinePill({super.key});

  @override
  Widget build(BuildContext context) => Positioned(
        left: 0,
        right: 0,
        bottom: 92,
        child: SafeArea(
          top: false,
          child: Center(
            child: ListenableBuilder(
              listenable: OfflineQueue.instance,
              builder: (context, _) {
                final q = OfflineQueue.instance;
                if (!q.offline && !q.usedSavedCopy && q.pending == 0 && q.failed == 0) return const SizedBox.shrink();
                return Material(
                  key: const Key('offline-pill'),
                  color: Colors.white,
                  elevation: 6,
                  shape: StadiumBorder(side: BorderSide(color: AppColors.border)),
                  child: InkWell(
                    customBorder: const StadiumBorder(),
                    onTap: () => showOfflineEntries(context),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        if (q.offline)
                          const Icon(Lucide.cloudOff, size: 16, color: AppColors.warning)
                        else if (q.flushing)
                          SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary))
                        else
                          Icon(Lucide.refreshCw, size: 16, color: AppColors.primary),
                        const SizedBox(width: 6),
                        if (q.offline || (q.pending == 0 && q.failed == 0))
                          Text(tr(q.offline ? 'Offline' : 'Saved copy'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                        if ((q.offline || q.usedSavedCopy) && q.lastSync != null)
                          Text(' · ${tr('Updated')} ${_ago(q.lastSync!)}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                        if (q.pending > 0) _chip('${q.pending} ${tr('waiting to send')}', AppColors.warning),
                        if (q.failed > 0) _chip('${q.failed} ${tr('rejected')}', AppColors.danger),
                      ]),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );

  Widget _chip(String text, Color c) => Container(
        margin: const EdgeInsets.only(left: 6),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: c.withValues(alpha: .14), borderRadius: BorderRadius.circular(99)),
        child: Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c == AppColors.warning ? AppColors.warning : c)),
      );
}

/// "5 min ago", "3 h ago", or the date for older copies.
String _ago(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return tr('just now');
  if (d.inMinutes < 60) return '${d.inMinutes} ${tr('min ago')}';
  if (d.inHours < 24) return '${d.inHours} ${tr('h ago')}';
  return fmtDateTime(t);
}

/// Small "Not sent yet" mark for a row that is only on this phone.
class OfflineTag extends StatelessWidget {
  const OfflineTag({super.key});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(color: AppColors.warning.withValues(alpha: .16), borderRadius: BorderRadius.circular(8)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Lucide.cloudUpload, size: 11, color: AppColors.warning),
          const SizedBox(width: 3),
          Text(tr('Not sent yet'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.warning)),
        ]),
      );
}

/// [OfflineTag] when [row] waits to be sent, else nothing.
Widget offlineTagFor(Map? row, {EdgeInsets padding = EdgeInsets.zero}) =>
    isOfflinePending(row) ? Padding(padding: padding, child: const OfflineTag()) : const SizedBox.shrink();

/// "Download for offline": whole lists for offline use, plus the start-up / pick-list answers.
Future<void> downloadForOffline() async {
  final q = OfflineQueue.instance;
  try {
    final r = await q.download();
    final uid = db.auth.currentUser?.id;
    for (final call in <Future<dynamic> Function()>[
      () => db.rpc('my_access_basics'),
      if (uid != null) () => db.rpc('rba_access_of', params: {'_uid': uid}),
      () => db.rpc('er_my_rules'),
      () => db.rpc('company_directory', params: {'_q': null, '_field': null}),
      () => db.rpc('price_compare_company_names'),
      () => db.rpc('pt_list_shops'),
    ]) {
      try {
        await call();
      } catch (e) {
        debugPrint('offline:warm ${e.toString().split('\n').first}');
      }
    }
    if (r.errors.isEmpty) {
      toast('${tr('Ready for offline')}: ${r.tables} ${tr('lists')}, ${r.rows} ${tr('rows')}');
    } else {
      debugPrint('offline:download ${r.errors.join(' | ')}');
      toast(
          '${tr('Ready for offline')}: ${r.tables} ${tr('lists')}, ${r.rows} ${tr('rows')}. ${r.errors.length} ${tr('lists could not be downloaded (no permission).')}');
    }
  } catch (e) {
    toast(isNetworkError(e) ? 'No internet. Connect and try again.' : friendlyError(e), error: true);
  }
}

/// Keeps the offline copies fresh without the user pressing the button: when the app opens
/// with internet, the lists are re-downloaded on first open and at least every 15 minutes.
bool _syncing = false;
Future<void> syncForOffline() async {
  final q = OfflineQueue.instance;
  if (_syncing || q.downloading || q.offline || q.usedSavedCopy) return;
  final last = await q.lastDownload();
  if (last != null && DateTime.now().difference(last) < const Duration(minutes: 15)) return;
  _syncing = true;
  try {
    await q.download();
  } catch (e, st) {
    logError('offline:auto-sync', e, st);
  } finally {
    _syncing = false;
  }
}

/// Card with the "Download for offline" button and when it was last done.
class OfflineDownloadCard extends StatefulWidget {
  const OfflineDownloadCard({super.key});
  @override
  State<OfflineDownloadCard> createState() => _OfflineDownloadCardState();
}

class _OfflineDownloadCardState extends State<OfflineDownloadCard> {
  DateTime? last;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final l = await OfflineQueue.instance.lastDownload();
    if (mounted) setState(() => last = l);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: OfflineQueue.instance,
        builder: (context, _) {
          final q = OfflineQueue.instance;
          return Container(
            margin: const EdgeInsets.symmetric(vertical: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: .05), border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(12)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('Download for offline'), style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(
                tr('Keeps shops, products, customers, employees and the last 90 days of entries on this phone, so every entry page and list works without internet.'),
                style: TextStyle(color: AppColors.muted, fontSize: 12),
              ),
              Text(
                tr('It also refreshes by itself every few hours while the phone has internet, even when the app is closed.'),
                style: TextStyle(color: AppColors.muted, fontSize: 12),
              ),
              const SizedBox(height: 4),
              Text(
                last == null ? tr('Not downloaded yet.') : '${tr('Last downloaded')}: ${fmtDateTime(last)}',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: last == null ? AppColors.warning : AppColors.success),
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                key: const Key('offline-download'),
                onPressed: q.downloading
                    ? null
                    : () async {
                        await downloadForOffline();
                        await _load();
                      },
                icon: q.downloading ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Lucide.download),
                label: Text(q.downloading
                    ? '${tr('Downloading')}… ${tr(_partName(q.downloadStep ?? ''))}'
                    : tr(last == null ? 'Download for offline' : 'Download again')),
              ),
            ]),
          );
        },
      );
}

Future<void> showOfflineEntries(BuildContext context) => showSheet<void>(context, (c) => const _OfflineList());

class _OfflineList extends StatelessWidget {
  const _OfflineList();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: OfflineQueue.instance,
        builder: (context, _) {
          final q = OfflineQueue.instance;
          return ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
            Text(tr('Offline entries'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(
              tr(q.offline
                  ? 'You are offline. Entries you save are kept on this phone and sent when the internet returns.'
                  : 'Entries saved while offline are sent automatically. You can also send them now.'),
              style: TextStyle(color: AppColors.muted, fontSize: 13),
            ),
            if (q.usedSavedCopy) ...[
              const SizedBox(height: 6),
              Text(tr('Lists on screen are the copy saved on this phone and may be out of date.'),
                  style: const TextStyle(fontSize: 12, color: AppColors.warning)),
            ],
            const OfflineDownloadCard(),
            if (q.pending > 0)
              FilledButton.icon(
                key: const Key('offline-send-now'),
                onPressed: q.flushing ? null : () => q.flush(),
                icon: q.flushing ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Lucide.refreshCw),
                label: Text(tr('Send now')),
              ),
            const SizedBox(height: 8),
            if (q.items.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Row(children: [
                  const Icon(Lucide.circleCheck, color: AppColors.success, size: 18),
                  const SizedBox(width: 8),
                  Text(tr('Nothing waiting.'), style: TextStyle(color: AppColors.muted)),
                ]),
              ),
            for (final i in q.items) _ItemCard(i),
          ]);
        },
      );
}

class _ItemCard extends StatelessWidget {
  final QueuedItem i;
  const _ItemCard(this.i);

  String get _label => i.label.split(' · ').map(tr).join(' · ');

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_label, style: const TextStyle(fontWeight: FontWeight.w600)),
                if (i.summary.isNotEmpty) Text(i.summary, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                Text('${tr('Saved')} ${fmtDateTime(DateTime.fromMillisecondsSinceEpoch(i.createdAt))}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ]),
            ),
            Text(tr(i.pending ? 'Waiting' : 'Rejected'),
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: i.pending ? AppColors.warning : AppColors.danger)),
          ]),
          if (!i.pending) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: AppColors.danger.withValues(alpha: .08), borderRadius: BorderRadius.circular(8)),
              child: Text((i.error ?? '').split('\n').map(tr).join('\n'), style: const TextStyle(fontSize: 12, color: AppColors.danger)),
            ),
            const SizedBox(height: 6),
            Row(children: [
              OutlinedButton.icon(
                  onPressed: () => OfflineQueue.instance.retry(i),
                  icon: const Icon(Lucide.rotateCcw, size: 16),
                  label: Text(tr(i.meta['clash'] == true ? 'Keep mine' : 'Try again'))),
              const SizedBox(width: 8),
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                onPressed: () async {
                  if (await confirm(context, 'Discard this entry?',
                      message: i.meta['clash'] == true
                          ? 'Your change is dropped and the other person\'s stays.'
                          : 'It was rejected by the server and will be removed from this phone. This cannot be undone.',
                      ok: 'Discard',
                      danger: true)) {
                    await OfflineQueue.instance.discard(i);
                  }
                },
                icon: const Icon(Lucide.trash2, size: 16),
                label: Text(tr(i.meta['clash'] == true ? 'Keep theirs' : 'Discard')),
              ),
            ]),
          ],
        ]),
      );
}

/// What is being downloaded, in words people know instead of the table name.
String _partName(String table) => switch (table.split('_').first) {
      'shop' || 'cashiers' || 'entry' => 'Shop',
      'pos' || 'wholesale' || 'invoice' || 'sales' => 'Wholesale',
      'employee' || 'employees' => 'Employees',
      'price' => 'Price Compare',
      'vault' => 'Company Vault',
      _ => 'Company',
    };
