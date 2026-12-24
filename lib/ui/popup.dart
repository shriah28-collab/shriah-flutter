// The web app's popup pieces: entry popup (centred card), detail rows, SAR amounts and the big amount field.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:intl/intl.dart';

import '../core/format.dart';
import '../core/i18n.dart';
import '../core/theme.dart';
import 'lucide.dart';
import 'unsaved.dart';
import 'widgets.dart';
import '../core/num_input.dart';

final _whole = NumberFormat('#,##0'), _two = NumberFormat('#,##0.00');

/// Number the way sar-amount.tsx writes it: "+2,789" / "−2,789.00".
String signedMoney(dynamic value, {bool whole = false, bool plus = true}) {
  final n = toNum(value).toDouble();
  return '${n > 0 && plus ? '+' : n < 0 ? '−' : ''}${(whole ? _whole : _two).format(n.abs())}';
}

/// SARAmount: small grey SAR + bold number. Big sizes show whole numbers (web rule).
class SarText extends StatelessWidget {
  final dynamic value;
  final double size;
  final bool? whole;
  final bool sign;
  final Color? color;
  final FontWeight weight;
  const SarText(this.value, {super.key, this.size = 16, this.whole, this.sign = false, this.color, this.weight = FontWeight.w700});
  @override
  Widget build(BuildContext context) => Text.rich(
        TextSpan(children: [
          TextSpan(
              text: 'SAR  ',
              style: TextStyle(fontSize: (size * .62).clamp(9, 12).toDouble(), fontWeight: FontWeight.w500, letterSpacing: .4, color: AppColors.muted)),
          TextSpan(
              text: signedMoney(value, whole: whole ?? false, plus: sign),
              style: TextStyle(fontSize: size, fontWeight: weight, letterSpacing: -.3, color: color ?? AppColors.foreground)),
        ]),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
}

/// Centred entry popup (.entry-popup on the web): title, close button, scrolling rows, buttons at the end.
Future<T?> showEntryPopup<T>(BuildContext context,
        {required String title, required List<Widget> Function(BuildContext) children, List<Widget> Function(BuildContext)? actions}) =>
    showDialog<T>(
      context: context,
      barrierColor: AppColors.foreground.withValues(alpha: .4),
      builder: (c) => UnsavedGuard(
          child: PopupBlur(
        child: Dialog(
          insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
          clipBehavior: Clip.antiAlias,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(24), side: BorderSide(color: Color.lerp(AppColors.border, AppColors.primary, .14)!)),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 416, maxHeight: MediaQuery.sizeOf(c).height * .82),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(child: Text(tr(title), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, letterSpacing: -.3))),
                  RoundClose(onTap: () => Navigator.maybePop(c)),
                ]),
                const SizedBox(height: 4),
                ...children(c),
                if (actions != null) ...[const SizedBox(height: 12), ...actions(c)],
              ]),
            ),
          ),
        ),
      )),
    );

/// Round grey ✕ of every web popup.
class RoundClose extends StatelessWidget {
  final VoidCallback onTap;
  const RoundClose({super.key, required this.onTap});
  @override
  Widget build(BuildContext context) => Tooltip(
        message: tr('Close'),
        child: Material(
          color: AppColors.soft.withValues(alpha: .7),
          shape: CircleBorder(side: BorderSide(color: AppColors.border.withValues(alpha: .6))),
          child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: SizedBox(width: 44, height: 44, child: Icon(Lucide.x, size: 18, color: AppColors.foreground.withValues(alpha: .7)))),
        ),
      );
}

/// Title row of a bottom-sheet popup: icon, title, small line under it, ✕.
class PopupTitle extends StatelessWidget {
  final String title;
  final String? subtitle;
  final IconData? icon;
  final Widget? trailing;
  const PopupTitle(this.title, {super.key, this.subtitle, this.icon, this.trailing});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(20, 4, 14, 12),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border.withValues(alpha: .6)))),
        child: Row(children: [
          if (icon != null) ...[Icon(icon, size: 18, color: AppColors.primary), const SizedBox(width: 8)],
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr(title), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, letterSpacing: -.3)),
              if (subtitle != null) Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.muted)),
            ]),
          ),
          trailing ?? RoundClose(onTap: () => Navigator.maybePop(context)),
        ]),
      );
}

