part of 'stock_count_screen.dart';

class _CountRow extends StatefulWidget {
  final Map<String, dynamic> item;
  final int index;
  final bool blind, readonly;
  final ValueChanged<double?> onChanged;
  const _CountRow({super.key, required this.item, required this.index, required this.blind, required this.readonly, required this.onChanged});
  @override
  State<_CountRow> createState() => _CountRowState();
}

class _CountRowState extends State<_CountRow> {
  late final c = TextEditingController(text: _text);
  String get _text => widget.item['physical_qty'] == null ? '' : _StockCountSessionState._plain(widget.item['physical_qty']);

  @override
  void didUpdateWidget(_CountRow old) {
    super.didUpdateWidget(old);
    // Changed by a scan or a reload, not by typing here.
    if ((parseNum(c.text.trim())) != (widget.item['physical_qty'] == null ? null : toNum(widget.item['physical_qty']).toDouble())) c.text = _text;
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final it = widget.item, done = it['physical_qty'] != null;
    final diff = done ? toNum(it['physical_qty']) - toNum(it['frozen_qty']) : 0;
    final muted = TextStyle(fontSize: 12, color: AppColors.muted), strong = TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.foreground);
    Widget tag(String t, Color c) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(color: c.withValues(alpha: .13), borderRadius: BorderRadius.circular(99)),
        child: Text(t, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c)));
    return Panel(
      margin: const EdgeInsets.symmetric(vertical: 3),
      padding: const EdgeInsets.fromLTRB(10, 7, 7, 7),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${it['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
            Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text.rich(TextSpan(children: [
                TextSpan(text: '${tr('Previous')}: ', style: muted),
                TextSpan(text: !widget.blind || done ? _f(it['frozen_qty']) : '—', style: strong),
                TextSpan(text: '  |  ${tr('Current')}: ', style: muted),
                TextSpan(text: done ? _f(it['physical_qty']) : '—', style: strong),
              ])),
              if (done && !widget.blind) tag('${diff > 0 ? '+' : ''}${_f(diff)}', _tone(diff) ?? AppColors.muted),
            ]),
            const SizedBox(height: 2),
            tag(tr(done ? '✓ Checked' : 'Not counted'), done ? _g : AppColors.muted),
          ]),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 72,
          child: TextField(
            key: Key('sc-item-${widget.index}'),
            controller: c,
            enabled: !widget.readonly,
            textAlign: TextAlign.center,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: numInput,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            decoration: InputDecoration(hintText: tr('qty'), contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 9)),
            onChanged: (v) {
              final q = parseNum(v.trim());
              if (v.trim().isEmpty || q != null) widget.onChanged(q);
            },
          ),
        ),
      ]),
    );
  }
}
