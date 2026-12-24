part of 'manual_payslips_screen.dart';

class _SlipEditor extends StatefulWidget {
  final Map<String, String> row;
  final List<Map<String, dynamic>> shops;
  final VoidCallback onChanged, onPrint, onSend;
  const _SlipEditor({required this.row, required this.shops, required this.onChanged, required this.onPrint, required this.onSend});
  @override
  State<_SlipEditor> createState() => _SlipEditorState();
}

class _SlipEditorState extends State<_SlipEditor> {
  Map<String, String> get r => widget.row;

  Widget _field(String label, String key, {TextInputType? kb, String? hint}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Labeled(tr(label),
            child: TextFormField(
              key: Key('mp-$key'),
              initialValue: r[key],
              keyboardType: kb,
              decoration: InputDecoration(hintText: hint),
              onChanged: (v) {
                setState(() => r[key] = v);
                widget.onChanged();
              },
            )),
      );

  Widget _two(Widget a, Widget b) =>
      Row(crossAxisAlignment: CrossAxisAlignment.end, children: [Expanded(child: a), const SizedBox(width: 12), Expanded(child: b)]);

  @override
  Widget build(BuildContext context) {
    const dec = TextInputType.numberWithOptions(decimal: true);
    final totalDue = _n(r['thisDue']) + _n(r['prev']);
    final still = max(0, _r2(totalDue - _n(r['advance'])));
    final net = _r2(_n(r['salary']) + _n(r['ot']) + _n(r['bonus']) - _n(r['advance']));
    return Scaffold(
      appBar: SheetBar(title: Text(r['name']!.trim().isEmpty ? tr('New employee') : r['name']!.trim())),
      bottomNavigationBar: FooterBar([
        FilledButton.icon(onPressed: widget.onPrint, icon: const Icon(Lucide.printer), label: Text(tr('Print'))),
        OutlinedButton.icon(
            onPressed: widget.onSend,
            icon: Icon(Lucide.messageCircle, size: 16, color: AppColors.success),
            label: const Text('WhatsApp', maxLines: 1, overflow: TextOverflow.ellipsis)),
        OutlinedButton.icon(onPressed: () => Navigator.pop(context), icon: const Icon(Lucide.check), label: Text(tr('Done'))),
      ]),
      body: ListView(padding: const EdgeInsets.fromLTRB(14, 6, 14, 16), children: [
        BoxCard(title: 'Fixed (saved for every month)', children: [
          _field('Employee name', 'name'),
          const FormLabel('Shop'),
          SelectBox(
            value: r['shopId'],
            options: [('', '— none —'), for (final s in widget.shops) ('${s['id']}', '${s['name']}')],
            onChanged: (v) {
              setState(() => r['shopId'] = v);
              widget.onChanged();
            },
          ),
          const SizedBox(height: 10),
          _two(_field('Iqama no.', 'iqama', kb: TextInputType.number), _field('WhatsApp number', 'phone', kb: TextInputType.phone, hint: '05xxxxxxxx')),
        ]),
        BoxCard(children: [
          Align(alignment: Alignment.centerLeft, child: SmallCaps('This month — type only these', color: AppColors.primary)),
          const SizedBox(height: 8),
          _two(_field('Salary (Basic)', 'salary', kb: dec, hint: '0'), _field('Overtime', 'ot', kb: dec, hint: '0')),
          _two(_field('Bonus', 'bonus', kb: dec, hint: '0'), _field('This month due (এই মাসের বাকি)', 'thisDue', kb: dec, hint: '0')),
          _two(_field('Old due (আগের বাকি)', 'prev', kb: dec, hint: '0'), _field('Deduction from total due (কাটা)', 'advance', kb: dec, hint: '0')),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: .1), borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              Expanded(child: Text('${tr('Total due')} ${_m(totalDue)}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
              Text('${tr('Still due')} ${_m(still)}',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: still > 0 ? AppColors.danger : AppColors.success)),
            ]),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              Expanded(child: Text(tr('Cash in envelope'), style: const TextStyle(fontSize: 14, color: Colors.white))),
              Text('SAR ${_m(net)}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
            ]),
          ),
        ]),
      ]),
    );
  }
}
