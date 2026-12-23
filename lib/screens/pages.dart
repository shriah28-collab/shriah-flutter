import 'package:flutter/material.dart';

import '../ui/lucide.dart';
import '../core/i18n.dart';
import '../ui/widgets.dart';

/// One entry per web route under src/routes/_app. Screens register their builder here.
class PageDef {
  final String route;
  final String label;
  final IconData icon;
  final String? pageKey;
  final bool adminOnly;
  final WidgetBuilder builder;
  const PageDef(this.route, this.label, this.icon, this.builder, {this.pageKey, this.adminOnly = false});
}

final Map<String, WidgetBuilder> screenRegistry = {};

Widget buildScreen(BuildContext context, String route) {
  final b = screenRegistry[route];
  if (b != null) return b(context);
  return ComingSoon(route);
}

class ComingSoon extends StatelessWidget {
  final String route;
  const ComingSoon(this.route, {super.key});
  @override
  Widget build(BuildContext context) => EmptyState('${tr('This page is being built')}: $route', icon: Lucide.construction);
}

/// Push a sub page (one that the web app opens from inside another page).
Future<T?> openPage<T>(BuildContext context, String title, WidgetBuilder builder) => Navigator.of(context).push<T>(
      MaterialPageRoute(builder: (c) => Scaffold(appBar: SheetBar(title: Text(tr(title))), body: builder(c))),
    );
