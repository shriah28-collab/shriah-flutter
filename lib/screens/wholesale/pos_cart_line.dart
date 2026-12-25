part of 'pos_screen.dart';

/// One product in the cart (CartItem on the web): photo, amount, − qty +, price, free quantity.
class _CartLine extends StatefulWidget {
  final PosLine line;
  final bool sale, showCost, priceLocked, freeAllowed;
  final Widget photo;
  final VoidCallback onChanged, onRemove;
  const _CartLine(
      {super.key,
      required this.line,
      required this.sale,
      required this.showCost,
      required this.priceLocked,
      required this.freeAllowed,
      required this.photo,
      required this.onChanged,
      required this.onRemove});
  @override
  State<_CartLine> createState() => _CartLineState();
}

class _CartLineState extends State<_CartLine> {
  static String _s(double v) => v == 0 ? '' : (v % 1 == 0 ? v.toStringAsFixed(0) : '$v');
  late final qty = TextEditingController(text: _s(widget.line.qty)), price = TextEditingController(text: _s(widget.line.price));

  @override
  void dispose() {
    qty.dispose();
    price.dispose();
    super.dispose();
  }

  void _step(double by) {
    final l = widget.line;
    l.qty = l.qty + by < 0 ? 0 : l.qty + by;
    qty.text = _s(l.qty);
    widget.onChanged();
  }

  void _free(double by) {
    if (!widget.freeAllowed) return toast('Free products are not allowed for your account', error: true);
    final l = widget.line;
    l.freeQty = (l.freeQty + by).clamp(0, l.qty).toDouble();
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.line;
    final amount = l.paidQty * l.price, profit = amount - l.cost * l.qty;
    const green = AppColors.success, rose = AppColors.danger;
    final line = BorderSide(color: AppColors.border.withValues(alpha: .6));
    Widget btn(IconData i, VoidCallback f, {double size = 34}) =>
        InkWell(borderRadius: BorderRadius.circular(8), onTap: f, child: SizedBox(width: size, height: size, child: Icon(i, size: 14, color: AppColors.muted)));
    const flat = InputDecoration(
        filled: false,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        contentPadding: EdgeInsets.symmetric(vertical: 7),
        hintText: '0');
    return Container(
      margin: const EdgeInsets.only(bottom: 7),
      decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.primary.withValues(alpha: .3)),
          boxShadow: const [BoxShadow(color: Color(0x0D000000), blurRadius: 3, offset: Offset(0, 1))]),
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: Row(children: [
            widget.photo,
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Flexible(
                      child: Text(l.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500))),
                  if (l.freeQty > 0)
                    Container(
                      margin: const EdgeInsets.only(left: 6),
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(color: green.withValues(alpha: .15), borderRadius: BorderRadius.circular(99)),
                      child:
                          Text('${_s(l.freeQty)} ${tr('Free')}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.success)),
                    ),
                ]),
                if (widget.showCost && l.cost > 0)
                  Text.rich(TextSpan(style: TextStyle(fontSize: 12, color: AppColors.muted), children: [
                    TextSpan(text: '${tr('Buy')} ${l.cost.toStringAsFixed(1)} · '),
                    TextSpan(text: signedMoney(profit), style: TextStyle(fontWeight: FontWeight.w500, color: profit >= 0 ? green : rose)),
                  ])),
              ]),
            ),
            const SizedBox(width: 6),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(num2(amount), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              Text('SAR', style: TextStyle(fontSize: 12, color: AppColors.muted))
            ]),
            InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: widget.onRemove,
                child: const SizedBox(width: 30, height: 30, child: Icon(Lucide.trash2, size: 14, color: Color(0xFFF43F5E)))),
          ]),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(color: AppColors.soft.withValues(alpha: .25), border: Border(top: line)),
          child: Row(children: [
            Container(
              decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                btn(Lucide.minus, () => _step(-1)),
                SizedBox(
                  width: 48,
                  child: TextField(
                    controller: qty,
                    textAlign: TextAlign.center,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: numInput,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                    decoration: flat,
                    onChanged: (v) {
                      final n = parseNum(v) ?? 0;
                      if (n <= 0) return; // an empty box while typing must not throw the product out of the cart
                      l.qty = n;
                      widget.onChanged();
                    },
                  ),
                ),
                btn(Lucide.plus, () => _step(1)),
              ]),
            ),
            const SizedBox(width: 8),
            Text('SAR', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.muted)),
            const SizedBox(width: 6),
            Expanded(
              child: TextField(
                controller: price,
                readOnly: widget.priceLocked,
                onTap: widget.priceLocked ? () => toast('Price change is not allowed for your account', error: true) : null,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: numInput,
                style: const TextStyle(fontSize: 14),
                decoration: const InputDecoration(hintText: '0.00', contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 9)),
                onChanged: (v) {
                  l.price = parseNum(v) ?? 0;
                  widget.onChanged();
                },
              ),
            ),
          ]),
        ),
        if (widget.sale)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(border: Border(top: line)),
            child: Row(children: [
              Expanded(child: Text(tr('Free Qty'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.muted))),
              btn(Lucide.minus, () => _free(-1), size: 30),
              SizedBox(
                  width: 24,
                  child: Text(l.freeQty == 0 ? '0' : _s(l.freeQty),
                      textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
              btn(Lucide.plus, () => _free(1), size: 30),
              Expanded(
                  child: Text('${tr('Paid Qty')}: ${l.paidQty == 0 ? '0' : _s(l.paidQty)}',
                      textAlign: TextAlign.right, style: TextStyle(fontSize: 12, color: AppColors.muted))),
            ]),
          ),
      ]),
    );
  }
}
