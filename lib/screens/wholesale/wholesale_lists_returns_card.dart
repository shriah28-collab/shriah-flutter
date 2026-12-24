part of 'wholesale_screen.dart';

/// WholesaleReturnsMiniCard
class _ReturnsCard extends StatefulWidget {
  const _ReturnsCard({super.key});
  @override
  State<_ReturnsCard> createState() => _ReturnsCardState();
}

class _ReturnsCardState extends State<_ReturnsCard> {
  List<double> v = const [0, 0, 0];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await fetchAllRows(() => db.from('sales_returns').select('id,created_at,return_value').order('id'), complete: true);
      final t = riyadhToday();
      final out = [0.0, 0.0, 0.0];
      for (final x in r) {
        final d = parseTs(x['created_at']), n = toNum(x['return_value']).toDouble();
        if (d == null) continue;
        if (ymd(d) == t) out[0] += n;
        if (ymd(d).substring(0, 7) == t.substring(0, 7)) out[1] += n;
        out[2] += n;
      }
      safeSet(() => v = out);
    } catch (e, st) {
      logError('wholesale returns card', e, st);
    }
  }

  @override
  Widget build(BuildContext context) {
    const tone = AppColors.warning;
    return Panel(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.all(12),
      borderColor: const Color(0x55F59E0B),
      gradient: LinearGradient(
          begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.alphaBlend(const Color(0x14F59E0B), AppColors.card), AppColors.card]),
      onTap: () => openPage(context, 'Sales Return', (_) => const SalesReturnScreen()),
      child: Column(children: [
        Row(children: [
          Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(color: const Color(0x26F59E0B), borderRadius: BorderRadius.circular(8)),
              child: const Icon(Lucide.undo2, size: 16, color: tone)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const SmallCaps('Sales Returns', color: tone),
              Text(tr('Tap to view full history'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
            ]),
          ),
          Icon(Lucide.chevronRight, size: 16, color: AppColors.muted),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          for (final (i, l) in const ['Today', 'This Month', 'Total'].indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 6),
                decoration: BoxDecoration(color: AppColors.background.withValues(alpha: .7), borderRadius: BorderRadius.circular(8)),
                child: Column(children: [
                  Text(tr(l).toUpperCase(), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.muted)),
                  Text(sar(v[i]), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: tone)),
                ]),
              ),
            ),
          ],
        ]),
      ]),
    );
  }
}
