import 'dart:math';

import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/i18n.dart';
import '../core/theme.dart';
import '../core/log.dart';
import '../core/offline.dart';

final messengerKey = GlobalKey<ScaffoldMessengerState>();

void toast(String msg, {bool error = false}) {
  // A form that just saved without internet says "Saved"; tell the truth: it waits on the phone.
  if (!error && OfflineQueue.instance.justSavedOffline) {
    OfflineQueue.instance.lastQueuedOffline = null;
    msg = 'No internet: saved on this phone. It will be sent automatically when the internet returns.';
  }
  messengerKey.currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(tr(msg)),
      behavior: SnackBarBehavior.floating,
      // It lies over the buttons at the bottom of a page, so good news leaves quickly.
      duration: Duration(seconds: error || msg.length > 60 ? 4 : 2),
      backgroundColor: error ? AppColors.danger : AppColors.foreground,
    ));
}

/// Friendly text for database errors (port of src/lib/permission-warning.tsx idea).
String friendlyError(Object e) {
  final s = e.toString();
  if (s.contains('42501') || s.toLowerCase().contains('permission') || s.contains('row-level security')) {
    return tr("You don't have permission to do this.");
  }
  final m = RegExp(r'message: ([^,]+)').firstMatch(s);
  return m != null ? m.group(1)!.trim() : s.replaceFirst('Exception: ', '');
}

void toastError(Object e) => toast(friendlyError(e), error: true);

/// After saved offline entries were sent (or rejected) by the server.
void announceOfflineSync(int sent, int failed) {
  if (failed > 0) {
    toast('$failed ${tr(failed == 1 ? 'offline entry was rejected by the server.' : 'offline entries were rejected by the server.')} ${tr('Tap the red badge to review.')}', error: true);
  } else if (sent > 0) {
    toast('$sent ${tr(sent == 1 ? 'offline entry was sent to the server' : 'offline entries were sent to the server')}');
  }
}

class Loading extends StatelessWidget {
  const Loading({super.key});
  @override
  Widget build(BuildContext context) => const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()));
}

class EmptyState extends StatelessWidget {
  final String text;
  final IconData icon;
  const EmptyState(this.text, {super.key, this.icon = Icons.inbox_outlined});
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 40, color: AppColors.muted),
            const SizedBox(height: 8),
            Text(tr(text), textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted)),
          ]),
        ),
      );
}

class ErrorView extends StatelessWidget {
  final Object error;
  final VoidCallback? onRetry;
  const ErrorView(this.error, {super.key, this.onRetry});
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.error_outline, color: AppColors.danger, size: 36),
            const SizedBox(height: 8),
            Text(friendlyError(error), textAlign: TextAlign.center),
            if (onRetry != null) ...[
              const SizedBox(height: 12),
              OutlinedButton(onPressed: onRetry, child: Text(tr('Retry'))),
            ],
          ]),
        ),
      );
}

/// Loads data with a Future and shows loading / error / content.
class AsyncBody<T> extends StatefulWidget {
  final Future<T> Function() load;
  final Widget Function(BuildContext, T, Future<void> Function() reload) builder;
  /// Shown while the first load runs, so a list stays on screen instead of flashing a spinner.
  final T? initialData;
  const AsyncBody({super.key, required this.load, required this.builder, this.initialData});
  @override
  State<AsyncBody<T>> createState() => AsyncBodyState<T>();
}

class AsyncBodyState<T> extends State<AsyncBody<T>> {
  late Future<T> _future;
  @override
  void initState() {
    super.initState();
    _future = widget.load();
  }

  Future<void> reload() async {
    final f = widget.load();
    setState(() {
      _future = f;
    });
    try {
      await f;
    } catch (e, st) {
      logError('widgets:99', e, st);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            if (snap.hasData) return widget.builder(context, snap.data as T, reload);
            if (widget.initialData != null) return widget.builder(context, widget.initialData as T, reload);
            return const Loading();
          }
          if (snap.hasError) return ErrorView(snap.error!, onRetry: reload);
          return RefreshIndicator(onRefresh: reload, child: widget.builder(context, snap.data as T, reload));
        },
      );
}

