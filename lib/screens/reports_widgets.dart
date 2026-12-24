part of 'reports_screen.dart';

typedef RepRow = ({List<String> cells, List<Color?>? colors, VoidCallback? onTap});

/// Everything a report hands to its Excel / PDF / Share buttons.
class RepExport {
  final String title, meta;
  final List<(String, num)> summary;
  final List<String> headers;
  final List<List<dynamic>> rows;
  final int rightFrom;
  RepExport(this.title, this.meta, this.summary, this.headers, this.rows, {int? rightFrom})
      : rightFrom = rightFrom ?? (headers.length - 4 < 1 ? 1 : headers.length - 4);

  String get _file => '${title.replaceAll(RegExp(r'[ /]+'), '-').toLowerCase()}-${riyadhToday()}';

  Future<void> excel() async {
    if (rows.isEmpty && summary.isEmpty) return toast('No data to export', error: true);
    await shareExcel('$_file.xlsx', {
      'Summary': [
        ['Item', 'Amount (SAR)'],
        for (final s in summary) [s.$1, s.$2]
      ],
      if (rows.isNotEmpty) 'Details': [headers, ...rows],
    });
  }

  Future<void> pdf() => sharePdf(
      '$_file.pdf',
      [
        pdfHeader(title, subtitle: meta),
        pdfSummary([
          for (final s in summary) [s.$1, xMoney(s.$2)]
        ], title: 'Summary'),
        if (rows.isNotEmpty) ...[
          pw.SizedBox(height: 12),
          ptext('Details', size: 12, bold: true),
          pdfTable(headers, [
            for (final r in rows) [for (final c in r) c is num ? num2(c) : '$c']
          ], right: {
            for (var i = rightFrom; i < headers.length; i++) i
          }),
        ],
      ],
      text: title);

  Future<void> share() => Share.share([
        '*$title*',
        meta,
        '',
        for (final s in summary) '${s.$1}: ${sar(s.$2)}',
      ].join('\n'));
}

/// Excel · PDF · Share buttons above every report.
class ExportBar extends StatelessWidget {
  final RepExport e;
  const ExportBar(this.e, {super.key});
  @override
  Widget build(BuildContext context) {
    final st = OutlinedButton.styleFrom(
        minimumSize: const Size(40, 38),
        padding: const EdgeInsets.symmetric(horizontal: 13),
        textStyle: TextStyle(fontFamily: UiPrefs.instance.font, fontSize: 13, fontWeight: FontWeight.w500));
    void go(Future<void> Function() f) => f().catchError((Object x) => toastError(x));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Wrap(spacing: 8, runSpacing: 8, children: [
        OutlinedButton.icon(style: st, onPressed: () => go(e.excel), icon: const Icon(Lucide.download, size: 15), label: Text(tr('Excel'))),
        OutlinedButton.icon(style: st, onPressed: () => go(e.pdf), icon: const Icon(Lucide.fileText, size: 15), label: const Text('PDF')),
        FilledButton.icon(
            style: solidButton(AppColors.success).merge(st), onPressed: () => go(e.share), icon: const Icon(Lucide.share2, size: 15), label: Text(tr('Share'))),
      ]),
    );
  }
}

/// Round choices above a report.
Widget repTabs(List<(String, String)> items, String value, ValueChanged<String> on) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Wrap(
          spacing: 7,
          runSpacing: 7,
          children: [for (final i in items) ChoicePill(label: Text(tr(i.$2)), selected: value == i.$1, onSelected: (_) => on(i.$1))]),
    );

/// Number cards, [per] in a row; a card with a tap shows what is behind the number.
class RepStats extends StatelessWidget {
  final List<({String label, num value, Color? color, VoidCallback? onTap, bool money})> items;
  final int per;
  const RepStats(this.items, {super.key, this.per = 2});
  @override
  Widget build(BuildContext context) => Column(children: [
        for (var i = 0; i < items.length; i += per)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              for (var n = i; n < i + per; n++) ...[
                if (n > i) const SizedBox(width: 8),
                Expanded(
                  child: n >= items.length
                      ? const SizedBox()
                      : Panel(
                          margin: EdgeInsets.zero,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                          onTap: items[n].onTap,
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            SmallCaps(items[n].label),
                            const SizedBox(height: 3),
                            items[n].money
                                ? Money(items[n].value, size: per > 2 ? 14 : 16, color: items[n].color ?? AppColors.foreground)
                                : Text(num2(items[n].value), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: items[n].color)),
                          ]),
                        ),
                ),
              ],
            ]),
          ),
      ]);
}

