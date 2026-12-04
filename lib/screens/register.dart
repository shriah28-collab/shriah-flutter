import 'daily_report_screen.dart';
import 'employees/wallet.dart';
import 'pages.dart';
import 'shop/shop_screen.dart';
import 'summary_screen.dart';

/// Every finished screen is registered here by its web route name.
void registerScreens() {
  screenRegistry.addAll({
    'summary': (c) => const SummaryScreen(),
    'shop': (c) => const ShopScreen(),
    'daily-report': (c) => const DailyReportScreen(),
    'my-expenses': (c) => const WalletScreen(),
  });
}
