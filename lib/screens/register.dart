import 'approvals_screen.dart';
import 'company_transactions_screen.dart';
import 'low_stock_screen.dart';
import 'wholesale/products_screen.dart';
import 'wholesale/sales_return_screen.dart';
import 'daily_closing_screen.dart';
import 'daily_report_screen.dart';
import 'employees/employees_screen.dart';
import 'employees/wallet.dart';
import 'pages.dart';
import 'price_compare_screen.dart';
import 'shop/shop_screen.dart';
import 'summary_screen.dart';
import 'vault_screen.dart';
import 'wholesale/wholesale_screen.dart';

/// Every finished screen is registered here by its web route name.
void registerScreens() {
  screenRegistry.addAll({
    'summary': (c) => const SummaryScreen(),
    'shop': (c) => const ShopScreen(),
    'daily-report': (c) => const DailyReportScreen(),
    'my-expenses': (c) => const WalletScreen(),
    'employees': (c) => const EmployeesScreen(),
    'daily-closing': (c) => const DailyClosingScreen(),
    'company-transactions': (c) => const CompanyTransactionsScreen(),
    'price-compare': (c) => const PriceCompareScreen(),
    'store-admin': (c) => const WholesaleScreen(),
    'approvals': (c) => const ApprovalsScreen(),
    'company-vault': (c) => const VaultScreen(),
    'low-stock': (c) => const LowStockScreen(),
    'sales-return': (c) => const SalesReturnScreen(),
    'products': (c) => const ProductsScreen(),
  });
}
