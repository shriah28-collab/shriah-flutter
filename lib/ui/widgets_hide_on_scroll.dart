part of 'widgets.dart';

/// Same popup as use-confirm.tsx: round icon, centred text, two wide buttons.
Future<bool> confirm(BuildContext context, String title,
    {String? message, String ok = 'Confirm', bool danger = false, ConfirmTone? tone, IconData? icon, List<(String, String)> details = const []}) async {
  final recycle = ok == 'Move to Bin' || title.contains('Recycle Bin');
  final t = tone ?? (recycle || !danger ? ConfirmTone.warning : ConfirmTone.danger);
  final (Color base, Color dark) = switch (t) {
    ConfirmTone.danger => (AppColors.danger, AppColors.danger),
    ConfirmTone.warning => (const Color(0xFFF97316), const Color(0xFFEA580C)),
    ConfirmTone.safe => (const Color(0xFF10B981), AppColors.success),
  };
  final ic = icon ??
      (recycle
          ? Lucide.recycle
          : switch (t) { ConfirmTone.danger => Lucide.trash2, ConfirmTone.warning => Lucide.triangleAlert, ConfirmTone.safe => Lucide.rotateCcw });
  final r = await showDialog<bool>(
    context: context,
    barrierColor: AppColors.foreground.withValues(alpha: .4),
    builder: (c) => PopupBlur(
      child: AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 24),
        contentPadding: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24), side: BorderSide(color: AppColors.border.withValues(alpha: .6))),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const SheetHandle(),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 14, 24, 18),
                child: Column(children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: base.withValues(alpha: .1), border: Border.all(color: base.withValues(alpha: .2))),
                    child: Icon(ic, size: 23, color: base),
                  ),
                  const SizedBox(height: 12),
                  Text(tr(title), textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, height: 1.25)),
                  if (message != null) ...[
                    const SizedBox(height: 6),
                    Text(tr(message), textAlign: TextAlign.center, style: TextStyle(fontSize: 13, height: 1.55, color: AppColors.muted)),
                  ],
                  if (details.isNotEmpty)
                    Container(
                      margin: const EdgeInsets.only(top: 12),
                      decoration: BoxDecoration(
                          color: AppColors.soft.withValues(alpha: .4),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: AppColors.border.withValues(alpha: .6))),
                      child: Column(children: [
                        for (final (i, x) in details.indexed) ...[
                          if (i > 0) Divider(height: 1, color: AppColors.border.withValues(alpha: .5)),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            child: Row(children: [
                              Text(tr(x.$1), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                              const SizedBox(width: 12),
                              Expanded(
                                  child: Text(x.$2,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.right,
                                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500))),
                            ]),
                          ),
                        ],
                      ]),
                    ),
                ]),
              ),
            ),
            Container(
              padding: const EdgeInsets.all(12),
              decoration:
                  BoxDecoration(color: AppColors.soft.withValues(alpha: .5), border: Border(top: BorderSide(color: AppColors.border.withValues(alpha: .5)))),
              child: Row(children: [
                Expanded(child: OutlinedButton(style: _bigPopupButton, onPressed: () => Navigator.pop(c, false), child: Text(tr('Cancel')))),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    style: _bigPopupButton.merge(FilledButton.styleFrom(backgroundColor: base, shadowColor: base).copyWith(
                      backgroundBuilder:
                          gradientLayer(() => LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [base, dark]), radius: 18),
                    )),
                    onPressed: () => Navigator.pop(c, true),
                    child: Text(tr(ok), textAlign: TextAlign.center),
                  ),
                ),
              ]),
            ),
          ]),
        ),
      ),
    ),
  );
  return r == true;
}

final _bigPopupButton = ButtonStyle(
  minimumSize: const WidgetStatePropertyAll(Size(44, 48)),
  shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
);

/// Blurred page behind a popup (backdrop-blur on the web).
class PopupBlur extends StatelessWidget {
  final Widget child;
  const PopupBlur({super.key, required this.child});
  @override
  Widget build(BuildContext context) => BackdropFilter(filter: ui.ImageFilter.blur(sigmaX: 5, sigmaY: 5), child: child);
}

