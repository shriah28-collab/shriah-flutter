part of 'popup.dart';

class _PickList extends StatefulWidget {
  final String title;
  final List<PickOption> options;
  final String? value;
  const _PickList(this.title, this.options, this.value);
  @override
  State<_PickList> createState() => _PickListState();
}

class _PickListState extends State<_PickList> {
  String q = '';
  @override
  Widget build(BuildContext context) {
    final list = widget.options.where((o) => q.isEmpty || '${o.label} ${o.sub ?? ''} ${o.search}'.toLowerCase().contains(q)).toList();
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 14, 8),
        child: Row(children: [
          Expanded(child: Text(tr(widget.title), style: TextStyle(fontFamily: UiPrefs.instance.displayFont, fontSize: 18, fontWeight: FontWeight.w700))),
          RoundClose(onTap: () => Navigator.maybePop(context)),
        ]),
      ),
      if (widget.options.length > 6)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: TextField(
              key: const Key('pick-search'),
              decoration: InputDecoration(prefixIcon: const Icon(Lucide.search, size: 16), hintText: tr('Search')),
              onChanged: (v) => setState(() => q = v.trim().toLowerCase())),
        ),
      Flexible(
        child: ListView.builder(
          shrinkWrap: true,
          padding: EdgeInsets.fromLTRB(10, 0, 10, 14 + MediaQuery.paddingOf(context).bottom),
          itemCount: list.isEmpty ? 1 : list.length,
          itemBuilder: (c, i) {
            if (list.isEmpty) {
              return Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(tr('No matching results'), textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: AppColors.muted)));
            }
            final o = list[i], on = o.value == widget.value;
            return Material(
              color: on ? AppColors.primary.withValues(alpha: .1) : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                key: Key('pick-$i'),
                borderRadius: BorderRadius.circular(12),
                onTap: () => Navigator.pop(context, o.value),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(o.label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: on ? AppColors.primary : null)),
                        if ((o.sub ?? '').isNotEmpty) Text(o.sub!, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                      ]),
                    ),
                    if (on) Icon(Lucide.check, size: 16, color: AppColors.primary),
                  ]),
                ),
              ),
            );
          },
        ),
      ),
    ]);
  }
}

/// First line of a sheet: title and round close button.
class SheetTitle extends StatelessWidget {
  final String text;
  const SheetTitle(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(children: [
          Expanded(
              child: Text(text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontFamily: UiPrefs.instance.displayFont, fontSize: 18, fontWeight: FontWeight.w700, letterSpacing: -.3))),
          const SizedBox(width: 8),
          RoundClose(onTap: () => Navigator.maybePop(context)),
        ]),
      );
}

/// Buttons under a tall form: Cancel (only in a pop-up) and [save].
class FormFooter extends StatelessWidget {
  final Widget save;
  const FormFooter(this.save, {super.key});
  @override
  Widget build(BuildContext context) => FooterBar([
        if (_InSheet.of(context)) OutlinedButton(onPressed: () => Navigator.maybePop(context), child: Text(tr('Cancel'))),
        save,
      ]);
}

/// Fixed strip of equally wide buttons under a page or a tall pop-up.
class FooterBar extends StatelessWidget {
  final List<Widget> buttons;
  const FooterBar(this.buttons, {super.key});
  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + MediaQuery.paddingOf(context).bottom),
        decoration: BoxDecoration(color: AppColors.card, border: Border(top: BorderSide(color: AppColors.border.withValues(alpha: .7)))),
        child: Row(children: [
          for (final (i, b) in buttons.indexed) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(child: DefaultTextStyle.merge(maxLines: 1, overflow: TextOverflow.ellipsis, child: b))
          ],
        ]),
      );
}

