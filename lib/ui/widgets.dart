import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/i18n.dart';
import '../core/theme.dart';

final messengerKey = GlobalKey<ScaffoldMessengerState>();

void toast(String msg, {bool error = false}) {
  messengerKey.currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(tr(msg)),
      behavior: SnackBarBehavior.floating,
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
            Text(tr(text), textAlign: TextAlign.center, style: const TextStyle(color: AppColors.muted)),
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
  const AsyncBody({super.key, required this.load, required this.builder});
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
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const Loading();
          if (snap.hasError) return ErrorView(snap.error!, onRetry: reload);
          return RefreshIndicator(onRefresh: reload, child: widget.builder(context, snap.data as T, reload));
        },
      );
}

class SectionCard extends StatelessWidget {
  final String? title;
  final Widget child;
  final Widget? trailing;
  final EdgeInsets padding;
  const SectionCard({super.key, this.title, required this.child, this.trailing, this.padding = const EdgeInsets.all(12)});
  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: padding,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(children: [
                  Expanded(child: Text(tr(title!).toUpperCase(), style: const TextStyle(fontSize: 11, letterSpacing: 0.8, color: AppColors.muted, fontWeight: FontWeight.w600))),
                  if (trailing != null) trailing!,
                ]),
              ),
            child,
          ]),
        ),
      );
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
  Widget build(BuildContext context) => Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Column(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                if (icon != null) ...[Icon(icon, size: 16, color: AppColors.primary), const SizedBox(width: 6)],
                Expanded(child: Text(tr(label), style: const TextStyle(fontSize: 11, color: AppColors.muted), maxLines: 1, overflow: TextOverflow.ellipsis)),
              ]),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(money ? sar(value, decimals: false) : '$value',
                    maxLines: 1,
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: color ?? (toNum(value) < 0 ? AppColors.danger : AppColors.foreground))),
              ),
            ]),
          ),
        ),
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
          Flexible(child: Text(v, textAlign: TextAlign.right, style: TextStyle(fontWeight: bold ? FontWeight.w700 : FontWeight.w500, color: color))),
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
        child: Text(tr(text), style: const TextStyle(fontSize: 12, color: AppColors.muted)),
      );
}

class Pill extends StatelessWidget {
  final String text;
  final Color color;
  const Pill(this.text, {super.key, this.color = AppColors.primary});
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
