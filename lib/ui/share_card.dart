// Image card shared to WhatsApp etc. (port of src/lib/whatsapp-share.ts card).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'lucide.dart';
import '../core/i18n.dart';
import '../core/theme.dart';
import 'widgets.dart';

class ShareRow {
  final String label, value;
  const ShareRow(this.label, this.value);
}

class ShareCardData {
  final String title, subtitle, amount, amountLabel, date, badge;
  final String? subtitleSecondary, notes, footerNote, caption;
  final Color accent;
  final List<ShareRow> rows;
  final ({String label, String amount, String tone})? highlight;
  ShareCardData({
    this.title = 'ShRiAh Group',
    required this.subtitle,
    required this.amount,
    required this.amountLabel,
    required this.date,
    required this.badge,
    this.subtitleSecondary,
    this.notes,
    this.footerNote,
    this.caption,
    Color? accent,
    this.rows = const [],
    this.highlight,
  }) : accent = accent ?? AppColors.primary;
}

class ShareCard extends StatelessWidget {
  final ShareCardData d;
  const ShareCard(this.d, {super.key});
  @override
  Widget build(BuildContext context) {
    final hl = d.highlight;
    final hlColor = hl == null ? null : (hl.tone == 'positive' ? AppColors.success : (hl.tone == 'negative' ? AppColors.danger : AppColors.muted));
    return Container(
      width: 360,
      color: Colors.white,
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          color: d.accent,
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.asset('assets/logo.png', width: 32, height: 32)),
              const SizedBox(width: 8),
              Expanded(child: Text(d.title, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800))),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(99)),
                child: Text(d.badge, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
              ),
            ]),
            const SizedBox(height: 6),
            Text(d.subtitle, style: const TextStyle(color: Colors.white, fontSize: 12)),
            if (d.subtitleSecondary != null) Text(d.subtitleSecondary!, style: const TextStyle(color: Colors.white70, fontSize: 11)),
            const SizedBox(height: 12),
            Text(d.amountLabel.toUpperCase(), style: const TextStyle(color: Colors.white70, fontSize: 10, letterSpacing: 1)),
            Text(d.amount, style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800)),
            Text(d.date, style: const TextStyle(color: Colors.white70, fontSize: 11)),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final r in d.rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Expanded(child: Text(r.label, style: TextStyle(color: AppColors.muted, fontSize: 12))),
                  Text(r.value, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                ]),
              ),
            if (hl != null) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: hlColor!.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)),
                child: Row(children: [
                  Expanded(child: Text(hl.label, style: TextStyle(color: hlColor, fontSize: 11))),
                  Text(hl.amount, style: TextStyle(color: hlColor, fontWeight: FontWeight.w800)),
                ]),
              ),
            ],
            if (d.notes != null && d.notes!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('Notes', style: TextStyle(color: AppColors.muted, fontSize: 11)),
              Text(d.notes!, style: const TextStyle(fontSize: 12)),
            ],
            const SizedBox(height: 12),
            Text(d.footerNote ?? 'ShRiAh Group', textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted, fontSize: 10)),
          ]),
        ),
      ]),
    );
  }
}

/// Shows the card and shares it as a PNG.
Future<void> shareCardImage(BuildContext context, ShareCardData data) async {
  final key = GlobalKey();
  await showSheet(
    context,
    (c) => SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: Column(children: [
        Center(child: RepaintBoundary(key: key, child: ShareCard(data))),
        const SizedBox(height: 12),
        FilledButton.icon(
          icon: const Icon(Lucide.share2),
          label: Text(tr('Share as Image')),
          onPressed: () async {
            try {
              final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
              final img = await b.toImage(pixelRatio: 3);
              final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
              final dir = await getTemporaryDirectory();
              final f = File('${dir.path}/shriah_${DateTime.now().millisecondsSinceEpoch}.png');
              await f.writeAsBytes(bytes!.buffer.asUint8List());
              await Share.shareXFiles([XFile(f.path, mimeType: 'image/png')], text: data.caption);
            } catch (e) {
              toastError(e);
            }
          },
        ),
      ]),
    ),
  );
}
