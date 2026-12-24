import 'activity_screen.dart';
import 'ai_screen.dart';
import 'ahsan_account_screen.dart';
import 'approvals_screen.dart';
import 'rules_screen.dart';
import 'settings_screen.dart';
import 'shop_management_screen.dart';
import 'company_transactions_screen.dart';
import 'low_stock_screen.dart';
import 'live_tracking_screen.dart';
import 'wholesale/website_settings_screen.dart';
import 'wholesale/invoice_settings_screen.dart';
import 'wholesale/products_screen.dart';
import 'wholesale/stock_count_screen.dart';
import 'wholesale/sales_return_screen.dart';
import 'daily_closing_screen.dart';
import 'daily_report_screen.dart';
import 'employees/employees_screen.dart';
import 'employees/wallet.dart';
import 'pages.dart';
import 'price_compare_screen.dart';
import 'purchase_tax_screen.dart';
import 'reports_screen.dart';
import 'profit_summary_screen.dart';
import 'monthly_screens.dart';
import 'payroll_screen.dart';
import 'shop/shop_screen.dart';
import 'summary_screen.dart';
import 'vault_screen.dart';
import 'wholesale/wholesale_screen.dart';

/// Every finished screen is registered here by its web route name.
void registerScreens() {
  screenRegistry.addAll({
    'ai-insights': (c) => const AiScreen(),
    'summary': (c) => const SummaryScreen(),
    'shop': (c) => const ShopScreen(),
    'daily-report': (c) => const DailyReportScreen(),
    'my-expenses': (c) => const WalletScreen(),
    'employees': (c) => const EmployeesScreen(),
    'daily-closing': (c) => const DailyClosingScreen(),
    'company-transactions': (c) => const CompanyTransactionsScreen(),
    'ahsan-account': (c) => const AhsanAccountScreen(),
    'price-compare': (c) => const PriceCompareScreen(),
    'store-admin': (c) => const WholesaleScreen(),
    'approvals': (c) => const ApprovalsScreen(),
    'purchase-tax': (c) => const PurchaseTaxScreen(),
    'reports': (c) => const ReportsScreen(),
    'profit-summary': (c) => const ProfitSummaryScreen(),
    'monthly-snapshot': (c) => const MonthlySnapshotScreen(),
    'monthly-closing': (c) => const MonthlyClosingScreen(),
    'payroll': (c) => const PayrollScreen(),
    'stock-count': (c) => const StockCountScreen(),
    'settings': (c) => const SettingsScreen(),
    'shop-management': (c) => const ShopManagementScreen(),
    'activity': (c) => const ActivityScreen(),
    'rules-by-ahsan': (c) => const RulesScreen(),
    'company-vault': (c) => const VaultScreen(),
    'low-stock': (c) => const LowStockScreen(),
    'sales-return': (c) => const SalesReturnScreen(),
    'products': (c) => const ProductsScreen(),
    'live-tracking': (c) => const LiveTrackingScreen(),
    'website-settings': (c) => const WebsiteSettingsBody(),
    'invoice-settings': (c) => const InvoiceSettingsScreen(),
  });
}