/// Sheet with full-width buttons under each other; the first is the main one. [options] are (value, text, danger).
Future<String?> askSheet(BuildContext context, String title, List<(String, String, bool)> options, {String? message}) => showSheet<String>(
      context,
      (c) => ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), children: [
        SheetTitle(tr(title)),
        if (message != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(message, style: TextStyle(fontSize: 13, color: AppColors.muted))),
        for (final (i, o) in options.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: SizedBox(
              height: 48,
              child: i == 0
                  ? FilledButton(onPressed: () => Navigator.pop(c, o.$1), child: Text(tr(o.$2)))
                  : OutlinedButton(
                      style: OutlinedButton.styleFrom(foregroundColor: o.$3 ? AppColors.danger : null),
                      onPressed: () => Navigator.pop(c, o.$1),
                      child: Text(tr(o.$2))),
            ),
          ),
      ]),
    );

/// Small sheet with big tiles to pick one of a few things. [options] are (value, icon, text).
Future<String?> pickOne(BuildContext context, List<(String, IconData, String)> options, {String? title}) => showSheet<String>(
      context,
      (c) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.paddingOf(c).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (title != null) SheetTitle(tr(title)),
          Row(children: [
            for (final (i, o) in options.indexed) ...[
              if (i > 0) const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton(
                  style:
                      OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(76), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                  onPressed: () => Navigator.pop(c, o.$1),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(o.$2, size: 22, color: AppColors.primary),
                    const SizedBox(height: 6),
                    Text(tr(o.$3), textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))
                  ]),
                ),
              ),
            ],
          ]),
        ]),
      ),
    );

/// Card with money amounts side by side, thin lines between them.
class MoneyStrip extends StatelessWidget {
  final List<(String, num?, Color?)> cells;
  final bool flat;
  const MoneyStrip(this.cells, {super.key, this.flat = false});
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.symmetric(vertical: 13),
        decoration: flat
            ? BoxDecoration(border: Border.symmetric(horizontal: BorderSide(color: AppColors.border)))
            : BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
        child: IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final (i, c) in cells.indexed) ...[
              if (i > 0) VerticalDivider(width: 1, thickness: 1, color: AppColors.border),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tr(c.$1), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                    const SizedBox(height: 5),
                    Money(c.$2, size: 14.5, color: c.$3),
                  ]),
                ),
              ),
            ],
          ]),
        ),
      );
}

/// Radio lines in thin boxes (filter sheets). [options] are (value, text).
class RadioRows extends StatelessWidget {
  final String title, value;
  final List<(String, String)> options;
  final ValueChanged<String> onChanged;
  const RadioRows(this.title, this.options, this.value, this.onChanged, {super.key});
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        FormLabel(title),
        for (final o in options)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => onChanged(o.$1),
              child: Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: value == o.$1 ? AppColors.primary.withValues(alpha: .06) : null,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: value == o.$1 ? AppColors.primary : AppColors.border),
                ),
                child: Row(children: [
                  Container(
                    width: 16,
                    height: 16,
                    decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: value == o.$1 ? AppColors.primary : null,
                        border: Border.all(width: 2, color: value == o.$1 ? AppColors.primary : AppColors.muted.withValues(alpha: .5))),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                      child: Text(tr(o.$2),
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: value == o.$1 ? AppColors.primary : null))),
                ]),
              ),
            ),
          ),
      ]);
}

/// Two big tiles to choose money in or out.
class InOutTiles extends StatelessWidget {
  final (String, String) outItem, inItem;
  final String value;
  final ValueChanged<String> onChanged;
  const InOutTiles({super.key, required this.outItem, required this.inItem, required this.value, required this.onChanged});
  Widget _tile((String, String) o, IconData icon, Color tone) {
    final on = value == o.$1;
    return Expanded(
      child: InkWell(
        key: Key('seg-${o.$1}'),
        borderRadius: BorderRadius.circular(16),
        onTap: () => onChanged(o.$1),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 6),
          decoration: BoxDecoration(
              color: on ? tone.withValues(alpha: .08) : null, borderRadius: BorderRadius.circular(16), border: Border.all(color: on ? tone : AppColors.border)),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, size: 16, color: on ? tone : AppColors.muted),
            const SizedBox(width: 7),
            Flexible(
                child: Text(tr(o.$2),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: on ? tone : AppColors.muted))),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Row(children: [
        _tile(outItem, Lucide.circleArrowUp, AppColors.danger),
        const SizedBox(width: 8),
        _tile(inItem, Lucide.circleArrowDown, AppColors.success),
      ]);
}

