// "Leave without saving?" for every form: a wrong tap on Back or ✕ never throws away what was typed.
import 'package:flutter/material.dart';

import 'lucide.dart';
import 'widgets.dart';

/// Put around a pop-up or page with a form. It remembers the text of each field when the user enters it;
/// Back, ✕ and a tap outside then ask first when something was changed. Saving closes the form as always.
/// Search fields do not count, and forms with their own question (a [PopScope] inside) keep it.
class UnsavedGuard extends StatefulWidget {
  final Widget child;

  /// False for a part of the main page: there is nothing to close, the page itself asks with [leave].
  final bool route;
  const UnsavedGuard({super.key, required this.child, this.route = true});

  /// For work that is not typing (a cart, a picked file).
  static void mark(BuildContext context, bool dirty) => context.findAncestorStateOfType<UnsavedGuardState>()?._setMarked(dirty);

  /// After a save that leaves the form open: what is in the fields now is what is saved.
  static void saved(BuildContext context) => context.findAncestorStateOfType<UnsavedGuardState>()?.clean();

  @override
  State<UnsavedGuard> createState() => UnsavedGuardState();
}

class UnsavedGuardState extends State<UnsavedGuard> {
  final _start = <TextEditingController, String>{};
  bool _marked = false, _dirty = false, _asking = false, _own = false;

  bool get dirty => _marked || _start.entries.any((e) => e.key.text.trim() != e.value.trim());

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_focus);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_focus);
    for (final c in _start.keys) {
      c.removeListener(_check);
    }
    super.dispose();
  }

  void _focus() {
    final c = FocusManager.instance.primaryFocus?.context;
    if (c == null || !c.mounted) return;
    final field = c.findAncestorStateOfType<EditableTextState>()?.widget ?? (c.widget is EditableText ? c.widget as EditableText : null);
    if (field == null || field.readOnly || _start.containsKey(field.controller)) return;
    if (!identical(c.findAncestorStateOfType<UnsavedGuardState>(), this)) return;
    final look = c.findAncestorWidgetOfExactType<TextField>()?.decoration, icon = look?.prefixIcon ?? look?.icon;
    if (field.textInputAction == TextInputAction.search || icon is Icon && icon.icon == Lucide.search) return;
    _start[field.controller] = field.controller.text;
    field.controller.addListener(_check);
  }

  void _setMarked(bool v) {
    if (v == _marked) return;
    _marked = v;
    _check();
  }

  void _check() {
    if (!mounted || dirty == _dirty) return;
    _dirty = dirty;
    // After this frame: a page may report its cart while it is being built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_dirty && widget.route) _own = _hasOwn();
      setState(() {});
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void clean() {
    _start.updateAll((c, _) => c.text);
    _marked = false;
    _check();
  }

  /// Another page is open now: its fields are remembered anew.
  void forget() {
    for (final c in _start.keys) {
      c.removeListener(_check);
    }
    _start.clear();
    _marked = _dirty = false;
  }

  /// True when it is fine to go: nothing was changed, or the user said so.
  Future<bool> leave() async {
    if (!dirty) return true;
    if (_asking) return false;
    _asking = true;
    final yes = await confirm(context, 'Leave without saving?',
        message: 'What you typed here is not saved yet.', ok: 'Leave', danger: true, icon: Lucide.triangleAlert);
    _asking = false;
    if (yes) forget();
    return yes;
  }

  bool _hasOwn() {
    var found = false;
    void walk(Element e) {
      if (found) return;
      if (e.widget is PopScope) {
        found = true;
      } else {
        e.visitChildElements(walk);
      }
    }

    (context as Element).visitChildElements((e) => e.visitChildElements(walk)); // below this guard's own PopScope
    return found;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.route) return widget.child;
    return PopScope(
      canPop: !_dirty || _own,
      onPopInvokedWithResult: (done, _) async {
        // Nothing typed here: a PopScope inside stopped it and closes the page itself. A second pop would close
        // the page below too.
        if (done || _own || !dirty) return;
        final nav = Navigator.of(context);
        if (await leave() && mounted) nav.pop();
      },
      // A swipe down closes a sheet without asking, so it does nothing while something is typed.
      child: GestureDetector(onVerticalDragUpdate: _dirty && !_own ? (_) {} : null, child: widget.child),
    );
  }
}
