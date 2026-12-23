// The web app's popup pieces: entry popup (centred card), detail rows, SAR amounts and the big amount field.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../core/format.dart';
import '../core/i18n.dart';
import '../core/theme.dart';
import 'lucide.dart';
import 'widgets.dart';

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
          TextSpan(text: 'SAR  ', style: TextStyle(fontSize: (size * .62).clamp(9, 12).toDouble(), fontWeight: FontWeight.w500, letterSpacing: .4, color: AppColors.muted)),
          TextSpan(text: signedMoney(value, whole: whole ?? size >= 20, plus: sign), style: TextStyle(fontSize: size, fontWeight: weight, letterSpacing: -.3, color: color ?? AppColors.foreground)),
        ]),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
}

/// Centred entry popup (.entry-popup on the web): title, close button, scrolling rows, buttons at the end.
Future<T?> showEntryPopup<T>(BuildContext context, {required String title, required List<Widget> Function(BuildContext) children, List<Widget> Function(BuildContext)? actions}) => showDialog<T>(
      context: context,
      barrierColor: AppColors.foreground.withValues(alpha: .4),
      builder: (c) => PopupBlur(
        child: Dialog(
          insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24), side: BorderSide(color: Color.lerp(AppColors.border, AppColors.primary, .14)!)),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 416, maxHeight: MediaQuery.sizeOf(c).height * .82),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(child: Text(tr(title), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, letterSpacing: -.3))),
                  RoundClose(onTap: () => Navigator.pop(c)),
                ]),
                const SizedBox(height: 4),
                ...children(c),
                if (actions != null) ...[const SizedBox(height: 12), ...actions(c)],
              ]),
            ),
          ),
        ),
      ),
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
          child: InkWell(customBorder: const CircleBorder(), onTap: onTap, child: SizedBox(width: 36, height: 36, child: Icon(Lucide.x, size: 16, color: AppColors.foreground.withValues(alpha: .7)))),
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
          trailing ?? RoundClose(onTap: () => Navigator.pop(context)),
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
              child: child ?? Text(text ?? '—', textAlign: TextAlign.right, style: TextStyle(fontSize: 13.5, fontWeight: bold ? FontWeight.w700 : FontWeight.w400)),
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
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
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
                child: Text('SAR', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w500, letterSpacing: .4, color: AppColors.primary)),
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
        child: Text(tr(text), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.muted)),
      );
}

/// File box of the web forms: "Choose file  No file chosen".
class FileBox extends StatelessWidget {
  final String? fileName;
  final VoidCallback onTap;
  const FileBox({super.key, required this.fileName, required this.onTap});
  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 13),
          decoration: BoxDecoration(color: AppColors.soft.withValues(alpha: .7), borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
          child: Row(children: [
            Text(tr('Choose file'), style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500)),
            const SizedBox(width: 8),
            Expanded(child: Text(fileName ?? tr('No file chosen'), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15))),
          ]),
        ),
      );
}

/// One line of a ⋮ menu: icon + text.
PopupMenuItem<String> menuItem(String value, IconData icon, String label, {bool primary = false}) => PopupMenuItem(
      value: value,
      height: 42,
      child: Row(children: [Icon(icon, size: 17, color: primary ? AppColors.primary : AppColors.muted), const SizedBox(width: 9), Text(tr(label), style: const TextStyle(fontSize: 14))]),
    );

/// Small grey heading inside a ⋮ menu.
PopupMenuItem<String> menuHeading(String label) => PopupMenuItem(
      enabled: false,
      height: 28,
      child: Text(tr(label).toUpperCase(), style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, letterSpacing: .6, color: AppColors.muted)),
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
        child: Text(name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase(), style: TextStyle(fontSize: size * .4, fontWeight: FontWeight.w800, color: AppColors.primary)),
      );
}