/// "DATE ........ 2026-12-01" with a thin line under it.
class PopRow extends StatelessWidget {
  final String label;
  final String? text;
  final Widget? child;
  final bool bold;
  const PopRow(this.label, this.text, {super.key, this.child, this.bold = false});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 6),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border.withValues(alpha: .6)))),
        child: Row(children: [
          Text(tr(label).toUpperCase(), style: TextStyle(fontSize: 12, letterSpacing: .4, color: AppColors.muted)),
          const SizedBox(width: 12),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child:
                  child ?? Text(text ?? '—', textAlign: TextAlign.right, style: TextStyle(fontSize: 14, fontWeight: bold ? FontWeight.w700 : FontWeight.w400)),
            ),
          ),
        ]),
      );
}

/// Soft primary tint box (bg-primary/5 strips in the forms and popups).
BoxDecoration tintBox({double radius = 16}) => BoxDecoration(
      gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [
        Color.alphaBlend(AppColors.primary.withValues(alpha: .12), AppColors.card),
        Color.alphaBlend(AppColors.primaryGlow.withValues(alpha: .10), AppColors.card),
      ]),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: AppColors.primary.withValues(alpha: .25)),
    );

/// AmountField: label, then a filled box with a small SAR tag and a big number.
class SarField extends StatelessWidget {
  final String label;
  final TextEditingController controller;
  final bool big;
  final Key? fieldKey;
  const SarField(this.label, this.controller, {super.key, this.big = false, this.fieldKey});
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        FormLabel(label),
        TextField(
          key: fieldKey,
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: numInput,
          style: TextStyle(fontSize: big ? 24 : 20, fontWeight: FontWeight.w700, letterSpacing: -.3),
          decoration: InputDecoration(
            hintText: '0.00',
            contentPadding: EdgeInsets.fromLTRB(0, big ? 13 : 10, 12, big ? 13 : 10),
            prefixIconConstraints: const BoxConstraints(),
            prefixIcon: Padding(
              padding: const EdgeInsets.only(left: 10, right: 8),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(8)),
                child: Text('SAR', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, letterSpacing: .4, color: AppColors.primary)),
              ),
            ),
          ),
        ),
      ]);
}

/// Label above a form field in a popup.
class FormLabel extends StatelessWidget {
  final String text;
  const FormLabel(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 5),
        child:
            Text(tr(text), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.muted)),
      );
}

/// File box of the web forms: "Choose file  No file chosen".
class FileBox extends StatelessWidget {
  final String? fileName;
  final VoidCallback onTap;
  const FileBox({super.key, required this.fileName, required this.onTap});
  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 13),
          decoration:
              BoxDecoration(color: AppColors.soft.withValues(alpha: .7), borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
          child: Row(children: [
            Text(tr('Choose file'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
            const SizedBox(width: 8),
            Expanded(child: Text(fileName ?? tr('No file chosen'), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15))),
          ]),
        ),
      );
}

/// One line of a ⋮ menu: icon + text.
PopupMenuItem<String> menuItem(String value, IconData icon, String label, {bool primary = false, bool danger = false, bool enabled = true}) => PopupMenuItem(
      value: value,
      enabled: enabled,
      height: 42,
      child: Row(children: [
        Icon(icon,
            size: 17,
            color: danger
                ? AppColors.danger
                : primary
                    ? AppColors.primary
                    : AppColors.muted),
        const SizedBox(width: 9),
        Flexible(child: Text(tr(label), style: TextStyle(fontSize: 14, color: danger ? AppColors.danger : null))),
      ]),
    );

/// Small grey heading inside a ⋮ menu.
PopupMenuItem<String> menuHeading(String label) => PopupMenuItem(
      enabled: false,
      height: 28,
      child: Text(tr(label).toUpperCase(), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: .6, color: AppColors.muted)),
    );