/// Icon + label left, value right (detail pop-ups).
class IconFact extends StatelessWidget {
  final IconData icon;
  final String label, text;
  const IconFact(this.icon, this.label, this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 14, color: AppColors.muted),
          const SizedBox(width: 6),
          Text(tr(label), style: TextStyle(fontSize: 13, color: AppColors.muted)),
          const SizedBox(width: 12),
          Expanded(child: Text(text, textAlign: TextAlign.right, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500))),
        ]),
      );
}

/// Money in / money out popup head: coloured icon, name, big amount in the middle.
class MoneyHead extends StatelessWidget {
  final String title;
  final String? tag;
  final num amount;
  final bool isIn;
  const MoneyHead(this.title, this.amount, {super.key, required this.isIn, this.tag});
  @override
  Widget build(BuildContext context) {
    final c = isIn ? AppColors.success : AppColors.danger;
    return Column(children: [
      Row(children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(color: c.withValues(alpha: .1), borderRadius: BorderRadius.circular(12)),
          child: Icon(isIn ? Lucide.circleArrowDown : Lucide.circleArrowUp, size: 17, color: c),
        ),
        const SizedBox(width: 9),
        Expanded(
            child: Text(tr(title),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontFamily: UiPrefs.instance.displayFont, fontSize: 18, fontWeight: FontWeight.w700, letterSpacing: -.3))),
        if (tag != null) ...[
          ConstrainedBox(constraints: const BoxConstraints(maxWidth: 120), child: TonePill(tag!, AppColors.foreground)),
          const SizedBox(width: 8)
        ],
        RoundClose(onTap: () => Navigator.maybePop(context)),
      ]),
      const SizedBox(height: 16),
      const SmallCaps('Amount'),
      const SizedBox(height: 4),
      Money(amount, size: 30, color: c, decimals: true),
      const SizedBox(height: 16),
    ]);
  }
}

/// Two columns of small grey label + value (employee info, document info).
class InfoGrid extends StatelessWidget {
  final List<(String, String)> facts;
  const InfoGrid(this.facts, {super.key});
  @override
  Widget build(BuildContext context) => Column(children: [
        for (var i = 0; i < facts.length; i += 2)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final n in [i, i + 1]) ...[
                if (n > i) const SizedBox(width: 14),
                Expanded(
                  child: n >= facts.length
                      ? const SizedBox()
                      : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(tr(facts[n].$1), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                          const SizedBox(height: 2),
                          Text(facts[n].$2, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                        ]),
                ),
              ],
            ]),
          ),
      ]);
}

/// Tick box line: small square, text.
class CheckLine extends StatelessWidget {
  final String text;
  final String? sub;
  final bool value;
  final ValueChanged<bool>? onChanged;
  const CheckLine(this.text, this.value, this.onChanged, {super.key, this.sub});
  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onChanged == null ? null : () => onChanged!(!value),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
          child: Row(children: [
            Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                  color: value ? AppColors.primary.withValues(alpha: onChanged == null ? .4 : 1) : null,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: value ? Colors.transparent : AppColors.muted.withValues(alpha: .6))),
              child: value ? const Icon(Lucide.check, size: 13, color: Colors.white) : null,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(text, style: const TextStyle(fontSize: 14)),
                if (sub != null) Text(sub!, style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ]),
            ),
          ]),
        ),
      );
}

/// Month + amount pop-up of the opening balance; null when closed without saving.
Future<String?> askOpeningBalance(BuildContext context, String monthKey, double current, {String? note}) async {
  final ctl = TextEditingController(text: current == 0 ? '' : '$current');
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => SheetDialog(
      title: Text(tr('Set Opening Balance')),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const FormLabel('Month'),
        TextFormField(initialValue: monthKey.substring(0, 7), enabled: false),
        const SizedBox(height: 14),
        SarField('Amount (SAR)', ctl),
        if (note != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(tr(note), style: TextStyle(fontSize: 12, color: AppColors.muted))),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Cancel'))),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Save'))),
      ],
    ),
  );
  return ok == true ? ctl.text.trim() : null;
}
