// Pages stay as they were (filters, scroll place) while another page is open, and Back goes to the page before.
import 'package:flutter/material.dart';

/// Tells a page how many times it was shown again. Its numbers may be old then, so it reads them again quietly.
class PageShown extends InheritedWidget {
  final int count;
  const PageShown({super.key, required this.count, required super.child});
  static int of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<PageShown>()?.count ?? 0;
  @override
  bool updateShouldNotify(PageShown old) => old.count != count;
}

/// For pages with their own loading (AsyncBody does it by itself).
mixin ReloadOnShow<T extends StatefulWidget> on State<T> {
  int? _seen;
  void onShown();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final n = PageShown.of(context);
    if (_seen != null && n != _seen) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? onShown() : null);
    _seen = n;
  }
}

/// Which page was open before, without repeats: Back always ends at the first page.
class PageHistory {
  final _l = <String>[];
  bool get isEmpty => _l.isEmpty;
  void leave(String route, {required String to}) => _l
    ..remove(route)
    ..add(route)
    ..remove(to);
  String? back() => _l.isEmpty ? null : _l.removeLast();
  void clear() => _l.clear();
}

class KeptPages extends StatefulWidget {
  final String route;

  /// Changes when everything must be built new (another working date, the same page tapped again).
  final int refresh;
  final Widget Function(BuildContext, String route) build;
  const KeptPages({super.key, required this.route, required this.refresh, required this.build});

  /// The daily pages. Forms and live pages (closing, tracking) are always built new.
  static const keep = {
    'summary',
    'shop',
    'store-admin',
    'reports',
    'price-compare',
    'employees',
    'daily-report',
    'company-transactions',
    'products',
    'settings',
    'company-vault'
  };
  static const most = 5;

  @override
  State<KeptPages> createState() => _KeptPagesState();
}

class _KeptPagesState extends State<KeptPages> {
  /// Oldest first; the value counts how often the page was shown again.
  final _open = <String, int>{};

  @override
  void initState() {
    super.initState();
    _open[widget.route] = 0;
  }

  @override
  void didUpdateWidget(KeptPages old) {
    super.didUpdateWidget(old);
    if (old.refresh != widget.refresh) _open.clear();
    if (old.route == widget.route && _open.isNotEmpty) return;
    if (!KeptPages.keep.contains(old.route)) _open.remove(old.route);
    final n = _open.remove(widget.route);
    _open[widget.route] = n == null ? 0 : n + 1;
    while (_open.length > KeptPages.most) {
      _open.remove(_open.keys.first);
    }
  }

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
        // A fixed order, so a page keeps its state when another one comes to the front.
        for (final r in _open.keys.toList()..sort())
          Offstage(
            key: ValueKey('$r-${widget.refresh}'),
            offstage: r != widget.route,
            child: TickerMode(
              enabled: r == widget.route,
              child: HeroMode(enabled: r == widget.route, child: PageShown(count: _open[r]!, child: Builder(builder: (c) => widget.build(c, r)))),
            ),
          ),
      ]);
}
