import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'kept_pages.dart';
import 'lucide.dart';
import 'unsaved.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/theme.dart';
import '../core/log.dart';
import '../core/offline.dart';
import 'popup.dart';
import '../core/errors.dart';
import '../core/num_input.dart';

export 'popup.dart';

part 'widgets_hide_on_scroll.dart';
part 'widgets_date_field.dart';

final _toast = ValueNotifier<({String text, bool error})?>(null);
Timer? _toastTimer;

/// Short message on top of everything, popups included (sonner "top-right" + richColors on the web).
void toast(String msg, {bool error = false}) {
  // A form that just saved without internet says "Saved"; tell the truth: it waits on the phone.
  if (!error && OfflineQueue.instance.justSavedOffline) {
    OfflineQueue.instance.lastQueuedOffline = null;
    msg = 'No internet: saved on this phone. It will be sent automatically when the internet returns.';
  }
  _toast.value = (text: tr(msg), error: error);
  _toastTimer?.cancel();
  _toastTimer = Timer(Duration(seconds: error || msg.length > 60 ? 5 : 3), () => _toast.value = null);
}

/// Draws [toast] messages above the whole app (put once around the navigator).
class ToastHost extends StatelessWidget {
  final Widget child;
  const ToastHost({super.key, required this.child});
  @override
  Widget build(BuildContext context) => Stack(children: [
        child,
        Positioned(
          left: 14,
          right: 14,
          top: MediaQuery.paddingOf(context).top + 10,
          child: ValueListenableBuilder(
            valueListenable: _toast,
            builder: (context, t, _) => AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              child: t == null
                  ? const SizedBox.shrink()
                  : GestureDetector(
                      key: ValueKey(t),
                      onTap: () => _toast.value = null,
                      child: Material(
                        color: t.error ? const Color(0xFFFFF0F0) : const Color(0xFFECFDF3),
                        elevation: 6,
                        shadowColor: Colors.black38,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12), side: BorderSide(color: t.error ? const Color(0xFFFFD5D6) : const Color(0xFFB2F0CC))),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                          child: Row(children: [
                            Icon(t.error ? Lucide.circleAlert : Lucide.circleCheck,
                                size: 18, color: t.error ? const Color(0xFFD40000) : const Color(0xFF008A2E)),
                            const SizedBox(width: 9),
                            Expanded(
                                child: Text(t.text,
                                    style: TextStyle(
                                        fontSize: 14, fontWeight: FontWeight.w500, color: t.error ? const Color(0xFFD40000) : const Color(0xFF008A2E)))),
                          ]),
                        ),
                      ),
                    ),
            ),
          ),
        ),
      ]);
}

/// Friendly text for database errors (port of src/lib/permission-warning.tsx idea).
String friendlyError(Object e) {
  final p = plainError(e);
  return p.detail == null ? tr(p.text) : '${tr(p.text)} (${p.detail})';
}

void toastError(Object e) {
  if (e is! InputError) logError('shown to the user', e);
  toast(friendlyError(e), error: true);
}

/// After saved offline entries were sent (or rejected) by the server.
void announceOfflineSync(int sent, int failed) {
  if (failed > 0) {
    toast(
        '$failed ${tr(failed == 1 ? 'offline entry was rejected by the server.' : 'offline entries were rejected by the server.')} ${tr('Tap the red badge to review.')}',
        error: true);
  } else if (sent > 0) {
    toast('$sent ${tr(sent == 1 ? 'offline entry was sent to the server' : 'offline entries were sent to the server')}');
  }
}

/// A button that saves: while its work is running it cannot be pressed again.
class SaveButton extends StatefulWidget {
  final FutureOr<void> Function()? onPressed;
  final Widget child;
  final Widget? icon;
  final ButtonStyle? style;
  const SaveButton({super.key, required this.onPressed, required this.child, this.icon, this.style});
  const SaveButton.icon({super.key, required this.onPressed, required Widget label, required this.icon, this.style}) : child = label;

  @override
  State<SaveButton> createState() => _SaveButtonState();
}

class _SaveButtonState extends State<SaveButton> {
  bool _busy = false;

  Future<void> _run() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.onPressed!();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tap = widget.onPressed == null || _busy ? null : _run;
    const spin = SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2));
    if (widget.icon != null) return FilledButton.icon(onPressed: tap, style: widget.style, icon: _busy ? spin : widget.icon, label: widget.child);
    return FilledButton(
        onPressed: tap,
        style: widget.style,
        child: _busy ? Stack(alignment: Alignment.center, children: [Opacity(opacity: .35, child: widget.child), spin]) : widget.child);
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
  const EmptyState(this.text, {super.key, this.icon = Lucide.inbox});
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
            const Icon(Lucide.circleAlert, color: AppColors.danger, size: 36),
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

class AsyncBodyState<T> extends State<AsyncBody<T>> with ReloadOnShow {
  late Future<T> _future;
  T? _last;

  @override
  void onShown() => reload();

  @override
  void initState() {
    super.initState();
    _future = widget.load();
  }