/// White card used everywhere on the web (rounded-2xl, 1px border, --shadow-soft).
class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  final Gradient? gradient;
  final Color? borderColor;
  final EdgeInsetsGeometry margin;
  const Panel({super.key, required this.child, this.padding = const EdgeInsets.all(14), this.onTap, this.color, this.gradient, this.borderColor, this.margin = const EdgeInsets.symmetric(vertical: 5)});
  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(UiPrefs.instance.radius - 2);
    return Padding(
      padding: margin,
      child: Container(
        decoration: BoxDecoration(
          color: gradient == null ? (color ?? AppColors.card) : null,
          gradient: gradient,
          borderRadius: r,
          border: Border.all(color: borderColor ?? AppColors.border.withValues(alpha: .7)),
          boxShadow: softShadow(),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(borderRadius: r, onTap: onTap, child: Padding(padding: padding, child: child)),
        ),
      ),
    );
  }
}

/// "01  COMPANY FOUNDATION ———" section header.
class Eyebrow extends StatelessWidget {
  final String? number;
  final String title;
  final Widget? trailing;
  const Eyebrow(this.title, {super.key, this.number, this.trailing});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 14, 2, 6),
        child: Row(children: [
          if (number != null) ...[
            Text(number!, style: TextStyle(fontFamily: 'monospace', fontSize: 9.5, color: AppColors.muted.withValues(alpha: .8))),
            const SizedBox(width: 6),
          ],
          // The title keeps its full width; the line only fills what is left.
          ConstrainedBox(constraints: BoxConstraints(maxWidth: max(80, MediaQuery.sizeOf(context).width - (trailing == null ? 110 : 210))), child: Text(tr(title).toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, letterSpacing: .6, fontWeight: FontWeight.w700, color: AppColors.muted))),
          const SizedBox(width: 8),
          Expanded(child: Container(height: 1, color: AppColors.border.withValues(alpha: .8))),
          if (trailing != null) ...[const SizedBox(width: 6), trailing!],
        ]),
      );
}

/// "SAR 86,362" — small muted currency, bold figure.
class Money extends StatelessWidget {
  final dynamic value;
  final double size;
  final Color? color;
  final bool decimals;
  final FontWeight weight;
  const Money(this.value, {super.key, this.size = 22, this.color, this.decimals = false, this.weight = FontWeight.w800});
  @override
  Widget build(BuildContext context) {
    final v = toNum(value);
    final txt = sar(v, decimals: decimals).replaceFirst('SAR ', '').replaceFirst('SAR', '').trim();
    return Text.rich(
      TextSpan(children: [
        TextSpan(text: 'SAR ', style: TextStyle(fontSize: (size * .5).clamp(9, 13).toDouble(), fontWeight: FontWeight.w500, color: AppColors.muted)),
        TextSpan(text: txt, style: TextStyle(fontSize: size, fontWeight: weight, letterSpacing: -.4, color: color ?? (v < 0 ? AppColors.danger : AppColors.foreground))),
      ]),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// Small round icon badge (bg-muted / bg-primary/10).
class IconTile extends StatelessWidget {
  final IconData icon;
  final Color? color, bg;
  final double size;
  const IconTile(this.icon, {super.key, this.color, this.bg, this.size = 28});
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(shape: BoxShape.circle, color: bg ?? AppColors.soft),
        child: Icon(icon, size: size * .52, color: color ?? AppColors.muted),
      );
}

/// Primary gradient button (bg-primary in the New UI).
class GradientButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final double height;
  const GradientButton(this.label, {super.key, this.icon, this.onPressed, this.height = 42});
  @override
  Widget build(BuildContext context) => Opacity(
        opacity: onPressed == null ? .55 : 1,
        child: Container(
          height: height,
          decoration: BoxDecoration(gradient: primaryGradient(), borderRadius: BorderRadius.circular(12), boxShadow: [BoxShadow(color: AppColors.primary.withValues(alpha: .35), blurRadius: 30, spreadRadius: -10, offset: const Offset(0, 10))]),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: onPressed,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                if (icon != null) ...[Icon(icon, size: 17, color: Colors.white), const SizedBox(width: 6)],
                Flexible(child: Text(tr(label), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13.5))),
              ]),
            ),
          ),
        ),
      );
}

final _numbered = RegExp(r'^(\d+\w?)\s*·\s*(.+)$');

class SectionCard extends StatelessWidget {
  final String? title;
  final Widget child;
  final Widget? trailing;
  final EdgeInsets padding;
  const SectionCard({super.key, this.title, required this.child, this.trailing, this.padding = const EdgeInsets.all(14)});
  @override
  Widget build(BuildContext context) {
    final m = title == null ? null : _numbered.firstMatch(title!);
    if (m != null) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Eyebrow(m.group(2)!, number: m.group(1)!.padLeft(2, '0'), trailing: trailing),
        Panel(padding: padding, child: child),
      ]);
    }
    return Panel(
      padding: padding,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              Expanded(child: Text(tr(title!).toUpperCase(), style: TextStyle(fontSize: 11, letterSpacing: .7, color: AppColors.muted, fontWeight: FontWeight.w700))),
              if (trailing != null) trailing!,
            ]),
          ),
        child,
      ]),
    );
  }
}

