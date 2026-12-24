// Camera barcode scanner (mobile_scanner) with a "type it" fallback.
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'lucide.dart';
import '../core/i18n.dart';
import 'widgets.dart';

Future<String?> scanBarcode(BuildContext context, {String title = 'Scan Barcode'}) async {
  final r = await Navigator.of(context).push<String>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => _ScanPage(title: title)));
  return r == null || r.trim().isEmpty ? null : r.trim();
}

class _ScanPage extends StatefulWidget {
  final String title;
  const _ScanPage({this.title = 'Scan Barcode'});
  @override
  State<_ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<_ScanPage> {
  final ctrl = MobileScannerController(detectionSpeed: DetectionSpeed.noDuplicates, formats: const [
    BarcodeFormat.ean13,
    BarcodeFormat.ean8,
    BarcodeFormat.upcA,
    BarcodeFormat.upcE,
    BarcodeFormat.code128,
    BarcodeFormat.code39,
    BarcodeFormat.itf,
    BarcodeFormat.qrCode
  ]);
  bool done = false;

  @override
  void dispose() {
    ctrl.dispose();
    super.dispose();
  }

  Future<void> _type() async {
    final code = await promptText(context, 'Barcode', hint: 'Type or paste the barcode');
    if (code != null && mounted) Navigator.pop(context, code);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          title: Text(tr(widget.title)),
          actions: [
            IconButton(tooltip: tr('Flash'), icon: const Icon(Lucide.zap), onPressed: () => ctrl.toggleTorch()),
            IconButton(tooltip: tr('Switch camera'), icon: const Icon(Lucide.switchCamera), onPressed: () => ctrl.switchCamera()),
          ],
        ),
        body: Stack(children: [
          MobileScanner(
            controller: ctrl,
            errorBuilder: (c, e, _) => Center(
                child: Padding(
                    padding: const EdgeInsets.all(24),
                    child:
                        Text('${tr('Camera not available')}\n${e.errorCode.name}', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)))),
            onDetect: (cap) {
              if (done) return;
              final v = cap.barcodes.map((b) => b.rawValue).whereType<String>().where((s) => s.trim().isNotEmpty).firstOrNull;
              if (v == null) return;
              done = true;
              Navigator.pop(context, v);
            },
          ),
          Center(
            child: Container(
              width: 260,
              height: 160,
              decoration: BoxDecoration(border: Border.all(color: Colors.white, width: 2), borderRadius: BorderRadius.circular(16)),
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 24,
            child: SafeArea(child: FilledButton.tonalIcon(onPressed: _type, icon: const Icon(Lucide.keyboard), label: Text(tr('Type the barcode instead')))),
          ),
        ]),
      );
}
