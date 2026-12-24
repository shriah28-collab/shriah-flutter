part of 'popup.dart';

/// Small form or message in [showDialog]: on a phone every web dialog is a sheet at the bottom with wide buttons.
class SheetDialog extends StatelessWidget {
  final Widget? icon, title, content;
  final List<Widget>? actions;
  const SheetDialog({super.key, this.icon, this.title, this.content, this.actions});
  @override
  Widget build(BuildContext context) {
    final buttons = ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(44, 48)),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))));
    final t = Theme.of(context);
    return UnsavedGuard(
        child: PopupBlur(
      child: AnimatedPadding(
        duration: const Duration(milliseconds: 120),
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom, top: MediaQuery.paddingOf(context).top + 8),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Material(
            color: AppColors.card,
            clipBehavior: Clip.antiAlias,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const SheetHandle(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 2, 14, 4),
                  child: Row(children: [
                    if (icon != null) ...[icon!, const SizedBox(width: 10)],
                    Expanded(
                      child: DefaultTextStyle.merge(
                        style: TextStyle(
                            fontFamily: UiPrefs.instance.displayFont,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -.3,
                            color: AppColors.foreground),
                        child: title ?? const SizedBox.shrink(),
                      ),
                    ),
                    RoundClose(onTap: () => Navigator.maybePop(context)),
                  ]),
                ),
                if (content != null) Flexible(child: Padding(padding: const EdgeInsets.fromLTRB(20, 4, 20, 8), child: content)),
                if (actions?.isNotEmpty ?? false)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                    child: Theme(
                      data: t.copyWith(
                        filledButtonTheme: FilledButtonThemeData(
                          style: buttons
                              .copyWith(backgroundBuilder: UiPrefs.instance.aurora ? gradientLayer(primaryGradient, radius: 18) : null)
                              .merge(t.filledButtonTheme.style),
                        ),
                        textButtonTheme: TextButtonThemeData(
                          style: buttons
                              .copyWith(
                                  side: WidgetStatePropertyAll(BorderSide(color: AppColors.border)),
                                  foregroundColor: WidgetStatePropertyAll(AppColors.foreground))
                              .merge(t.textButtonTheme.style),
                        ),
                        outlinedButtonTheme: OutlinedButtonThemeData(style: buttons.merge(t.outlinedButtonTheme.style)),
                      ),
                      child: Row(children: [
                        for (final (i, a) in actions!.indexed) ...[if (i > 0) const SizedBox(width: 10), Expanded(child: a)],
                      ]),
                    ),
                  ),
                SizedBox(height: 16 + MediaQuery.paddingOf(context).bottom),
              ]),
            ),
          ),
        ),
      ),
    ));
  }
}

/// Small grey capital heading inside cards.
class SmallCaps extends StatelessWidget {
  final String text;
  final Color? color;
  final IconData? icon;
  const SmallCaps(this.text, {super.key, this.color, this.icon});
  @override
  Widget build(BuildContext context) {
    final c = color ?? AppColors.muted;
    final t = Text(tr(text).toUpperCase(),
        maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, letterSpacing: .5, fontWeight: FontWeight.w600, color: c));
    return icon == null ? t : Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 12, color: c), const SizedBox(width: 4), Flexible(child: t)]);
  }
}

/// Bordered box of the web pop-ups (rounded-xl border bg-card p-3) with an optional [title] in small capitals.
class BoxCard extends StatelessWidget {
  final String? title;
  final IconData? icon;
  final List<Widget> children;
  final EdgeInsetsGeometry padding;
  final bool soft;
  const BoxCard({super.key, this.title, this.icon, required this.children, this.padding = const EdgeInsets.all(12), this.soft = false});
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 12),
        padding: padding,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
            color: soft ? AppColors.soft.withValues(alpha: .35) : AppColors.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border)),
        child: Material(
          type: MaterialType.transparency,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (title != null) ...[Align(alignment: AlignmentDirectional.centerStart, child: SmallCaps(title!, icon: icon)), const SizedBox(height: 6)],
            ...children,
          ]),
        ),
      );
}

/// Coloured outline or filled badge ("Due SAR 20.00", "pending").
class TonePill extends StatelessWidget {
  final String text;
  final Color color;
  final bool filled;
  final IconData? icon;
  const TonePill(this.text, this.color, {super.key, this.filled = false, this.icon});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration: BoxDecoration(
            color: filled ? color.withValues(alpha: .15) : null,
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: color.withValues(alpha: filled ? .1 : .4))),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 11, color: color), const SizedBox(width: 3)],
          Flexible(
              child: Text(text,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, height: 1.25, fontWeight: FontWeight.w600, color: color))),
        ]),
      );
}