  Future<void> reload() async {
    if (!mounted) return;
    final f = widget.load();
    setState(() {
      _future = f;
    });
    try {
      await f;
    } catch (e, st) {
      _last == null ? logError('reload', e, st) : toastError(e); // what was loaded before stays on the page
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            if (_last != null) return widget.builder(context, _last as T, reload);
            if (snap.hasData) return widget.builder(context, snap.data as T, reload);
            if (widget.initialData != null) return widget.builder(context, widget.initialData as T, reload);
            return const Loading();
          }
          if (snap.hasError && _last == null) return ErrorView(snap.error!, onRetry: reload);
          if (!snap.hasError) _last = snap.data as T;
          return RefreshIndicator(onRefresh: reload, child: widget.builder(context, _last as T, reload));
        },
      );
}

/// A long list: the first rows at once, the next ones on a tap, so a big month opens as fast as a small one.
class MoreRows extends StatefulWidget {
  final int count, step;
  final Widget Function(int i) row;
  const MoreRows({super.key, required this.count, required this.row, this.step = 60});
  @override
  State<MoreRows> createState() => _MoreRowsState();
}

class _MoreRowsState extends State<MoreRows> {
  late int shown = widget.step;
  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (var i = 0; i < widget.count && i < shown; i++) widget.row(i),
        if (widget.count > shown)
          TextButton(
              key: const Key('more-rows'), onPressed: () => setState(() => shown += widget.step), child: Text('${tr('Show more')} (${widget.count - shown})')),
      ]);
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
  const Panel(
      {super.key,
      required this.child,
      this.padding = const EdgeInsets.all(14),
      this.onTap,
      this.color,
      this.gradient,
      this.borderColor,
      this.margin = const EdgeInsets.symmetric(vertical: 5)});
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
            Text(number!, style: TextStyle(fontFamily: 'monospace', fontSize: 12, color: AppColors.muted.withValues(alpha: .8))),
            const SizedBox(width: 6),
          ],
          // The title keeps its full width; the line only fills what is left.
          ConstrainedBox(
              constraints: BoxConstraints(maxWidth: max(80, MediaQuery.sizeOf(context).width - (trailing == null ? 110 : 210))),
              child: Text(tr(title).toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, letterSpacing: .6, fontWeight: FontWeight.w700, color: AppColors.muted))),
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
  const Money(this.value, {super.key, this.size = 22, this.color, this.decimals = true, this.weight = FontWeight.w800});
  @override
  Widget build(BuildContext context) {
    final v = toNum(value);
    // An unknown amount (it could not be loaded) is a dash, never 0.
    final txt = value == null ? '—' : sar(v, decimals: decimals).replaceFirst('SAR ', '').replaceFirst('SAR', '').trim();
    final line = Text.rich(
      TextSpan(children: [
        TextSpan(text: 'SAR ', style: TextStyle(fontSize: (size * .5).clamp(9, 13).toDouble(), fontWeight: FontWeight.w500, color: AppColors.muted)),
        TextSpan(
            text: txt,
            style: TextStyle(fontSize: size, fontWeight: weight, letterSpacing: -.4, color: color ?? (v < 0 ? AppColors.danger : AppColors.foreground))),
      ]),
      maxLines: 1,
    );
    // Too narrow: the whole amount gets smaller. A cut amount would be read as another number.
    return FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: line);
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
          decoration: BoxDecoration(
              gradient: primaryGradient(),
              borderRadius: BorderRadius.circular(12),
              boxShadow: [BoxShadow(color: AppColors.primary.withValues(alpha: .35), blurRadius: 30, spreadRadius: -10, offset: const Offset(0, 10))]),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: onPressed,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                if (icon != null) ...[Icon(icon, size: 17, color: Colors.white), const SizedBox(width: 6)],
                Flexible(
                    child: Text(tr(label),
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 14))),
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
              Expanded(
                  child:
                      Text(tr(title!).toUpperCase(), style: TextStyle(fontSize: 12, letterSpacing: .7, color: AppColors.muted, fontWeight: FontWeight.w700))),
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
            Expanded(
                child: Text(tr(label).toUpperCase(),
                    style: TextStyle(fontSize: 12, letterSpacing: .5, fontWeight: FontWeight.w600, color: AppColors.muted),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis)),
            if (onTap != null && icon != null) Icon(Lucide.chevronRight, size: 18, color: AppColors.muted),
          ]),
          SizedBox(height: icon != null ? 10 : 5),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: money
                ? Money(value, size: icon != null ? 22 : 16, color: color)
                : Text('$value',
                    maxLines: 1, style: TextStyle(fontSize: icon != null ? 22 : 16, fontWeight: FontWeight.w800, color: color ?? AppColors.foreground)),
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
          Expanded(
              child: Text(tr(k),
                  style:
                      TextStyle(fontSize: 14, color: bold ? AppColors.foreground : AppColors.muted, fontWeight: bold ? FontWeight.w600 : FontWeight.normal))),
          const SizedBox(width: 8),
          Expanded(
              child: Text(v, textAlign: TextAlign.right, style: TextStyle(fontSize: 14, fontWeight: bold ? FontWeight.w700 : FontWeight.w500, color: color))),
        ]),
      );
}

enum ConfirmTone { danger, warning, safe }
