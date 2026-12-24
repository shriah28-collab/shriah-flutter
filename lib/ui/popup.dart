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

part 'popup_sheet_dialog.dart';
part 'popup_pick_list.dart';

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
    if (!_InSheet.of(context)) {
      return AppBar(
          title: title,
          actions: actions,
          leading: IconButton(tooltip: tr('Back'), icon: const Icon(Lucide.arrowLeft, size: 20), onPressed: () => Navigator.maybePop(context)));
    }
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
