part of 'price_compare_tools.dart';

class MultiScanScreen extends StatefulWidget {
  final ScanSession session;
  final bool canAdd;
  final Future<Map<String, List<Map<String, dynamic>>>> Function(List<String> ids) prices;
  const MultiScanScreen({super.key, required this.session, required this.canAdd, required this.prices});
  @override
  State<MultiScanScreen> createState() => _MultiScanScreenState();
}

class _MultiScanScreenState extends State<MultiScanScreen> {
  final cam = MobileScannerController(detectionSpeed: DetectionSpeed.normal, detectionTimeoutMs: 400, formats: const [BarcodeFormat.all]);
  final _busy = <String>{};
  final by = <String, List<Map<String, dynamic>>>{};
  bool review = false;
  ScanSession get s => widget.session;

  @override
  void initState() {
    super.initState();
    _loadPrices();
  }

  @override
  void dispose() {
    cam.dispose();
    super.dispose();
  }

  Future<void> _loadPrices() async {
    final ids = [
      for (final i in s.items)
        if (i.product != null && !by.containsKey('${i.product!['id']}')) '${i.product!['id']}'
    ];
    if (ids.isEmpty) return;
    try {
      final r = await widget.prices(ids);
      safeSet(() {
        for (final id in ids) {
          by[id] = r[id] ?? const [];
        }
      });
    } catch (e, st) {
      logError('multi scan prices', e, st);
    }
  }

  Future<void> _code(String code) async {
    if (!s.ready(code, DateTime.now()) || !_busy.add(code)) return;
    try {
      final known = s.find(code);
      final hit = known != null ? known.product : (await db.from('price_compare_products').select(pcProductCols).eq('barcode', code).limit(1)).firstOrNull;
      safeSet(() => s.add(code, hit, DateTime.now()));
      _loadPrices();
    } catch (e) {
      toast('Barcode lookup failed. Scan it again.', error: true);
    } finally {
      _busy.remove(code);
    }
  }

  String _best(ScanItem i) {
    final low = lowestOf(by['${i.product!['id']}'] ?? const [], pcsOf(i.product!));
    return low == null
        ? tr('No price yet')
        : '${tr('Best')} ${low.lowest.toStringAsFixed(2)}/${tr(low.unit)} · ${CompanyDirectory.instance.label(low.company)}';
  }

  Widget _count(String label, int n, Color c) => Expanded(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 3),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(color: c.withValues(alpha: .1), borderRadius: BorderRadius.circular(12)),
          child: Column(children: [
            Text(tr(label), style: TextStyle(fontSize: 12, color: AppColors.muted)),
            Text('$n', style: const TextStyle(fontWeight: FontWeight.w700))
          ]),
        ),
      );

  Widget _list() => ListView(padding: const EdgeInsets.all(12), children: [
        Row(children: [
          _count('Scanned', s.scanned, AppColors.muted),
          _count('Matched', s.matched, const Color(0xFF10B981)),
          _count('Not found', s.notFound, AppColors.danger)
        ]),
        const SizedBox(height: 8),
        if (s.items.isEmpty) Padding(padding: const EdgeInsets.all(12), child: Text(tr('Nothing scanned yet.'), style: TextStyle(color: AppColors.muted))),
        for (final i in s.items.reversed)
          ListTile(
            dense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            title: Text(i.product == null ? tr('Not found') : packName('${i.product!['name']}', pcsOf(i.product!)),
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: i.product == null ? AppColors.danger : null)),
            subtitle: Text('${i.product == null ? '' : '${_best(i)} · '}${i.code}', style: TextStyle(fontSize: 12, color: AppColors.muted)),
            onTap: i.product == null ? null : () => Navigator.pop<ScanChoice>(context, (open: i.product, add: null)),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              if (i.product == null && widget.canAdd)
                TextButton(onPressed: () => Navigator.pop<ScanChoice>(context, (open: null, add: i.code)), child: Text(tr('Add Product'))),
              IconButton(
                  tooltip: tr('Less'),
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Lucide.minus, size: 18),
                  onPressed: i.qty == 1 ? null : () => setState(() => s.change(i.code, -1))),
              Text('${i.qty}', style: const TextStyle(fontWeight: FontWeight.w700)),
              IconButton(
                  tooltip: tr('Add'),
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Lucide.plus, size: 18),
                  onPressed: () => setState(() => s.change(i.code, 1))),
              IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: tr('Remove'),
                  icon: const Icon(Lucide.x, size: 18),
                  onPressed: () => setState(() => s.remove(i.code))),
            ]),
          ),
      ]);

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: SheetBar(
            title: Text(tr('Multi Scan')), actions: [IconButton(tooltip: tr('Flash'), icon: const Icon(Lucide.zap), onPressed: () => cam.toggleTorch())]),
        body: Column(children: [
          if (!review)
            SizedBox(
              height: 230,
              child: MobileScanner(
                controller: cam,
                errorBuilder: (c, e, _) => Center(child: Text(tr('Camera not available'))),
                onDetect: (cap) {
                  for (final b in cap.barcodes) {
                    final v = (b.rawValue ?? '').trim();
                    if (v.isNotEmpty) _code(v);
                  }
                },
              ),
            ),
          Expanded(child: _list()),
        ]),
        bottomNavigationBar: FooterBar([
          OutlinedButton(onPressed: s.items.isEmpty ? null : () => setState(s.undo), child: Text(tr('Undo last scan'), textAlign: TextAlign.center)),
          OutlinedButton(
            style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
            onPressed: s.items.isEmpty
                ? null
                : () async {
                    if (await confirm(context, 'Clear all scanned products?', message: 'This action cannot be undone.', ok: 'Clear all', danger: true)) {
                      safeSet(s.clear);
                    }
                  },
            child: Text(tr('Clear all')),
          ),
          SaveButton(
            key: const Key('ms-done'),
            onPressed: () async {
              if (!review && s.items.isNotEmpty) {
                await cam.stop();
                return safeSet(() => review = true);
              }
              Navigator.pop(context);
            },
            child: Text(tr(review || s.items.isEmpty ? 'Done' : 'Finish')),
          ),
        ]),
      );
}
