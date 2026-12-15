// Port of src/components/offline-manager.tsx: the status pill and the list of entries saved on the phone.

import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/i18n.dart';
import '../core/offline.dart';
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
                          const Icon(Icons.cloud_off, size: 16, color: AppColors.warning)
                        else if (q.flushing)
                          SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary))
                        else
                          Icon(Icons.sync, size: 16, color: AppColors.primary),
                        const SizedBox(width: 6),
                        if (q.offline || (q.pending == 0 && q.failed == 0)) Text(tr(q.offline ? 'Offline' : 'Saved copy'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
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
        child: Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c == AppColors.warning ? const Color(0xFFB45309) : c)),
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
              Text(tr('Lists on screen are the copy saved on this phone and may be out of date.'), style: const TextStyle(fontSize: 12, color: Color(0xFFB45309))),
            ],
            const SizedBox(height: 10),
            if (q.pending > 0)
              FilledButton.icon(
                key: const Key('offline-send-now'),
                onPressed: q.flushing ? null : () => q.flush(),
                icon: q.flushing ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.sync),
                label: Text(tr('Send now')),
              ),
            const SizedBox(height: 8),
            if (q.items.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Row(children: [
                  const Icon(Icons.check_circle_outline, color: AppColors.success, size: 18),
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
                Text('${tr('Saved')} ${fmtDateTime(DateTime.fromMillisecondsSinceEpoch(i.createdAt))}', style: TextStyle(fontSize: 11, color: AppColors.muted)),
              ]),
            ),
            Text(tr(i.pending ? 'Waiting' : 'Rejected'),
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: i.pending ? const Color(0xFFB45309) : AppColors.danger)),
          ]),
          if (!i.pending) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: AppColors.danger.withValues(alpha: .08), borderRadius: BorderRadius.circular(8)),
              child: Text(i.error ?? '', style: const TextStyle(fontSize: 12, color: AppColors.danger)),
            ),
            const SizedBox(height: 6),
            Row(children: [
              OutlinedButton.icon(onPressed: () => OfflineQueue.instance.retry(i), icon: const Icon(Icons.replay, size: 16), label: Text(tr('Try again'))),
              const SizedBox(width: 8),
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                onPressed: () async {
                  if (await confirm(context, 'Discard this entry?',
                      message: 'It was rejected by the server and will be removed from this phone. This cannot be undone.', ok: 'Discard', danger: true)) {
                    await OfflineQueue.instance.discard(i);
                  }
                },
                icon: const Icon(Icons.delete_outline, size: 16),
                label: Text(tr('Discard')),
              ),
            ]),
          ],
        ]),
      );
}