/// The small grey line on top of popups and sheets.
class SheetHandle extends StatelessWidget {
  const SheetHandle({super.key});
  @override
  Widget build(BuildContext context) => Center(
        child: Container(
            width: 40,
            height: 4,
            margin: const EdgeInsets.only(top: 10, bottom: 8),
            decoration: BoxDecoration(color: AppColors.foreground.withValues(alpha: .18), borderRadius: BorderRadius.circular(8))),
      );
}

Future<String?> promptText(BuildContext context, String title, {String? hint, String initial = '', bool required = true}) async {
  final ctl = TextEditingController(text: initial);
  final r = await showDialog<String>(
    context: context,
    builder: (c) => SheetDialog(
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

/// Entries are for today or earlier; [last] later than today only for expiry dates, plans and tomorrow's purchases.
Future<DateTime?> pickDate(BuildContext context, DateTime initial, {DateTime? last}) {
  final today = DateTime.parse(riyadhToday()), first = DateTime(2020);
  var end = last ?? today;
  if (initial.isAfter(end)) end = initial;
  return showDatePicker(context: context, initialDate: initial.isBefore(first) ? first : initial, firstDate: first, lastDate: end);
}

class _BlurSheetRoute<T> extends ModalBottomSheetRoute<T> {
  _BlurSheetRoute(
      {required super.builder,
      super.capturedThemes,
      super.barrierLabel,
      super.backgroundColor,
      super.modalBarrierColor,
      super.shape,
      super.clipBehavior,
      super.enableDrag})
      : super(isScrollControlled: true, useSafeArea: true);
  @override
  ui.ImageFilter? get filter => ui.ImageFilter.blur(sigmaX: 5, sigmaY: 5);
}

/// Bottom sheet that fits phones (max 92% height, scrolls): what every web popup becomes on a phone.
/// [drag] false: a form that asks before it closes must not be thrown away by a swipe.
Future<T?> showSheet<T>(BuildContext context, Widget Function(BuildContext) builder, {bool drag = true}) {
  final nav = Navigator.of(context);
  return nav.push(_BlurSheetRoute<T>(
    capturedThemes: InheritedTheme.capture(from: context, to: nav.context),
    barrierLabel: MaterialLocalizations.of(context).scrimLabel,
    backgroundColor: AppColors.card,
    modalBarrierColor: AppColors.foreground.withValues(alpha: .4),
    clipBehavior: Clip.antiAlias,
    enableDrag: drag,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (c) => UnsavedGuard(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.92),
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [const SheetHandle(), Flexible(child: Builder(builder: builder))]),
        ),
      ),
    ),
  ));
}

class FieldLabel extends StatelessWidget {
  final String text;
  const FieldLabel(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 5, top: 12),
        child: Text(tr(text), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.muted)),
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
        decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(99)),
        child: Text(tr(text), style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w600)),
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
                  child: Text(tr(o[1]),
                      maxLines: 1,
                      overflow: TextOverflow.fade,
                      softWrap: false,
                      style: TextStyle(
                          fontSize: items.length > 4 && MediaQuery.sizeOf(context).width < 380 ? 10 : 12,
                          fontWeight: value == o[0] ? FontWeight.w600 : FontWeight.w500,
                          color: value == o[0] ? AppColors.primary : AppColors.muted)),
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
        triggerMode: TooltipTriggerMode.manual, // a long press opens the speed dial of the Shop page
        child: Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: primaryGradient(),
              boxShadow: [BoxShadow(color: AppColors.primary.withValues(alpha: .45), blurRadius: 24, spreadRadius: -6, offset: const Offset(0, 8))]),
          child: Material(
              type: MaterialType.transparency,
              child: InkWell(customBorder: const CircleBorder(), onTap: onPressed, child: Icon(icon, color: Colors.white, size: 24))),
        ),
      );
}