class StatTile extends StatelessWidget {
  final String label;
  final dynamic value;
  final bool money;
  final IconData? icon;
  final Color? color;
  final VoidCallback? onTap;
  const StatTile(this.label, this.value, {super.key, this.money = true, this.icon, this.color, this.onTap});
  @override
  Widget build(BuildContext context) => Panel(
        onTap: onTap,
        margin: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
        padding: EdgeInsets.symmetric(horizontal: 12, vertical: icon != null ? 12 : 10),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            if (icon != null) ...[IconTile(icon!), const SizedBox(width: 8)],
            Expanded(child: Text(tr(label).toUpperCase(), style: TextStyle(fontSize: 10.5, letterSpacing: .5, fontWeight: FontWeight.w600, color: AppColors.muted), maxLines: 1, overflow: TextOverflow.ellipsis)),
            if (onTap != null && icon != null) Icon(Icons.chevron_right, size: 18, color: AppColors.muted),
          ]),
          SizedBox(height: icon != null ? 10 : 5),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: money
                ? Money(value, size: icon != null ? 22 : 16, color: color)
                : Text('$value', maxLines: 1, style: TextStyle(fontSize: icon != null ? 22 : 16, fontWeight: FontWeight.w800, color: color ?? AppColors.foreground)),
          ),
        ]),
      );
}

class KV extends StatelessWidget {
  final String k;
  final String v;
  final bool bold;
  final Color? color;
  const KV(this.k, this.v, {super.key, this.bold = false, this.color});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Expanded(child: Text(tr(k), style: TextStyle(color: bold ? AppColors.foreground : AppColors.muted, fontWeight: bold ? FontWeight.w600 : FontWeight.normal))),
          const SizedBox(width: 8),
          Expanded(child: Text(v, textAlign: TextAlign.right, style: TextStyle(fontWeight: bold ? FontWeight.w700 : FontWeight.w500, color: color))),
        ]),
      );
}

Future<bool> confirm(BuildContext context, String title, {String? message, String ok = 'Confirm', bool danger = false}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(tr(title)),
      content: message == null ? null : Text(tr(message)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel'))),
        FilledButton(
          style: danger ? FilledButton.styleFrom(backgroundColor: AppColors.danger) : null,
          onPressed: () => Navigator.pop(c, true),
          child: Text(tr(ok)),
        ),
      ],
    ),
  );
  return r == true;
}

Future<String?> promptText(BuildContext context, String title, {String? hint, String initial = '', bool required = true}) async {
  final ctl = TextEditingController(text: initial);
  final r = await showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(tr(title)),
      content: TextField(controller: ctl, autofocus: true, decoration: InputDecoration(hintText: hint == null ? null : tr(hint)), maxLines: 3, minLines: 1),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Cancel'))),
        FilledButton(
          onPressed: () {
            if (required && ctl.text.trim().isEmpty) return;
            Navigator.pop(c, ctl.text.trim());
          },
          child: Text(tr('OK')),
        ),
      ],
    ),
  );
  return r;
}

Future<DateTime?> pickDate(BuildContext context, DateTime initial) => showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );

/// Bottom sheet that fits phones (max 92% height, scrolls).
Future<T?> showSheet<T>(BuildContext context, Widget Function(BuildContext) builder) => showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (c) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.92),
        child: Padding(padding: EdgeInsets.only(bottom: MediaQuery.of(c).viewInsets.bottom), child: builder(c)),
      ),
    );

class FieldLabel extends StatelessWidget {
  final String text;
  const FieldLabel(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 4, top: 8),
        child: Text(tr(text), style: TextStyle(fontSize: 12, color: AppColors.muted)),
      );
}

class Pill extends StatelessWidget {
  final String text;
  final Color? _color;
  Color get color => _color ?? AppColors.primary;
  const Pill(this.text, {super.key, Color? color}) : _color = color;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(999)),
        child: Text(tr(text), style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w600)),
      );
}

/// setState that is ignored once the widget has left the screen (async callbacks).
extension SafeSet on State {
  // ignore: invalid_use_of_protected_member
  void safeSet(VoidCallback f) {
    if (mounted) {
      // ignore: invalid_use_of_protected_member
      setState(f);
    }
  }
}