/// Round tint with the first letter of a name.
class InitialCircle extends StatelessWidget {
  final String name;
  final double size;
  const InitialCircle(this.name, {super.key, this.size = 40});
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.primary.withValues(alpha: .14)),
        child: Text(name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase(),
            style: TextStyle(fontSize: size * .4, fontWeight: FontWeight.w800, color: AppColors.primary)),
      );
}

/// Label above a field, the way every web form is built. Leaves room above itself, so fields can simply follow each other.
class Labeled extends StatelessWidget {
  final String? label;
  final Widget child;
  const Labeled(this.label, {super.key, required this.child});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: label == null
            ? child
            : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [FormLabel(label!), child]),
      );
}

/// Filter / choice pill: gradient when chosen, plain card with a border when not.
class ChoicePill extends StatelessWidget {
  final Widget label;
  final Widget? avatar;
  final bool selected;
  final ValueChanged<bool>? onSelected;
  const ChoicePill({super.key, this.avatar, required this.label, required this.selected, this.onSelected});
  @override
  Widget build(BuildContext context) {
    final aurora = UiPrefs.instance.aurora;
    return Opacity(
      opacity: onSelected == null ? .5 : 1,
      child: GestureDetector(
        onTap: onSelected == null ? null : () => onSelected!(!selected),
        behavior: HitTestBehavior.opaque,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 2),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          decoration: BoxDecoration(
            gradient: selected && aurora ? primaryGradient() : null,
            color: selected ? (aurora ? null : AppColors.primary) : AppColors.card,
            borderRadius: BorderRadius.circular(aurora ? 13 : 99),
            border: Border.all(color: selected ? Colors.transparent : AppColors.border),
            boxShadow:
                selected ? [BoxShadow(color: AppColors.primary.withValues(alpha: .3), blurRadius: 10, spreadRadius: -4, offset: const Offset(0, 4))] : null,
          ),
          child: DefaultTextStyle.merge(
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, height: 1.2, fontWeight: FontWeight.w600, color: selected ? Colors.white : AppColors.muted),
            child: IconTheme.merge(
                data: IconThemeData(size: 14, color: selected ? Colors.white : AppColors.muted),
                child: avatar == null ? label : Row(mainAxisSize: MainAxisSize.min, children: [avatar!, const SizedBox(width: 5), Flexible(child: label)])),
          ),
        ),
      ),
    );
  }
}

class _InSheet extends InheritedWidget {
  const _InSheet({required super.child});
  static bool of(BuildContext context) => context.getInheritedWidgetOfExactType<_InSheet>() != null;
  @override
  bool updateShouldNotify(_InSheet oldWidget) => false;
}

/// Makes the pop-up only as high as its form needs, up to [max], like the web's pop-ups.
/// Only when the form's own list starts right under the title bar: pages with fixed parts above a list keep the full height.
class _FitHeight extends StatefulWidget {
  final double max;
  final Widget child;
  const _FitHeight({required this.max, required this.child});
  @override
  State<_FitHeight> createState() => _FitHeightState();
}

class _FitHeightState extends State<_FitHeight> {
  double? height;

  @override
  void initState() {
    super.initState();
    _watch();
  }

  final _since = Stopwatch()..start();
  Timer? _late;
  bool _first = true;

