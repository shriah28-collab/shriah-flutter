part of 'purchase_tax_screen.dart';

class _FinalVerification extends StatefulWidget {
  final Map v;
  final Map? f;
  final String shopId, date;
  final bool locked;
  final VoidCallback onDone;
  const _FinalVerification({required this.v, required this.f, required this.shopId, required this.date, required this.locked, required this.onDone});
  @override
  State<_FinalVerification> createState() => _FinalVerificationState();
}

class _FinalVerificationState extends State<_FinalVerification> {
  String? path;
  bool busy = false;

  Future<void> _attach(String from) async {
    final file = await pickAttachmentFrom(from);
    if (file == null || !mounted) return;
    setState(() => busy = true);
    try {
      final p = '${AppSession.instance.user!.id}/${widget.shopId}/${widget.date}/${DateTime.now().microsecondsSinceEpoch}.${file.ext}';
      await db.storage.from(ptVerifyBucket).uploadBinary(p, file.bytes, fileOptions: FileOptions(contentType: file.contentType));
      safeSet(() => path = p);
      toast('Image uploaded');
    } catch (e) {
      toast('Upload failed: $e', error: true);
    }
    safeSet(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.v, f = widget.f;
    final total = toNum(v['total']), pending = toNum(v['pending']), rejected = toNum(v['rejected']);
    final ready = total > 0 && pending == 0 && rejected == 0;
    final blocker = widget.locked
        ? 'This day is closed and locked.'
        : total == 0
            ? 'No entries for this shop and date.'
            : pending > 0
                ? '${pending.toInt()} entries still pending.'
                : rejected > 0
                    ? '${rejected.toInt()} entries are rejected.'
                    : path == null
                        ? 'Attach the verification image.'
                        : null;
    return SectionCard(
      title: 'Final Verification',
      trailing: Pill('${v['verified']}/${v['total']} ${tr('verified')}', color: AppColors.muted),
      child: FutureBuilder<Map<String, String>>(
        future: profileNames(),
        builder: (c, names) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (f != null) ...[
            Text(v['status'] == 'review_required' ? tr('Review Required — entries changed after Final Verification') : tr('Final Verified'),
                style: TextStyle(fontWeight: FontWeight.w700, color: v['status'] == 'review_required' ? AppColors.danger : AppColors.success)),
            Text(
                '${tr('By')} ${names.data?['${f['final_by']}'] ?? ''} · ${fmtDateTime(f['final_at'])} · ${f['total_entries']} ${tr('entries')} · ${tr('revision')} ${f['revision']}',
                style: TextStyle(fontSize: 12, color: AppColors.muted)),
            Wrap(spacing: 8, children: [
              if (v['can_view_image'] == true)
                OutlinedButton.icon(
                  onPressed: () async {
                    try {
                      final u = await db.storage.from(ptVerifyBucket).createSignedUrl('${f['image_path']}', 600);
                      await launchUrl(Uri.parse(u), mode: LaunchMode.externalApplication);
                    } catch (e) {
                      toastError(e);
                    }
                  },
                  icon: const Icon(Lucide.image),
                  label: Text(tr('View Image')),
                ),
              if (v['can_reopen'] == true)
                OutlinedButton.icon(
                  onPressed: busy
                      ? null
                      : () async {
                          final r = await promptText(context, 'Reason for reopening this Final Verification?');
                          if (r == null || r.trim().isEmpty) return;
                          try {
                            await db.rpc('pt_reopen_day_verification', params: {'_shop': widget.shopId, '_date': widget.date, '_reason': r.trim()});
                            toast('Final Verification reopened. History is kept.');
                            widget.onDone();
                          } catch (e) {
                            ptError(e);
                          }
                        },
                  icon: const Icon(Lucide.lockOpen),
                  label: Text(tr('Reopen')),
                ),
            ]),
          ] else if (v['can_final'] == true) ...[
            Text('${widget.date} · ${pending.toInt()} ${tr('pending')}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
            const SizedBox(height: 8),
            if (path == null)
              Row(children: [
                for (final (i, x) in const [(Lucide.camera, 'Take Photo', 'camera'), (Lucide.image, 'Choose Image', 'gallery')].indexed) ...[
                  if (i > 0) const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(58)),
                      onPressed: busy ? null : () => _attach(x.$3),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Icon(x.$1, size: 17, color: AppColors.primary),
                        const SizedBox(height: 3),
                        Text(tr(x.$2), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))
                      ]),
                    ),
                  ),
                ],
              ])
            else
              Row(children: [
                const Icon(Lucide.circleCheck, size: 17, color: AppColors.success),
                const SizedBox(width: 8),
                Expanded(child: Text(tr('Image attached'), style: const TextStyle(fontSize: 13))),
                TextButton(onPressed: busy ? null : () => _attach('gallery'), child: Text(tr('Change')))
              ]),
            const SizedBox(height: 8),
            if (blocker != null) Text(tr(blocker), style: const TextStyle(fontSize: 12, color: AppColors.warning)),
            FilledButton(
              onPressed: busy || !ready || path == null || widget.locked
                  ? null
                  : () async {
                      if (!await confirm(context, 'Complete Final Verification?')) return;
                      safeSet(() => busy = true);
                      try {
                        await db.rpc('pt_final_verify_day', params: {'_shop': widget.shopId, '_date': widget.date, '_image': path});
                        toast('Daily verification completed successfully.');
                        widget.onDone();
                      } catch (e) {
                        ptError(e);
                      }
                      if (mounted) setState(() => busy = false);
                    },
              child: Text(tr('Final Verify Day')),
            ),
          ] else
            Text(tr('Final Verification is not available for your account.'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
        ]),
      ),
    );
  }
}

// ---------------- Entry form ----------------
typedef PtPrefill = ({String? companyId, String invoiceNo, String invoiceDate, String total, PickedFile? file});

/// Price Compare → "Save + Tax": a new purchase filled in from the imported invoice. The person checks and saves it.
Future<bool> ptEntryFromInvoice(BuildContext context,
    {String? companyId, required String invoiceNo, required String invoiceDate, required String total, PickedFile? file}) async {
  try {
    final r = await Future.wait<dynamic>([db.rpc('pt_list_shops'), myEntryRules()]);
    final shops = rows(r[0]);
    if (!context.mounted) return false;
    if (shops.isEmpty) {
      toast('No Shop Access', error: true);
      return false;
    }
    final shop = shops.length == 1
        ? '${shops.first['id']}'
        : await showDialog<String>(
            context: context,
            builder: (c) => SheetDialog(
              title: Text(tr('Which shop?')),
              content: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (final s in shops)
                    Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: OutlinedButton(onPressed: () => Navigator.pop(c, '${s['id']}'), child: Text('${s['name']}'))),
                ]),
              ),
            ),
          );
    if (shop == null || !context.mounted) return false;
    return await ptEntryForm(
      context,
      shopId: shop,
      date: riyadhToday(),
      rules: (r[1] as EntryRules).module('purchase_tax'),
      prefill: (companyId: companyId, invoiceNo: invoiceNo, invoiceDate: invoiceDate, total: total, file: file),
    );
  } catch (e) {
    toastError(e);
    return false;
  }
}