/// Gradient add button floating over a page: round with an icon, or a pill when it has a [label].
class AddFab extends StatelessWidget {
  final IconData icon;
  final String? label, tooltip;
  final VoidCallback? onPressed;
  const AddFab({super.key, this.icon = Lucide.plus, this.label, this.tooltip, required this.onPressed});
  @override
  Widget build(BuildContext context) {
    final body = Container(
      height: 50,
      width: label == null ? 50 : null,
      padding: label == null ? null : const EdgeInsets.symmetric(horizontal: 20),
      decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: primaryGradient(),
          boxShadow: [BoxShadow(color: AppColors.primary.withValues(alpha: .45), blurRadius: 24, spreadRadius: -6, offset: const Offset(0, 8))]),
      child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(icon, color: Colors.white, size: 20),
        if (label != null) ...[
          const SizedBox(width: 8),
          Text(tr(label!), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Colors.white))
        ],
      ]),
    );
    final b = Semantics(button: true, label: tooltip, child: GestureDetector(onTap: onPressed, behavior: HitTestBehavior.opaque, child: body));
    return HideOnScroll(child: tooltip == null ? b : Tooltip(message: tooltip!, child: b));
  }
}

/// A floating button never covers an amount: it goes away while the list moves down and comes back on the way up
/// and at the end (where the list has room for it).
class HideOnScroll extends StatefulWidget {
  final Widget child;
  const HideOnScroll({super.key, required this.child});
  @override
  State<HideOnScroll> createState() => _HideOnScrollState();
}

class _HideOnScrollState extends State<HideOnScroll> {
  ScrollNotificationObserverState? _page;
  bool _away = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _page?.removeListener(_moved);
    _page = ScrollNotificationObserver.maybeOf(context)?..addListener(_moved);
  }

  @override
  void dispose() {
    _page?.removeListener(_moved);
    super.dispose();
  }

  void _moved(ScrollNotification n) {
    if (n is! ScrollUpdateNotification || n.metrics.axis != Axis.vertical) return;
    final d = n.scrollDelta ?? 0;
    final away = n.metrics.extentAfter > 40 && n.metrics.extentBefore > 8 && (d.abs() < 1 ? _away : d > 0);
    if (away != _away && mounted) setState(() => _away = away);
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        ignoring: _away,
        child: AnimatedSlide(
          offset: _away ? const Offset(0, 1.6) : Offset.zero,
          duration: const Duration(milliseconds: 180),
          child: AnimatedOpacity(opacity: _away ? 0 : 1, duration: const Duration(milliseconds: 180), child: widget.child),
        ),
      );
}

/// One line that gets smaller instead of losing letters: "Complete Sale" on a narrow phone, not "Complet…".
class FitText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  const FitText(this.text, {super.key, this.style});
  @override
  Widget build(BuildContext context) => FittedBox(fit: BoxFit.scaleDown, child: Text(text, maxLines: 1, style: style));
}

/// A row that scrolls sideways: its cut end fades, so it is clear that there is more.
class FadeEnd extends StatelessWidget {
  final Widget child;
  const FadeEnd({super.key, required this.child});
  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (r) => LinearGradient(
          begin: rtl ? Alignment.centerRight : Alignment.centerLeft,
          end: rtl ? Alignment.centerLeft : Alignment.centerRight,
          colors: const [Colors.black, Colors.black, Colors.transparent],
          stops: const [0, .93, 1]).createShader(r),
      child: child,
    );
  }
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
        decoration: BoxDecoration(
            color: AppColors.soft.withValues(alpha: .6),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border.withValues(alpha: .6))),
        child: Row(children: [
          for (final it in items)
            Expanded(
              child: GestureDetector(
                key: Key('itab-${it.$1}'),
                onTap: () => onChanged(it.$1),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                      color: value == it.$1 ? AppColors.card : Colors.transparent,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: value == it.$1 ? softShadow() : null),
                  child: Column(children: [
                    Icon(it.$3, size: 18, color: value == it.$1 ? AppColors.primary : AppColors.muted),
                    const SizedBox(height: 3),
                    Text(tr(it.$2),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: value == it.$1 ? AppColors.primary : AppColors.muted)),
                  ]),
                ),
              ),
            ),
        ]),
      );
}