/// Dashed outline box (border-dashed) for "Add …" rows.
class DottedBox extends StatelessWidget {
  final Widget child;
  const DottedBox({super.key, required this.child});
  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _DashPainter(AppColors.border),
        child: Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: child),
      );
}

class _DashPainter extends CustomPainter {
  final Color color;
  _DashPainter(this.color);
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final path = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(12)));
    for (final m in path.computeMetrics()) {
      for (double d = 0; d < m.length; d += 7) {
        canvas.drawPath(m.extractPath(d, d + 4), p);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashPainter old) => old.color != color;
}


/// Segmented period control (bg-muted track, white active pill).
class SegmentTabs extends StatelessWidget {
  final List<List<String>> items;
  final String value;
  final ValueChanged<String> onChanged;
  final String keyPrefix;
  const SegmentTabs({super.key, required this.items, required this.value, required this.onChanged, this.keyPrefix = 'seg-'});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(16)),
        child: Row(children: [
          for (final o in items)
            Expanded(
              child: GestureDetector(
                key: Key('$keyPrefix${o[0]}'),
                onTap: () => onChanged(o[0]),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  height: 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: value == o[0] ? AppColors.card : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: value == o[0] ? const [BoxShadow(color: Color(0x2E140A3C), blurRadius: 3, offset: Offset(0, 1))] : null,
                  ),
                  child: Text(tr(o[1]), maxLines: 1, overflow: TextOverflow.fade, softWrap: false, style: TextStyle(fontSize: items.length > 4 && MediaQuery.sizeOf(context).width < 380 ? 10 : 12, fontWeight: value == o[0] ? FontWeight.w600 : FontWeight.w500, color: value == o[0] ? AppColors.primary : AppColors.muted)),
                ),
              ),
            ),
        ]),
      );
}

/// Round gradient floating button (Shop cart / quick add).
class RoundFab extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  const RoundFab({super.key, required this.icon, required this.tooltip, required this.onPressed});
  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(shape: BoxShape.circle, gradient: primaryGradient(), boxShadow: [BoxShadow(color: AppColors.primary.withValues(alpha: .45), blurRadius: 24, spreadRadius: -6, offset: const Offset(0, 8))]),
          child: Material(type: MaterialType.transparency, child: InkWell(customBorder: const CircleBorder(), onTap: onPressed, child: Icon(icon, color: Colors.white, size: 24))),
        ),
      );
}


/// Big icon tabs inside a card (Reports: All / Shop / Transaction / Employee).
class IconTabCard extends StatelessWidget {
  final List<(String, String, IconData)> items;
  final String value;
  final ValueChanged<String> onChanged;
  const IconTabCard({super.key, required this.items, required this.value, required this.onChanged});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(color: AppColors.soft.withValues(alpha: .6), borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.border.withValues(alpha: .6))),
        child: Row(children: [
          for (final it in items)
            Expanded(
              child: GestureDetector(
                key: Key('itab-${it.$1}'),
                onTap: () => onChanged(it.$1),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(color: value == it.$1 ? AppColors.card : Colors.transparent, borderRadius: BorderRadius.circular(14), boxShadow: value == it.$1 ? softShadow() : null),
                  child: Column(children: [
                    Icon(it.$3, size: 18, color: value == it.$1 ? AppColors.primary : AppColors.muted),
                    const SizedBox(height: 3),
                    Text(tr(it.$2), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: value == it.$1 ? AppColors.primary : AppColors.muted)),
                  ]),
                ),
              ),
            ),
        ]),
      );
}

/// Date field that looks like the web's filled date input.
class DateField extends StatelessWidget {
  final String label;
  final String value;
  final ValueChanged<String> onChanged;
  const DateField({super.key, required this.label, required this.value, required this.onChanged});
  @override
  Widget build(BuildContext context) {
    final d = DateTime.tryParse(value);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (label.isNotEmpty) ...[Text(tr(label).toUpperCase(), style: TextStyle(fontSize: 10.5, letterSpacing: .4, color: AppColors.muted)), const SizedBox(height: 4)],
      InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () async {
          final x = await pickDate(context, d ?? DateTime.now());
          if (x != null) onChanged('${x.year}-${x.month.toString().padLeft(2, '0')}-${x.day.toString().padLeft(2, '0')}');
        },
        child: Container(
          height: 42,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: AppColors.soft.withValues(alpha: .7), borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
          child: Row(children: [
            Expanded(child: Text(d == null ? '—' : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}', style: const TextStyle(fontSize: 14.5))),
            Icon(Icons.calendar_today_outlined, size: 15, color: AppColors.foreground),
          ]),
        ),
      ),
    ]);
  }
}