({String label, num value, Color? color, VoidCallback? onTap, bool money}) stat(String label, num value, [Color? color, VoidCallback? onTap]) =>
    (label: label, value: value, color: color, onTap: onTap, money: true);
({String label, num value, Color? color, VoidCallback? onTap, bool money}) countStat(String label, num value, [Color? color]) =>
    (label: label, value: value, color: color, onTap: null, money: false);

/// Card with a grey head line.
class RepCard extends StatelessWidget {
  final String? title;
  final Widget child;
  const RepCard({super.key, this.title, required this.child});
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
        child: Material(
          type: MaterialType.transparency,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (title != null)
              Container(
                  color: AppColors.soft.withValues(alpha: .5),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  alignment: Alignment.centerLeft,
                  child: SmallCaps(title!)),
            child,
          ]),
        ),
      );
}

/// Table that scrolls sideways, 20 lines at a time.
class RepTable extends StatefulWidget {
  final String? title;
  final List<String> headers;
  final List<RepRow> rows;
  final int? rightFrom;
  final String empty;
  const RepTable({super.key, this.title, required this.headers, required this.rows, this.rightFrom, this.empty = 'No data in range.'});
  @override
  State<RepTable> createState() => _RepTableState();
}

class _RepTableState extends State<RepTable> {
  int n = 20;
  @override
  Widget build(BuildContext context) {
    final w = widget, right = w.rightFrom ?? (w.headers.length - 4 < 1 ? 1 : w.headers.length - 4);
    Widget cell(String t, int i, TextStyle st) => Container(
          constraints: const BoxConstraints(maxWidth: 190),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          alignment: i >= right ? Alignment.centerRight : Alignment.centerLeft,
          child: Text(t, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: i >= right ? TextAlign.right : TextAlign.left, style: st),
        );
    final line = BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border.withValues(alpha: .6))));
    return RepCard(
      title: w.title,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (w.rows.isEmpty)
          Padding(
              padding: const EdgeInsets.all(24), child: Text(tr(w.empty), textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: AppColors.muted)))
        else
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: MediaQuery.sizeOf(context).width - 32),
              child: Table(
                defaultColumnWidth: const IntrinsicColumnWidth(flex: 1),
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                children: [
                  TableRow(decoration: line.copyWith(color: AppColors.soft.withValues(alpha: .35)), children: [
                    for (final (i, h) in w.headers.indexed)
                      cell(tr(h).toUpperCase(), i, TextStyle(fontSize: 12, letterSpacing: .4, fontWeight: FontWeight.w600, color: AppColors.muted)),
                  ]),
                  for (final r in w.rows.take(n))
                    TableRow(decoration: line, children: [
                      for (final (i, c) in r.cells.indexed)
                        TableRowInkWell(
                            onTap: r.onTap,
                            child: cell(
                                c,
                                i,
                                TextStyle(
                                    fontSize: 13,
                                    fontWeight: i == 0 ? FontWeight.w500 : FontWeight.w400,
                                    color: r.colors != null && i < r.colors!.length ? r.colors![i] ?? AppColors.foreground : AppColors.foreground))),
                    ]),
                ],
              ),
            ),
          ),
        if (w.rows.length > 20)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
            child: Row(children: [
              Expanded(
                  child: Text('${tr('Showing')} ${n < w.rows.length ? n : w.rows.length} / ${w.rows.length}',
                      style: TextStyle(fontSize: 12, color: AppColors.muted))),
              if (n < w.rows.length) TextButton(onPressed: () => setState(() => n += 40), child: Text(tr('Load more'))),
            ]),
          ),
      ]),
    );
  }
}

/// "Shop: All shops ▾" – opens a list with tick boxes; the chosen ones stand under it with an ✕.
class MultiPick extends StatelessWidget {
  final String label, hint;
  final List<(String, String)> options;
  final Set<String> selected;
  final VoidCallback onChanged;
  const MultiPick(this.label, this.options, this.selected, this.onChanged, {super.key, this.hint = 'All'});