/// Centred pop-up with a fixed title and fixed buttons; only the middle scrolls. Use inside [showCardPopup].
class CardPopup extends StatelessWidget {
  final Widget title;
  final List<Widget> children;
  final Widget? footer;
  const CardPopup({super.key, required this.title, required this.children, this.footer});
  @override
  Widget build(BuildContext context) {
    final line = BorderSide(color: AppColors.border);
    return UnsavedGuard(
        child: PopupBlur(
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24), side: BorderSide(color: Color.lerp(AppColors.border, AppColors.primary, .14)!)),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 416, maxHeight: MediaQuery.sizeOf(context).height * .86),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
              decoration: BoxDecoration(border: Border(bottom: line)),
              child: Row(children: [
                Expanded(
                    child: DefaultTextStyle.merge(
                        style: TextStyle(
                            fontFamily: UiPrefs.instance.displayFont,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -.3,
                            color: AppColors.foreground),
                        child: title)),
                const SizedBox(width: 8),
                RoundClose(onTap: () => Navigator.maybePop(context)),
              ]),
            ),
            Flexible(
                child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children))),
            if (footer != null)
              Container(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  decoration: BoxDecoration(color: AppColors.soft.withValues(alpha: .25), border: Border(top: line)),
                  child: footer),
          ]),
        ),
      ),
    ));
  }
}

Future<T?> showCardPopup<T>(BuildContext context, WidgetBuilder builder) =>
    showDialog<T>(context: context, barrierColor: AppColors.foreground.withValues(alpha: .4), builder: builder);

/// Drop-down of the web forms. [options] are (value, text).
class SelectBox extends StatelessWidget {
  final String? value;
  final List<(String, String)> options;
  final ValueChanged<String> onChanged;
  final String? hint;
  final Key? fieldKey;
  const SelectBox({super.key, required this.value, required this.options, required this.onChanged, this.hint, this.fieldKey});
  @override
  Widget build(BuildContext context) => KeyedSubtree(
        // The field keeps its own value; start it again when the list or the value changes from outside.
        key: ValueKey('$value|${options.map((o) => o.$1).join(',')}'),
        child: DropdownButtonFormField<String>(
          key: fieldKey,
          isExpanded: true,
          icon: const Icon(Lucide.chevronDown, size: 16),
          initialValue: options.any((o) => o.$1 == value) ? value : null,
          hint: hint == null ? null : Text(tr(hint!), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: AppColors.muted)),
          items: [for (final o in options) DropdownMenuItem(value: o.$1, child: Text(tr(o.$2), maxLines: 1, overflow: TextOverflow.ellipsis))],
          onChanged: (v) => v == null ? null : onChanged(v),
        ),
      );
}

/// Small number card with an icon square (web StatCard).
class IconStat extends StatelessWidget {
  final IconData icon;
  final String label, value;
  final Color? tone;
  const IconStat(this.icon, this.label, this.value, {super.key, this.tone});
  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 390;
    return Panel(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.all(10),
      child: Row(children: [
        if (wide) ...[
          Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(color: tone?.withValues(alpha: .1) ?? AppColors.soft, borderRadius: BorderRadius.circular(12)),
              child: Icon(icon, size: 17, color: tone ?? AppColors.muted)),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SmallCaps(label),
            Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, height: 1.25, fontWeight: FontWeight.w700)),
          ]),
        ),
      ]),
    );
  }
}

/// On/off line of the web forms: text left, switch right, in a thin box.
class SwitchRow extends StatelessWidget {
  final Widget title;
  final Widget? subtitle, secondary;
  final bool value;
  final ValueChanged<bool>? onChanged;
  const SwitchRow({super.key, required this.title, this.subtitle, this.secondary, required this.value, required this.onChanged});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Material(
          color: AppColors.card,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: AppColors.border)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onChanged == null ? null : () => onChanged!(!value),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 6, 4),
              child: Row(children: [
                if (secondary != null) ...[secondary!, const SizedBox(width: 10)],
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    DefaultTextStyle.merge(style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500), child: title),
                    if (subtitle != null) DefaultTextStyle.merge(style: TextStyle(fontSize: 12, color: AppColors.muted), child: subtitle!),
                  ]),
                ),
                const SizedBox(width: 6),
                SizedBox(height: 36, child: Transform.scale(scale: .8, child: Switch(value: value, onChanged: onChanged))),
              ]),
            ),
          ),
        ),
      );
}

