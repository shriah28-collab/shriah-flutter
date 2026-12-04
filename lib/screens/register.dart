import 'pages.dart';
import 'summary_screen.dart';

/// Every finished screen is registered here by its web route name.
void registerScreens() {
  screenRegistry.addAll({
    'summary': (c) => const SummaryScreen(),
  });
}