  Future<void> _open(BuildContext context) async {
    await showSheet<void>(
      context,
      (c) => StatefulBuilder(
        builder: (c, set) => Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: SheetTitle(tr(label))),
          Flexible(
            child: ListView(shrinkWrap: true, padding: const EdgeInsets.symmetric(horizontal: 20), children: [
              if (options.isEmpty) Padding(padding: const EdgeInsets.all(16), child: Text(tr('No options'), textAlign: TextAlign.center)),
              for (final o in options)
                CheckLine(
                    o.$2,
                    selected.contains(o.$1),
                    (v) => set(() {
                          v ? selected.add(o.$1) : selected.remove(o.$1);
                          onChanged();
                        })),
            ]),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(20, 10, 20, 16 + MediaQuery.paddingOf(c).bottom),
            child: Row(children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => set(() {
                    selected.clear();
                    onChanged();
                  }),
                  child: Text(tr('Clear')),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(child: FilledButton(onPressed: () => Navigator.pop(c), child: Text(tr('Done')))),
            ]),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    String name(String v) => options.where((o) => o.$1 == v).firstOrNull?.$2 ?? v;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Align(alignment: Alignment.centerLeft, child: SmallCaps(label)),
        const SizedBox(height: 4),
        InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _open(context),
          child: Container(
            height: 42,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
                color: AppColors.soft.withValues(alpha: .7), borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
            child: Row(children: [
              Expanded(
                child: Text(
                  selected.isEmpty
                      ? tr(hint)
                      : selected.length == 1
                          ? name(selected.first)
                          : '${selected.length} ${tr('selected')}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, color: selected.isEmpty ? AppColors.muted : null),
                ),
              ),
              Icon(Lucide.chevronDown, size: 15, color: AppColors.muted),
            ]),
          ),
        ),
        if (selected.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Wrap(spacing: 5, runSpacing: 5, children: [
              for (final v in selected)
                GestureDetector(
                  onTap: () {
                    selected.remove(v);
                    onChanged();
                  },
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(9, 3, 6, 3),
                    decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: .1), borderRadius: BorderRadius.circular(99)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(name(v), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.primary)),
                      const SizedBox(width: 4),
                      Icon(Lucide.x, size: 11, color: AppColors.primary),
                    ]),
                  ),
                ),
            ]),
          ),
      ]),
    );
  }
}

/// Big green / red "Cash Position" card.
class CashPositionCard extends StatelessWidget {
  final double value;
  const CashPositionCard(this.value, {super.key});
  @override
  Widget build(BuildContext context) {
    final good = value >= 0, c = good ? AppColors.success : AppColors.danger;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      decoration: BoxDecoration(
          color: Color.alphaBlend(c.withValues(alpha: .08), AppColors.card),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(width: 2, color: c.withValues(alpha: .4))),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('Cash Position').toUpperCase(), style: TextStyle(fontSize: 12, letterSpacing: 1.2, fontWeight: FontWeight.w700, color: AppColors.muted)),
            const SizedBox(height: 5),
            TonePill(tr(good ? 'Healthy Position' : 'Negative Position').toUpperCase(), c, filled: true),
          ]),
        ),
        const SizedBox(width: 8),
        Money(value, size: 21, color: c),
      ]),
    );
  }
}

/// "Financial Summary Report" laid out like a paper statement.
class SummaryStatement extends StatelessWidget {
  final String scope, range;
  final List<(String, num, String?)> lines;
  final double? cashPosition;
  const SummaryStatement({super.key, required this.scope, required this.range, required this.lines, this.cashPosition});
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Panel(
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(scope,
                textAlign: TextAlign.center,
                style: TextStyle(fontFamily: UiPrefs.instance.displayFont, fontSize: 22, fontWeight: FontWeight.w700, height: 1.2)),
            const SizedBox(height: 3),
            Text(tr('Financial Summary Report'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            const SizedBox(height: 3),
            Text(range, textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: AppColors.muted)),
            const SizedBox(height: 8),
            Divider(height: 1, thickness: 2, color: AppColors.foreground.withValues(alpha: .8)),
            const SizedBox(height: 10),
            for (final l in lines)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(tr(l.$1), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                      if (l.$3 != null) Text(tr(l.$3!), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                    ]),
                  ),
                  const SizedBox(width: 10),
                  Money(l.$2, size: 15, color: l.$2 < 0 ? AppColors.danger : null),
                ]),
              ),
          ]),
        ),
        if (cashPosition != null) Padding(padding: const EdgeInsets.only(top: 4), child: CashPositionCard(cashPosition!)),
      ]);
}

/// What is saved in one record behind a table line.
void showRecordSheet(BuildContext context, String title, List<(String, String)> facts, {String? attachment}) => showSheet<void>(
      context,
      (c) => ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), children: [
        SheetTitle(tr(title)),
        BoxCard(children: [
          FactList([
            for (final f in facts)
              if (f.$2.isNotEmpty && f.$2 != 'null') f
          ])
        ]),
        if (attachment != null) ...[const SizedBox(height: 12), AttachmentView(attachment)],
      ]),
    );