/// Round outline filter with a count ("Low (12)").
class CountChip extends StatelessWidget {
  final String label;
  final int count;
  final bool on, dark;
  final Color? tone;
  final VoidCallback onTap;
  const CountChip(this.label, this.count, {super.key, required this.on, required this.onTap, this.tone, this.dark = false});
  @override
  Widget build(BuildContext context) {
    final bg = dark ? AppColors.foreground : AppColors.primary;
    final c = on ? (dark ? AppColors.background : Colors.white) : tone;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        margin: const EdgeInsetsDirectional.only(end: 6),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration:
            BoxDecoration(color: on ? bg : AppColors.card, borderRadius: BorderRadius.circular(99), border: Border.all(color: on ? bg : AppColors.border)),
        child: Text.rich(TextSpan(style: TextStyle(fontSize: 12, fontWeight: dark ? FontWeight.w600 : FontWeight.w500, color: c), children: [
          TextSpan(text: '${tr(label)} '),
          TextSpan(text: '($count)', style: TextStyle(color: (c ?? AppColors.foreground).withValues(alpha: .7)))
        ])),
      ),
    );
  }
}

/// Row of equally wide choices. [solid]: gradient when chosen (payment type), otherwise tinted (filters).
class EqualChoices extends StatelessWidget {
  final List<(String, String)> items;
  final String value;
  final ValueChanged<String> onChanged;
  final bool solid;
  final int perRow;
  final String keyPrefix;
  const EqualChoices(
      {super.key, required this.items, required this.value, required this.onChanged, this.solid = false, this.perRow = 4, this.keyPrefix = 'choice-'});
  @override
  Widget build(BuildContext context) => Column(children: [
        for (var i = 0; i < items.length; i += perRow)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 6),
            child: Row(children: [
              for (final (n, x) in items.skip(i).take(perRow).indexed) ...[
                if (n > 0) const SizedBox(width: 6),
                Expanded(
                  child: GestureDetector(
                    key: Key('$keyPrefix${x.$1}'),
                    onTap: () => onChanged(x.$1),
                    child: Container(
                      height: 37,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        gradient: solid && value == x.$1 && UiPrefs.instance.aurora ? primaryGradient() : null,
                        color: value != x.$1
                            ? AppColors.card
                            : solid
                                ? (UiPrefs.instance.aurora ? null : AppColors.primary)
                                : AppColors.primary.withValues(alpha: .1),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: value == x.$1 ? AppColors.primary : AppColors.border),
                      ),
                      child: Text(tr(x.$2),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: value != x.$1
                                  ? AppColors.muted
                                  : solid
                                      ? Colors.white
                                      : AppColors.primary)),
                    ),
                  ),
                ),
              ],
            ]),
          ),
      ]);
}

/// Three numbers side by side in one tinted strip.
class NumberStrip extends StatelessWidget {
  final List<(String, String)> cells;
  final Color? color;
  const NumberStrip(this.cells, {super.key, this.color});
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
        decoration: BoxDecoration(color: (color ?? AppColors.primary).withValues(alpha: .1), borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          for (final c in cells)
            Expanded(
              child: Column(children: [
                Text(tr(c.$1), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                Text(c.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color)),
              ]),
            ),
        ]),
      );
}

/// Label left, value right, line after line (the web's details lists).
class FactList extends StatelessWidget {
  final List<(String, String)> facts;
  final double size;
  const FactList(this.facts, {super.key, this.size = 13});
  @override
  Widget build(BuildContext context) => Column(children: [
        for (final f in facts)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr(f.$1), style: TextStyle(fontSize: size, color: AppColors.muted)),
              const SizedBox(width: 12),
              Expanded(child: Text(f.$2, textAlign: TextAlign.right, style: TextStyle(fontSize: size, fontWeight: FontWeight.w500))),
            ]),
          ),
      ]);
}

typedef PickOption = ({String value, String label, String? sub, String search});

/// Field that opens a searchable list from the bottom.
class PickField extends StatelessWidget {
  final String title;
  final String? value;
  final String hint;
  final List<PickOption> options;
  final ValueChanged<String> onChanged;
  final bool small;
  const PickField({super.key, required this.title, required this.value, required this.options, required this.onChanged, this.hint = '', this.small = false});

  @override
  Widget build(BuildContext context) {
    final now = options.where((o) => o.value == value).firstOrNull;
    return InkWell(
      borderRadius: BorderRadius.circular(small ? 12 : 14),
      onTap: () async {
        final v = await showSheet<String>(context, (_) => _PickList(title, options, value));
        if (v != null) onChanged(v);
      },
      child: Container(
        height: small ? 34 : 46,
        padding: EdgeInsets.symmetric(horizontal: small ? 9 : 13),
        decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(small ? 12 : 14), border: Border.all(color: AppColors.border)),
        child: Row(children: [
          Expanded(
              child: Text(now?.label ?? tr(hint),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: small ? 12 : 14.5, fontWeight: small ? FontWeight.w600 : FontWeight.w500, color: now == null ? AppColors.muted : null))),
          Icon(Lucide.chevronDown, size: 15, color: AppColors.muted),
        ]),
      ),
    );
  }
}