  // Follows parts of the form that open or close. Measuring goes through the whole form, so while it is moving
  // (scrolling, opening) that happens at most ten times a second, and once more when it stands still.
  void _watch() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_first || _since.elapsedMilliseconds >= 100) {
          _first = false;
          _measure();
        } else {
          _late ??= Timer(const Duration(milliseconds: 100), _measure);
        }
        _watch();
      });

  void _measure() {
    _late?.cancel();
    _late = null;
    if (!mounted) return;
    _since.reset();
    final want = _wanted();
    if (want != height && (want == null || height == null || (want - height!).abs() > 1)) setState(() => height = want);
  }

  @override
  void dispose() {
    _late?.cancel();
    super.dispose();
  }

  double? _wanted() {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return height;
    final list = _firstList(box);
    if (list == null || !list.hasSize) return null;
    final top = list.localToGlobal(Offset.zero, ancestor: box).dy;
    if ((top - SheetBar.height).abs() > 2) return null;
    final content = _contentHeight(list);
    if (content == null) return null;
    // A scroll view shorter than the room it gets says nothing about the buttons under it, so those are measured on their own.
    var bar = 0.0;
    RenderObject body = list;
    while (body.parent != null && body.parent is! RenderCustomMultiChildLayoutBox) {
      body = body.parent!;
    }
    final page = body.parent;
    if (page is! RenderCustomMultiChildLayoutBox || body is! RenderBox) return null;
    final below = body.size.height - (list.localToGlobal(Offset.zero, ancestor: body).dy + list.size.height);
    page.visitChildren((c) {
      if (c == body || c is! RenderBox) return;
      final y = (c.parentData as MultiChildLayoutParentData).offset.dy;
      if (y > 0 && (y + c.size.height - page.size.height).abs() < 1) bar = c.size.height;
    });
    return (top + content + below + bar).clamp(180.0, widget.max);
  }

  RenderBox? _firstList(RenderObject r) {
    RenderBox? found;
    r.visitChildren((c) {
      if (found != null) return;
      if (c is RenderAbstractViewport && c is RenderBox) {
        found = c as RenderBox;
      } else {
        found = _firstList(c);
      }
    });
    return found;
  }

  double? _contentHeight(RenderBox list) {
    if (list is RenderViewportBase) {
      if (list.axis != Axis.vertical) return null;
      var sum = 0.0;
      list.visitChildren((c) => sum += c is RenderSliver ? c.geometry?.scrollExtent ?? 0 : 0);
      return sum;
    }
    RenderBox? child;
    list.visitChildren((c) => child ??= c is RenderBox ? c : null);
    return child?.size.height;
  }

  @override
  Widget build(BuildContext context) => SizedBox(height: height ?? widget.max, child: widget.child);
}

/// Opens a whole form (a Scaffold with a [SheetBar]) as the pop-up the web shows on a phone.
Future<T?> pushSheet<T>(BuildContext context, WidgetBuilder builder) => showSheet<T>(
      context,
      (c) => _FitHeight(
        max: MediaQuery.sizeOf(c).height * .92,
        child: _InSheet(
          // The sheet already sits above the keyboard, so the form inside must not shrink for it again.
          child: MediaQuery(
            data: MediaQuery.of(c).removeViewInsets(removeBottom: true).removePadding(removeTop: true),
            child: Theme(data: Theme.of(c).copyWith(scaffoldBackgroundColor: AppColors.card), child: Builder(builder: builder)),
          ),
        ),
      ),
      drag: false,
    );

/// Title bar of a form or inner page: pop-up title with ✕ inside [pushSheet], normal bar with a back arrow otherwise.
class SheetBar extends StatelessWidget implements PreferredSizeWidget {
  final Widget title;
  final List<Widget>? actions;
  const SheetBar({super.key, required this.title, this.actions});
  static const double height = 56;
  @override
  Size get preferredSize => const Size.fromHeight(height);
  @override
  Widget build(BuildContext context) {
    if (!_InSheet.of(context))
      return AppBar(
          title: title,
          actions: actions,
          leading: IconButton(tooltip: tr('Back'), icon: const Icon(Lucide.arrowLeft, size: 20), onPressed: () => Navigator.maybePop(context)));
    return Container(
      height: 56,
      padding: const EdgeInsets.fromLTRB(20, 0, 14, 8),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border.withValues(alpha: .6)))),
      child: Row(children: [
        Expanded(
          child: DefaultTextStyle.merge(
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style:
                TextStyle(fontFamily: UiPrefs.instance.displayFont, fontSize: 18, fontWeight: FontWeight.w700, letterSpacing: -.3, color: AppColors.foreground),
            child: title,
          ),
        ),
        ...?actions,
        const SizedBox(width: 6),
        RoundClose(onTap: () => Navigator.maybePop(context)),
      ]),
    );
  }
}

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
            if (list.isEmpty)
              return Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(tr('No matching results'), textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: AppColors.muted)));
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
