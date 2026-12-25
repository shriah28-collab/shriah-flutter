// Per-module end-to-end checks (TEST database only).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shriah_erp/core/i18n.dart';
import 'package:shriah_erp/core/session.dart';
import 'package:shriah_erp/screens/shell.dart';
import 'package:shriah_erp/ui/kept_pages.dart';
import 'package:shriah_erp/ui/lucide.dart';
import 'package:shriah_erp/ui/widgets.dart';

typedef Shot = Future<void> Function(IntegrationTestWidgetsFlutterBinding b, WidgetTester t, String name);

const adminRoutes = [
  'summary',
  'shop',
  'store-admin',
  'reports',
  'purchase-tax',
  'price-compare',
  'company-vault',
  'company-transactions',
  'approvals',
  'ahsan-account',
  'employees',
  'daily-closing',
  'daily-report',
  'my-expenses',
  'monthly-snapshot',
  'profit-summary',
  'monthly-closing',
  'settings',
  'payroll',
  'stock-count',
  'low-stock',
  'sales-return',
  'shop-management',
  'activity',
  'rules-by-ahsan',
  'live-tracking',
];
const staffRoutes = ['summary', 'shop', 'store-admin', 'reports', 'purchase-tax', 'my-expenses', 'daily-report', 'settings'];

final failures = <String>[];

Future<void> _pump(WidgetTester t, int seconds) async {
  final end = DateTime.now().add(Duration(seconds: seconds));
  while (DateTime.now().isBefore(end)) {
    await t.pump(const Duration(milliseconds: 200));
  }
}

Future<bool> _waitFor(WidgetTester t, Finder f, {int seconds = 20}) async {
  final end = DateTime.now().add(Duration(seconds: seconds));
  while (DateTime.now().isBefore(end)) {
    await t.pump(const Duration(milliseconds: 250));
    if (f.evaluate().isNotEmpty) return true;
  }
  return false;
}

Finder _keyPrefix(String p) => find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key as ValueKey<String>).value.startsWith(p));

Future<void> _tap(WidgetTester t, Finder f) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await _pump(t, 1);
  if (f.evaluate().isEmpty) {
    try {
      await t.scrollUntilVisible(f, 250,
          scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).last, maxScrolls: 30);
    } catch (_) {}
  }
  try {
    await t.ensureVisible(f.first);
    await t.pump();
  } catch (_) {}
  await t.tap(f.first, warnIfMissed: false);
}

/// Scroll until [f] is built and on screen.
Future<void> _see(WidgetTester t, Finder f) async {
  for (var i = 0; i < 12 && f.evaluate().isEmpty; i++) {
    await _down(t);
  }
  await t.ensureVisible(f.first);
  await _pump(t, 1);
}

Future<void> _go(WidgetTester t, String route) async {
  FocusManager.instance.primaryFocus?.unfocus();
  try {
    t.state<NavigatorState>(find.byType(Navigator).first).popUntil((r) => r.isFirst);
  } catch (_) {}
  await _pump(t, 1);
  final st = t.state<ShellState>(find.byType(Shell));
  st.go(route);
  await _pump(t, 1);
  await _leaveForm(t);
  if (KeptPages.keep.contains(route)) st.go(route); // the same page again: built new, at its top
  await _pump(t, 5);
}

/// Answers "Leave without saving?" with Leave.
Future<bool> _leaveForm(WidgetTester t) async {
  for (final (ask, yes) in const [('Leave without saving?', 'Leave'), ('Discard unsaved changes?', 'Discard changes')]) {
    if (find.text(ask).evaluate().isEmpty) continue;
    await t.tap(find.text(yes).last, warnIfMissed: false);
    await _pump(t, 2);
    return true;
  }
  return false;
}

// ---- what this run makes is taken away again at the end ----
const _soft = [
  'shops',
  'vault_documents',
  'company_transactions',
  'ahsan_account_entries',
  'employee_entries',
  'shop_entries',
  'wholesale_expenses',
  'pt_entries',
  'shop_sales',
  'daily_closings'
];
const _hard = {'pos_payments': 'created_by', 'price_compare_imports': 'created_by', 'price_compare_products': 'user_id'};
final _newest = <String, String>{};

/// The newest row of each table before anything is made.
Future<void> rememberNewest() async {
  for (final table in [..._soft, ..._hard.keys]) {
    final r = await db.from(table).select('created_at').order('created_at', ascending: false).limit(1);
    _newest[table] = r.isEmpty ? '2000-01-01' : '${r.first['created_at']}';
  }
}

/// Only rows this user (or [by]) made since then. Entries go to the recycle bin, as when a person deletes them.
Future<void> cleanUp({String? by}) async {
  final me = by ?? AppSession.instance.user!.id;
  for (final table in _newest.keys) {
    await _step('clean up $table', () async {
      if (_soft.contains(table)) {
        await db.from(table).update({'is_deleted': true}).eq('created_by', me).gt('created_at', _newest[table]!);
        final left = await db.from(table).select('id').eq('created_by', me).gt('created_at', _newest[table]!).eq('is_deleted', false);
        if (left.isNotEmpty) throw '${left.length} rows left';
      } else {
        await db.from(table).delete().eq(_hard[table]!, me).gt('created_at', _newest[table]!);
      }
    });
  }
}

// ---- other languages and screen sizes ----
const _looks = [('bn', Size(320, 640)), ('ar', Size(390, 844)), ('bn', Size(390, 844)), ('en', Size(800, 1280)), ('ar', Size(320, 640))];

/// Every page in Bengali and Arabic, on a small phone, a usual phone and a tablet: nothing may run out of its place.
Future<void> runLooks(IntegrationTestWidgetsFlutterBinding b, WidgetTester t, Shot shot) async {
  final dpr = t.view.devicePixelRatio, lang = I18n.instance.lang;
  for (final (l, size) in _looks) {
    final name = '${l}_${size.width.toInt()}';
    await I18n.instance.setLang(l);
    t.view.physicalSize = size * dpr;
    await _pump(t, 1);
    for (final r in adminRoutes) {
      await _step('look $name $r', () async {
        await _go(t, r);
        await _down(t);
        // The emulator screen is 320 wide: a picture of another size waits for ever.
        if (size.width == 320) await shot(b, t, 'look_${name}_$r');
        if (l != 'en') {
          // Known words that are on the screen in English: a missing tr(), or data typed in English.
          final en = {
            for (final x in find.byType(Text).evaluate().map((e) => (e.widget as Text).data?.trim() ?? ''))
              if (x.length > 2 && tr(x) != x) x
          };
          if (en.isNotEmpty) debugPrint('E2E ENGLISH $name $r: ${en.take(12).join(' | ')}');
        }
        if (find.byType(ErrorView).evaluate().isNotEmpty) throw 'page shows an error';
      });
    }
  }
  t.view.resetPhysicalSize();
  await I18n.instance.setLang(lang);
  await _pump(t, 1);
}

Future<int> _count(String table) async => (await db.from(table).select('id')).length;

Future<void> _step(String name, Future<void> Function() body) async {
  final before = FlutterError.onError, crashes = <String>{};
  FlutterError.onError = (d) {
    final s = d.toString();
    // The two known debug-only notes of the framework itself.
    if (s.contains('_TabStyle widget cannot be marked') || s.contains('EXCEPTION CAUGHT BY WIDGET INSPECTOR')) return;
    if (crashes.add(d.exceptionAsString().split('\n').first)) debugPrint('E2E CRASH in $name\n$s');
  };
  try {
    await body();
    if (crashes.isNotEmpty) throw 'crash: ${crashes.join(' / ')}';
    debugPrint('E2E OK   $name');
  } catch (e) {
    final texts = find.byType(Text).evaluate().map((x) => (x.widget as Text).data ?? '').where((x) => x.isNotEmpty).take(30).join(' | ');
    debugPrint('E2E FAIL $name: $e  — screen: $texts');
    failures.add('$name: $e');
  } finally {
    FlutterError.onError = before;
  }
}

/// Scroll the open page or sheet one screen down.
Future<void> _down(WidgetTester t) async {
  final f = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).hitTestable();
  if (f.evaluate().isEmpty) return;
  await t.drag(f.last, const Offset(0, -420), warnIfMissed: false);
  await _pump(t, 1);
}

Future<void> _back(WidgetTester t) async {
  final nav = find.byType(Navigator).evaluate();
  if (nav.isNotEmpty) {
    final s = t.state<NavigatorState>(find.byType(Navigator).first);
    if (s.canPop()) s.pop();
  }
  await _pump(t, 1);
}

Future<void> runFlows(IntegrationTestWidgetsFlutterBinding b, WidgetTester t, String user, Shot shot) async {
  final routes = user == 'admin' ? adminRoutes : staffRoutes;
  var i = 2;
  for (final r in routes) {
    await _step('$user visits $r', () async {
      await _go(t, r);
      await shot(b, t, '${user}_${(i++).toString().padLeft(2, '0')}_$r');
      if (find.byType(ErrorView).evaluate().isNotEmpty) throw 'page shows an error';
      if (user == 'admin') {
        await _down(t);
        await shot(b, t, 'admin_${(i - 1).toString().padLeft(2, '0')}_${r}_more');
      }
    });
  }
  if (user != 'admin') {
    await _step('$user cannot open owner pages', () async {
      for (final r in ['rules-by-ahsan', 'ahsan-account']) {
        await _go(t, r);
        if (find.textContaining('have permission to access this page').evaluate().isEmpty && find.textContaining('Only admin can manage').evaluate().isEmpty) {
          throw '$r is open';
        }
      }
    });
  }
  if (user == 'cashier') {
    await _step('cashier adds a shop cash-in entry', () async {
      final before = await _count('shop_entries');
      await _go(t, 'shop');
      if (!await _waitFor(t, find.byKey(const Key('shop-fab')))) throw 'no entry button';
      await _tap(t, find.byKey(const Key('shop-fab')));
      if (!await _waitFor(t, find.byKey(const Key('f-cash')))) throw 'entry form missing';
      await t.enterText(find.byKey(const Key('f-cash')), '250');
      await _pump(t, 1);
      await shot(b, t, 'cashier_90_entry_form');
      await _tap(t, find.byKey(const Key('f-save')));
      await _pump(t, 3);
      final dup = find.byKey(const Key('dup-continue'));
      if (dup.evaluate().isNotEmpty) await _tap(t, dup);
      await _pump(t, 5);
      final after = await _count('shop_entries');
      if (after != before + 1) throw 'entry not saved ($before → $after)';
    });
  }
  if (user != 'admin') return;

  await _step('admin back goes to the page before', () async {
    await _go(t, 'summary');
    await _go(t, 'reports');
    await _go(t, 'payroll');
    await t.binding.handlePopRoute();
    await _pump(t, 2);
    if (find.byKey(const Key('rep-generate')).evaluate().isEmpty) throw 'Back did not open Reports again';
  });
  await _step('admin a typed form asks before it closes', () async {
    await _go(t, 'shop-management');
    await _tap(t, find.byKey(const Key('shop-add')));
    if (!await _waitFor(t, find.byKey(const Key('shop-name')))) throw 'shop form missing';
    await t.tap(find.byKey(const Key('shop-name')), warnIfMissed: false);
    await _pump(t, 1);
    await t.enterText(find.byKey(const Key('shop-name')), 'E2E not saved');
    await _pump(t, 1);
    await t.binding.handlePopRoute();
    await _pump(t, 2);
    if (!await _leaveForm(t)) throw 'no question before leaving';
    if (find.byKey(const Key('shop-name')).evaluate().isNotEmpty) throw 'form still open';
  });

  await _step('admin shop popups', () async {
    Future<void> close() async {
      t.state<NavigatorState>(find.byType(Navigator).first).popUntil((r) => r.isFirst);
      await _pump(t, 1);
    }

    await _go(t, 'shop');
    if (!await _waitFor(t, find.byKey(const Key('shop-menu')))) throw 'shop page missing';
    await _tap(t, find.byKey(const Key('shop-menu')));
    await _pump(t, 1);
    await shot(b, t, 'admin_shop_1_menu');
    await close();
    await _tap(t, find.byKey(const Key('shop-fab')));
    if (!await _waitFor(t, find.byKey(const Key('f-save')))) throw 'entry form missing';
    await _pump(t, 1);
    await shot(b, t, 'admin_shop_2_form');
    await _tap(t, find.byKey(const Key('kind-delivery')));
    await _pump(t, 1);
    await shot(b, t, 'admin_shop_3_delivery');
    await close();
    await t.longPress(find.byKey(const Key('shop-fab')));
    if (!await _waitFor(t, find.byKey(const Key('dial-expense')), seconds: 5)) throw 'speed dial missing';
    await shot(b, t, 'admin_shop_4_dial');
    await close();
    final row = _keyPrefix('entry-');
    await _tap(t, find.byKey(const Key('type-all'))); // scrolls down to the list
    await _pump(t, 1);
    if (row.evaluate().isEmpty) throw 'no entries in the list';
    {
      await shot(b, t, 'admin_shop_5_list');
      await _tap(t, row);
      if (!await _waitFor(t, find.byKey(const Key('entry-delete')), seconds: 8)) throw 'entry popup missing';
      await _pump(t, 1);
      await shot(b, t, 'admin_shop_5_entry');
      await _tap(t, find.byKey(const Key('entry-delete')));
      await _pump(t, 1);
      if (find.byType(AlertDialog).evaluate().isEmpty) throw 'no question before delete';
      await shot(b, t, 'admin_shop_6_confirm');
      await close();
    }
    await _go(t, 'summary'); // back to the top of the Shop page
    await _go(t, 'shop');
    if (!await _waitFor(t, find.byKey(const Key('shop-menu')))) throw 'shop page missing';
    for (final (item, name) in [('report', '7_report'), ('import', '8_import')]) {
      await _tap(t, find.byKey(const Key('shop-menu')));
      await _pump(t, 1);
      await _tap(t, find.byWidgetPredicate((w) => w is PopupMenuItem<String> && w.value == item));
      await _pump(t, 2);
      await shot(b, t, 'admin_shop_$name');
      await close();
    }
    await _go(t, 'shop-management');
    if (!await _waitFor(t, _keyPrefix('shop-row-'))) throw 'no shops';
    await _tap(t, _keyPrefix('shop-row-'));
    if (!await _waitFor(t, find.byKey(const Key('cashier-add')), seconds: 8)) throw 'shop details missing';
    await _pump(t, 1);
    await shot(b, t, 'admin_shop_9_details');
    await close();
    await _tap(t, find.byKey(const Key('shop-add')));
    if (!await _waitFor(t, find.byKey(const Key('shop-name')), seconds: 8)) throw 'shop form missing';
    await _pump(t, 1);
    await shot(b, t, 'admin_shop_a_add');
    await close();
  });

  await _step('admin new wholesale sale', () async {
    final before = await _count('shop_sales');
    await _go(t, 'store-admin');
    await _tap(t, find.byKey(const Key('wh-tab-sales')));
    await _pump(t, 3);
    await _tap(t, find.byKey(const Key('new-sale')));
    if (!await _waitFor(t, _keyPrefix('pos-p-'))) throw 'no products listed';
    await _tap(t, _keyPrefix('pos-p-').first);
    await _pump(t, 1);
    await shot(b, t, 'admin_90_pos_new');
    await t.tap(find.byKey(const Key('pos-customer')));
    if (!await _waitFor(t, find.text('Test Customer Two'))) throw 'customer picker empty';
    await shot(b, t, 'admin_90_pos_customer');
    await _tap(t, find.text('Test Customer Two').last);
    await _pump(t, 2);
    await _tap(t, find.byKey(const Key('pos-cart')));
    await _pump(t, 2);
    await _tap(t, find.byKey(const Key('pos-paid-full')));
    await _pump(t, 1);
    await shot(b, t, 'admin_90_pos_review');
    await _tap(t, find.byKey(const Key('pos-complete')));
    await _pump(t, 2);
    if (find.text('Continue').evaluate().isNotEmpty) {
      await _tap(t, find.text('Continue'));
    }
    await _pump(t, 6);
    final after = await _count('shop_sales');
    if (after != before + 1) throw 'sale not saved ($before → $after)';
  });

  await _step('admin wholesale pop-ups', () async {
    Future<void> tab(String k) async {
      await _go(t, 'store-admin');
      await _tap(t, find.byKey(Key('wh-tab-$k')));
      await _pump(t, 4);
    }

    Future<void> close() async {
      await t.binding.handlePopRoute();
      await _pump(t, 2);
    }

    await tab('sales');
    await shot(b, t, 'admin_wh_a_sales');
    await t.drag(find.byType(ListView).last, const Offset(0, -330));
    await _pump(t, 1);
    if (!await _waitFor(t, find.byKey(const Key('sale-row-0')))) throw 'no sales listed';
    await _tap(t, find.byKey(const Key('sale-row-0')));
    if (!await _waitFor(t, find.byKey(const Key('sale-edit')))) throw 'sale details missing';
    await shot(b, t, 'admin_wh_b_sale');
    await _tap(t, find.byKey(const Key('sale-edit')));
    if (!await _waitFor(t, find.byKey(const Key('sale-edit-save')))) throw 'sale edit missing';
    await _pump(t, 1);
    await shot(b, t, 'admin_wh_c_sale_edit');
    await _tap(t, find.byKey(const Key('sale-edit-save')));
    if (!await _waitFor(t, find.byKey(const Key('sale-edit')))) throw 'sale edit did not save';
    await close();
    await tab('purchases');
    await shot(b, t, 'admin_wh_d_purchases');
    if (find.byKey(const Key('purchase-row-0')).evaluate().isNotEmpty) {
      await _tap(t, find.byKey(const Key('purchase-row-0')));
      if (!await _waitFor(t, find.byKey(const Key('purchase-edit')))) throw 'purchase details missing';
      await shot(b, t, 'admin_wh_e_purchase');
      await close();
    }
    await tab('customers');
    await shot(b, t, 'admin_wh_f_customers');
    await _tap(t, find.byKey(const Key('cust-row-0')));
    if (!await _waitFor(t, find.byKey(const Key('cust-act-edit')))) throw 'customer details missing';
    await shot(b, t, 'admin_wh_g_customer');
    await _tap(t, find.byKey(const Key('cust-act-edit')));
    if (!await _waitFor(t, find.byKey(const Key('cust-save')))) throw 'customer edit missing';
    await shot(b, t, 'admin_wh_h_customer_edit');
    await _tap(t, find.byKey(const Key('cust-save')));
    await _pump(t, 4);
    await _tap(t, find.byKey(const Key('cust-act-statement')));
    if (!await _waitFor(t, find.byKey(const Key('stmt-payin')))) throw 'statement missing';
    await _pump(t, 3);
    await shot(b, t, 'admin_wh_i_statement');
    await _tap(t, find.text('Customer advances').last);
    await _pump(t, 4);
    await shot(b, t, 'admin_wh_j_advances');
    await close();
    await close();
    await _tap(t, find.byKey(const Key('cust-add')));
    await _pump(t, 1);
    await shot(b, t, 'admin_wh_k_customer_add');
    await close();
    await tab('orders');
    await shot(b, t, 'admin_wh_l_orders');
    await tab('wexpense');
    await shot(b, t, 'admin_wh_m_expenses');
    if (find.byType(ErrorView).evaluate().isNotEmpty) throw 'wholesale page error';
  });

  await _step('admin payment in', () async {
    final before = await _count('pos_payments');
    await _go(t, 'store-admin');
    await _tap(t, find.byKey(const Key('wh-tab-payments')));
    await _pump(t, 3);
    await _tap(t, find.byKey(const Key('payments-payin')));
    if (!await _waitFor(t, find.byKey(const Key('payin-customer')))) throw 'payment form missing';
    await _tap(t, find.byKey(const Key('payin-customer')));
    if (!await _waitFor(t, find.byKey(const Key('cust-search')))) throw 'customer picker missing';
    await _pump(t, 1);
    await _tap(t, find.text('Test Customer One').last);
    if (!await _waitFor(t, find.byKey(const Key('payin-amount')))) throw 'payment dialog missing';
    // A slow emulator can drop the first typing while the customer picker is still closing.
    for (var i = 0; i < 3 && t.widget<TextField>(find.byKey(const Key('payin-amount'))).controller!.text != '50'; i++) {
      await _pump(t, 2);
      await t.enterText(find.byKey(const Key('payin-amount')), '50');
      await _pump(t, 2);
    }
    await shot(b, t, 'admin_91_payin');
    await _tap(t, find.byKey(const Key('payin-save')));
    await _pump(t, 5);
    if (await _count('pos_payments') != before + 1) throw 'payment not saved';
  });

  await _step('admin wholesale expense', () async {
    final before = await _count('wholesale_expenses');
    await _go(t, 'store-admin');
    await _tap(t, find.byKey(const Key('wh-tab-wexpense')));
    await _pump(t, 3);
    await _tap(t, find.byKey(const Key('wexp-add')));
    if (!await _waitFor(t, find.byKey(const Key('wexp-cat')))) throw 'expense form missing';
    await _tap(t, find.byKey(const Key('wexp-cat')));
    await _pump(t, 2);
    await _tap(t, find.byType(DropdownMenuItem<String>).last);
    await _pump(t, 1);
    await t.enterText(find.byKey(const Key('wexp-amount')), '20');
    await _pump(t, 1);
    await shot(b, t, 'admin_92_wexp_form');
    await _tap(t, find.byKey(const Key('wexp-save')));
    await _pump(t, 5);
    if (await _count('wholesale_expenses') != before + 1) throw 'expense not saved';
  });

  await _step('admin purchase tax entry', () async {
    final before = await _count('pt_entries');
    await _go(t, 'purchase-tax');
    if (!await _waitFor(t, find.byKey(const Key('pt-new')))) throw 'no new-entry button';
    await _tap(t, find.byKey(const Key('pt-new')));
    if (!await _waitFor(t, find.byKey(const Key('pt-company')))) throw 'entry form missing';
    await _tap(t, find.byKey(const Key('pt-company')));
    await _pump(t, 2);
    await _tap(t, find.text('Test Supplier Alpha').last);
    await _pump(t, 1);
    await t.enterText(find.byKey(const Key('pt-invoice')), 'E2E-${DateTime.now().millisecondsSinceEpoch}');
    await t.enterText(find.byKey(const Key('pt-amount')), '115');
    await _pump(t, 1);
    // No cash was received for the day, so record it as a due purchase (cash purchases need cash in hand).
    await _tap(t, find.byKey(const Key('pt-pay-due')));
    await _pump(t, 1);
    await shot(b, t, 'admin_91_pt_form');
    await _tap(t, find.byKey(const Key('pt-save')));
    await _pump(t, 6);
    if (await _count('pt_entries') != before + 1) throw 'purchase tax entry not saved';
    final row = find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key as ValueKey<String>).value.startsWith('pt-entry-'));
    await _pump(t, 3);
    await _see(t, row);
    await _pump(t, 1);
    await _tap(t, row.first);
    await _pump(t, 3);
    await shot(b, t, 'admin_91_pt_detail');
    await t.binding.handlePopRoute();
    await _pump(t, 1);
    for (final k in ['verification', 'companies', 'ledger']) {
      await _tap(t, find.byKey(Key('pt-tab-$k')));
      await _pump(t, 4);
      await shot(b, t, 'admin_91_pt_tab_$k');
      if (find.byType(ErrorView).evaluate().isNotEmpty) throw 'purchase tax $k error';
    }
  });

  await _step('admin payroll generate', () async {
    await _go(t, 'payroll');
    final gen = find.byKey(const Key('pay-gen'));
    if (gen.evaluate().isNotEmpty) {
      await _tap(t, gen);
      await _pump(t, 5);
    }
    await shot(b, t, 'admin_92_payroll');
    if ((await db.from('payslips').select('id')).isEmpty) throw 'no payslips created';
  });

  await _step('admin reports generate', () async {
    await _go(t, 'reports');
    await _tap(t, find.byKey(const Key('rep-generate')));
    await _pump(t, 6);
    await shot(b, t, 'admin_93_reports');
    if (find.byType(ErrorView).evaluate().isNotEmpty) throw 'report error';
  });

  await _step('admin profit summary', () async {
    await _go(t, 'profit-summary');
    await _tap(t, find.byKey(const Key('ps-generate')));
    await _pump(t, 6);
    await shot(b, t, 'admin_94_profit');
  });

  Future<void> simpleAdd(String name, String table, String route, List<(String, String?)> steps, {String? openFirst}) => _step(name, () async {
        final before = await _count(table);
        await _go(t, route);
        if (openFirst != null) {
          final f = find.byWidgetPredicate((w) => w.key is ValueKey<String> && RegExp('^$openFirst[0-9a-f]{8}-').hasMatch((w.key as ValueKey<String>).value));
          if (!await _waitFor(t, f)) throw 'nothing to open ($openFirst)';
          await _tap(t, f);
          await _pump(t, 3);
        }
        for (final (key, text) in steps) {
          if (key == steps.last.$1) await shot(b, t, 'admin_f_${name.substring(6).replaceAll(' ', '_')}');
          if (!await _waitFor(t, find.byKey(Key(key)), seconds: 8)) {
            try {
              await t.scrollUntilVisible(find.byKey(Key(key)), 250,
                  scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).last, maxScrolls: 30);
            } catch (_) {}
          }
          if (find.byKey(Key(key)).evaluate().isEmpty) throw 'missing $key';
          if (text == null) {
            await _tap(t, find.byKey(Key(key)));
            await _pump(t, 2);
          } else {
            await t.enterText(find.byKey(Key(key)), text);
            await _pump(t, 1);
          }
        }
        await _pump(t, 4);
        if (await _count(table) != before + 1) throw '$table row not saved';
      });

  await simpleAdd('admin company transaction', 'company_transactions', 'company-transactions', [('ct-add', null), ('ct-amount', '500'), ('ct-save', null)]);
  await _step('admin ahsan account entry', () async {
    final before = await _count('ahsan_account_entries');
    await _go(t, 'ahsan-account');
    await _tap(t, find.byKey(const Key('aa-add')));
    if (!await _waitFor(t, find.byKey(const Key('aa-amount')))) throw 'form missing';
    await t.enterText(find.byKey(const Key('aa-amount')), '75.50');
    await t.enterText(find.byKey(const Key('aa-note')), 'E2E entry');
    await _tap(t, _keyPrefix('aa-cat-'));
    await _pump(t, 1);
    await _tap(t, find.text('Office Expense').last);
    await _pump(t, 1);
    await shot(b, t, 'admin_90_ahsan_form');
    await _tap(t, find.byKey(const Key('aa-save')));
    await _pump(t, 5);
    if (await _count('ahsan_account_entries') != before + 1) throw 'entry not saved';
    await shot(b, t, 'admin_90_ahsan_after');
  });
  await _step('admin print product list page', () async {
    await _go(t, 'products');
    if (!await _waitFor(t, find.byKey(const Key('prod-menu')))) throw 'products menu missing';
    await _tap(t, find.byKey(const Key('prod-menu')));
    await _pump(t, 1);
    await _tap(t, find.text('Print Product List').last);
    if (!await _waitFor(t, find.byKey(const Key('ppl-print')))) throw 'print page missing';
    await shot(b, t, 'admin_90_print_list');
  });
  await _step('admin products, categories, suppliers', () async {
    Future<void> close() async {
      await t.binding.handlePopRoute();
      await _pump(t, 2);
    }

    await _go(t, 'products');
    if (!await _waitFor(t, find.byKey(const Key('prod-row-0')))) throw 'no products listed';
    await shot(b, t, 'admin_wi_a_products');
    await _tap(t, find.byKey(const Key('prod-row-0')));
    if (!await _waitFor(t, find.byKey(const Key('prod-save')))) throw 'product form missing';
    await shot(b, t, 'admin_wi_b_product');
    await _tap(t, find.byKey(const Key('prod-save')));
    await _pump(t, 4);
    if (find.byKey(const Key('prod-save')).evaluate().isNotEmpty) throw 'product not saved';
    await _go(t, 'store-admin');
    await _tap(t, find.byKey(const Key('wh-more')));
    await _pump(t, 1);
    await shot(b, t, 'admin_wi_c_menu');
    await _tap(t, find.byKey(const Key('qa-categories')));
    if (!await _waitFor(t, find.byKey(const Key('cat-add')))) throw 'categories missing';
    await shot(b, t, 'admin_wi_d_categories');
    if (find.byKey(const Key('cat-row-0')).evaluate().isNotEmpty) {
      await _tap(t, find.byKey(const Key('cat-row-0')));
      await _pump(t, 2);
      await shot(b, t, 'admin_wi_e_category');
      await close();
    }
    await _tap(t, find.byKey(const Key('cat-add')));
    await _pump(t, 2);
    await shot(b, t, 'admin_wi_f_category_form');
    await close();
    await close();
    await _tap(t, find.byKey(const Key('wh-more')));
    await _pump(t, 1);
    await _tap(t, find.byKey(const Key('qa-suppliers')));
    if (!await _waitFor(t, find.byKey(const Key('party-add')))) throw 'suppliers missing';
    await shot(b, t, 'admin_wi_g_suppliers');
    await _tap(t, find.byKey(const Key('party-add')));
    if (!await _waitFor(t, find.byKey(const Key('party-name')))) throw 'party form missing';
    await shot(b, t, 'admin_wi_h_supplier_form');
    await close();
    await close();
  });
  await _step('admin stock count and return pop-ups', () async {
    await _go(t, 'stock-count');
    await _pump(t, 3);
    await shot(b, t, 'admin_wj_a_count');
    final start = find.byKey(const Key('sc-start'));
    await _tap(t, start.evaluate().isNotEmpty ? start : find.byKey(const Key('sc-continue')));
    if (!await _waitFor(t, find.byKey(const Key('sc-item-0')))) throw 'no products to count';
    await _pump(t, 2);
    await t.enterText(find.byKey(const Key('sc-item-0')), '7');
    await _pump(t, 4);
    await shot(b, t, 'admin_wj_b_counting');
    await _tap(t, find.byKey(const Key('sc-review')));
    await _pump(t, 4);
    if (find.text('Approve Stock Count').evaluate().isEmpty) throw 'review missing';
    await shot(b, t, 'admin_wj_c_review');
    await t.binding.handlePopRoute();
    await _pump(t, 1);
    await t.pageBack();
    await _pump(t, 4);
    await shot(b, t, 'admin_wj_d_active');
    await _go(t, 'sales-return');
    await _pump(t, 4);
    await shot(b, t, 'admin_wj_e_returns');
    await _tap(t, find.byKey(const Key('sr-new')));
    if (!await _waitFor(t, find.byKey(const Key('sr-customer')))) throw 'return form missing';
    await _tap(t, find.byKey(const Key('sr-customer')));
    if (!await _waitFor(t, find.byKey(const Key('cust-search')))) throw 'customer picker missing';
    await _pump(t, 1);
    await _tap(t, find.text('Test Customer Two').last);
    await _pump(t, 4);
    await shot(b, t, 'admin_wj_f_return_1');
    await _tap(t, find.byKey(const Key('sr-next')));
    await _pump(t, 2);
    await shot(b, t, 'admin_wj_g_return_2');
    final inv = find.textContaining('INV-');
    if (inv.evaluate().isNotEmpty) {
      await _tap(t, inv.first);
      await _pump(t, 4);
      await shot(b, t, 'admin_wj_h_return_3');
    }
    await t.binding.handlePopRoute();
    await _pump(t, 1);
  });
  await _step('admin import from invoice', () async {
    final before = await _count('price_compare_records'), logs = await _count('price_compare_imports');
    final n = DateTime.now().millisecondsSinceEpoch % 1000000;
    await _go(t, 'price-compare');
    await shot(b, t, 'admin_90_price_list');
    await _tap(t, find.byIcon(Lucide.ellipsisVertical).first);
    await _pump(t, 1);
    await shot(b, t, 'admin_90_price_menu');
    await _tap(t, find.text('Import from Invoice').last);
    if (!await _waitFor(t, find.byKey(const Key('pci-company')))) throw 'import page missing';
    await t.enterText(find.byKey(const Key('pci-company')), 'E2E Company');
    await t.enterText(find.byKey(const Key('pci-invoice-no')), 'E2E-$n');
    await t.enterText(find.byKey(const Key('pci-name-0')), 'E2E Import $n');
    await t.enterText(find.byKey(const Key('pci-price-0')), '12.50');
    await _tap(t, find.byKey(const Key('pci-add-line')));
    await _pump(t, 1);
    await _see(t, find.byKey(const Key('pci-name-1')));
    await _pump(t, 1);
    // Same product written differently: must use the product of line 1, not make a second one.
    await t.enterText(find.byKey(const Key('pci-name-1')), 'e2e-import  $n');
    await t.enterText(find.byKey(const Key('pci-price-1')), '13');
    await _pump(t, 1);
    await shot(b, t, 'admin_90_import');
    await _tap(t, find.byKey(const Key('pci-save')));
    await _pump(t, 8);
    if (await _count('price_compare_records') != before + 2) throw 'prices not saved';
    if (await _count('price_compare_imports') != logs + 1) throw 'import not logged';
    final made = await db.from('price_compare_products').select('id').ilike('name', '%e2e%import%$n%');
    if (made.length != 1) throw 'expected 1 product, found ${made.length}';
    final older = {for (final d in await db.from('price_compare_import_drafts').select('id')) d['id']};
    // The same line again: known product, the price jumped, so it is not ticked. Leaving keeps a draft.
    await _tap(t, find.byIcon(Lucide.ellipsisVertical).first);
    await _pump(t, 1);
    await _tap(t, find.text('Import from Invoice').last);
    if (!await _waitFor(t, find.byKey(const Key('pci-company')))) throw 'import page missing (2)';
    await t.enterText(find.byKey(const Key('pci-company')), 'E2E Company');
    FocusManager.instance.primaryFocus?.unfocus(); // closes the company suggestions
    await _pump(t, 2);
    await _see(t, find.byKey(const Key('pci-name-0')));
    await t.enterText(find.byKey(const Key('pci-name-0')), 'E2E Import $n');
    await t.enterText(find.byKey(const Key('pci-price-0')), '99');
    await _pump(t, 5);
    await shot(b, t, 'admin_91_import_jump');
    if (find.textContaining('Check price!').evaluate().isEmpty) throw 'price jump not shown';
    if (t.widget<Checkbox>(find.byKey(const Key('pci-tick-0'))).value != false) throw 'jumped price is ticked';
    await t.pageBack();
    await _pump(t, 4);
    final kept = (await db.from('price_compare_import_drafts').select('id,line_count').eq('company_name', 'E2E Company'))
        .where((d) => !older.contains(d['id']))
        .toList();
    if (kept.length != 1 || kept.first['line_count'] != 1) throw 'draft not kept: $kept';
    await db.from('price_compare_import_drafts').delete().eq('id', kept.first['id']); // only the draft made here
  });
  await _step('admin price compare search and rules', () async {
    await _go(t, 'price-compare');
    await t.enterText(find.byKey(const Key('pc-search')), 'e2e imprt'); // spelling mistake on purpose
    await _pump(t, 5);
    await shot(b, t, 'admin_91_search');
    if (find.textContaining('E2E Import').evaluate().isEmpty) throw 'search did not forgive the spelling';
    if (find.byKey(const Key('pc-right')).evaluate().isEmpty) throw 'feedback bar missing';
    await _tap(t, find.byIcon(Lucide.ellipsisVertical).first);
    await _pump(t, 1);
    await _tap(t, find.text('Matching Rules').last);
    if (!await _waitFor(t, find.byKey(const Key('pcs-find')))) throw 'matching rules missing';
    await t.enterText(find.byKey(const Key('pcs-find')), 'e2e import');
    if (!await _waitFor(t, find.byKey(const Key('pcs-hit-0')))) throw 'product not found in matching rules';
    await _tap(t, find.byKey(const Key('pcs-hit-0')));
    await _pump(t, 3);
    await t.enterText(find.byKey(const Key('mr-voice')), 'e2e bolo');
    await _tap(t, find.byKey(const Key('mr-voice-add')));
    await _pump(t, 4);
    await shot(b, t, 'admin_91_matching_rules');
    final v = await db.from('price_compare_voice_aliases').select('id').eq('heard_key', 'e2e bolo');
    if (v.length != 1) throw 'voice name not saved';
    await db.from('price_compare_voice_aliases').delete().eq('heard_key', 'e2e bolo');
  });
  await simpleAdd('admin employee entry', 'employee_entries', 'employees', [('emp-entry-add', null), ('ee-amount', '100'), ('ee-save', null)],
      openFirst: 'emp-');
  await simpleAdd('admin vault document', 'vault_documents', 'company-vault', [('vault-add', null), ('vd-name', 'E2E Document'), ('vd-save', null)]);
  await _step('admin price compare product', () async {
    final n = DateTime.now().millisecondsSinceEpoch % 1000000, title = 'E2E Juice $n';
    await _go(t, 'price-compare');
    await _tap(t, find.byKey(const Key('pc-add-product')));
    if (!await _waitFor(t, find.byKey(const Key('pp-name')))) throw 'form missing';
    await t.enterText(find.byKey(const Key('pp-name')), title);
    await t.enterText(find.byKey(const Key('pp-pcs')), '12');
    await _pump(t, 1);
    await shot(b, t, 'admin_90_product_form');
    await _tap(t, find.byKey(const Key('pp-save')));
    if (!await _waitFor(t, find.byKey(const Key('pc-add-record')))) throw 'product page did not open';
    await _pump(t, 3); // the "Product added" message lies over the button for a moment
    for (final (co, price) in const [('E2E Alpha', '24'), ('E2E Beta', '30'), ('E2E Alpha', '27')]) {
      await _tap(t, find.byKey(const Key('pc-add-record')));
      if (!await _waitFor(t, find.byKey(const Key('pr-supplier')))) throw 'price form missing';
      await t.enterText(find.byKey(const Key('pr-supplier')), co);
      await t.enterText(find.byKey(const Key('pr-price')), price);
      await _pump(t, 1);
      if (price == '27') await shot(b, t, 'admin_90_price_form');
      await _tap(t, find.byKey(const Key('pr-save')));
      await _pump(t, 4);
    }
    final p = await db.from('price_compare_products').select('id,pcs_per_ctn').eq('name', title).single();
    final recs = await db.from('price_compare_records').select('price_unit').eq('product_id', p['id']);
    if (p['pcs_per_ctn'] != 12 || recs.length != 3) throw 'wrong data saved: $p, ${recs.length} prices';
    await shot(b, t, 'admin_90_product_page');
    if (find.textContaining('27.00').evaluate().isEmpty) throw 'latest price of Alpha not shown';
    await _tap(t, find.byKey(const Key('pc-historical')));
    await _pump(t, 1);
    if (find.textContaining('PC 2.00').evaluate().isEmpty) throw 'lowest piece price not shown';
    await shot(b, t, 'admin_90_product_low');
  });

  await _step('admin daily closing save', () async {
    await _go(t, 'daily-closing');
    await _pump(t, 3);
    try {
      await t.scrollUntilVisible(find.byKey(const Key('holder-0')), 300,
          scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).last, maxScrolls: 40);
    } catch (_) {}
    if (!await _waitFor(t, find.byKey(const Key('holder-0')), seconds: 5)) throw 'closing form missing';
    await t.enterText(find.byKey(const Key('holder-0')), '1000');
    await _pump(t, 1);
    await _tap(t, find.byKey(const Key('closing-save')));
    await _pump(t, 3);
    for (final w in ['Save', 'Confirm', 'Update']) {
      final f = find.widgetWithText(FilledButton, w);
      if (find.byType(AlertDialog).evaluate().isNotEmpty && f.evaluate().isNotEmpty) await _tap(t, f.last);
    }
    await _pump(t, 4);
    if ((await db.from('daily_closings').select('id').limit(1)).isEmpty) throw 'closing not saved';
    // Saved: the next page opens without a question.
    t.state<ShellState>(find.byType(Shell)).go('summary');
    await _pump(t, 2);
    if (await _leaveForm(t)) throw 'asks "Leave without saving?" after the closing was saved';
  });

  await simpleAdd('admin shop management add', 'shops', 'shop-management',
      [('shop-add', null), ('shop-name', 'E2E Shop ${DateTime.now().millisecondsSinceEpoch % 100000}'), ('shop-save', null)]);

  // ---- live-parity UI checks (no sharing / no writes) ----
  await _step('admin global search', () async {
    await _go(t, 'summary');
    await _tap(t, find.byKey(const Key('search')));
    if (!await _waitFor(t, find.byKey(const Key('global-search')))) throw 'search page missing';
    await t.enterText(find.byKey(const Key('global-search')), 'Test');
    await _pump(t, 4);
    await shot(b, t, 'admin_95_search');
    if (find.textContaining('Test').evaluate().length < 2) throw 'no search results';
    await _back(t);
  });
  await _step('admin notification bell', () async {
    await _go(t, 'summary');
    await _tap(t, find.byKey(const Key('bell')));
    if (!await _waitFor(t, find.text('Notifications').last, seconds: 5)) throw 'bell panel missing';
    await shot(b, t, 'admin_96_bell');
    await _back(t);
  });
  await _step('admin working date chip', () async {
    await _go(t, 'summary');
    await _tap(t, find.byKey(const Key('working-date')));
    if (!await _waitFor(t, find.text('Month end'), seconds: 5)) throw 'date sheet missing';
    await _back(t);
  });
  await _step('admin vault tabs', () async {
    await _go(t, 'company-vault');
    for (final tab in ['Expiring Soon', 'Expired', 'Needs Attention', 'Shops', 'No Expiry', 'Archived']) {
      final f = find.textContaining(tab);
      if (f.evaluate().isEmpty) throw 'tab $tab missing';
    }
    await _tap(t, find.textContaining('Shops').first);
    await _pump(t, 2);
    await shot(b, t, 'admin_97_vault_shops');
  });
  await _step('admin rules tabs', () async {
    await _go(t, 'rules-by-ahsan');
    await _pump(t, 3);
    for (final tab in ['Overview', 'Activity', 'Entry Rules', 'Login & Security']) {
      final f = find.widgetWithText(Tab, tab);
      if (f.evaluate().isEmpty) throw 'tab $tab missing';
      await _tap(t, f);
      await _pump(t, 4);
      if (find.byType(ErrorView).evaluate().isNotEmpty) throw '$tab shows an error';
      await shot(b, t, 'admin_98_rules_${tab.split(' ').first.toLowerCase()}');
    }
  });
  await _step('admin users and roles', () async {
    await _go(t, 'rules-by-ahsan');
    await _pump(t, 3);
    await _tap(t, find.byKey(const Key('rba-create-user')));
    await _pump(t, 2);
    await shot(b, t, 'admin_98_user_form');
    await _back(t);
    final menu = _keyPrefix('rba-user-menu-');
    for (var n = 0; n < menu.evaluate().length && n < 6; n++) {
      await t.ensureVisible(menu.at(n));
      await t.tap(menu.at(n), warnIfMissed: false);
      await _pump(t, 1);
      if (find.text('See what this user sees').evaluate().isEmpty) {
        await _back(t);
        continue;
      }
      await shot(b, t, 'admin_98_user_menu');
      await _tap(t, find.text('See what this user sees'));
      await _pump(t, 2);
      await shot(b, t, 'admin_98_user_effective');
      await _back(t);
      await _tap(t, find.text('Manage Access'));
      await _pump(t, 2);
      await shot(b, t, 'admin_98_user_access');
      await _tap(t, find.byKey(const Key('rba-add-role')));
      await _pump(t, 2);
      await shot(b, t, 'admin_98_user_add_role');
      await _back(t);
      await _back(t);
      break;
    }
    await _tap(t, find.widgetWithText(Tab, 'Roles'));
    await _pump(t, 3);
    await shot(b, t, 'admin_98_roles');
    await _tap(t, find.byKey(const Key('role-new')));
    await _pump(t, 2);
    await _tap(t, find.byKey(const Key('role-level-shop')));
    await _pump(t, 1);
    await _tap(t, find.text('View & entry').last);
    await _pump(t, 1);
    await _tap(t, find.text('Shop Page').last);
    await _pump(t, 1);
    await shot(b, t, 'admin_98_role_editor');
    await _back(t);
  });
  await _step('admin live tracking', () async {
    await _go(t, 'live-tracking');
    await _pump(t, 3);
    for (final k in ['report', 'maps', 'play']) {
      await _tap(t, find.byKey(Key('lt-tab-$k')));
      await _pump(t, 4);
      if (find.byType(ErrorView).evaluate().isNotEmpty) throw 'live tracking $k error';
      await shot(b, t, 'admin_97_tracking_$k');
    }
  });
  await _step('admin website settings', () async {
    await _go(t, 'website-settings');
    await _pump(t, 3);
    await _tap(t, find.byKey(const Key('ws-tab-orders')));
    await _pump(t, 2);
    if (find.byType(ErrorView).evaluate().isNotEmpty) throw 'website settings error';
    await shot(b, t, 'admin_97_website_orders');
  });
  await _step('admin invoice settings', () async {
    await _go(t, 'invoice-settings');
    await _pump(t, 3);
    for (final k in ['business', 'footer']) {
      await _tap(t, find.byKey(Key('is-sec-$k')));
      await _pump(t, 2);
      if (find.byType(ErrorView).evaluate().isNotEmpty) throw 'invoice settings error';
      await shot(b, t, 'admin_97_invoice_$k');
    }
  });
  await _step('admin settings sections', () async {
    for (final sec in ['General Settings', 'Appearance & Display', 'Notification Center', 'Offline Mode']) {
      await _go(t, 'settings');
      await _tap(t, find.text(sec));
      await _pump(t, 4);
      if (find.byType(ErrorView).evaluate().isNotEmpty) throw '$sec shows an error';
      await shot(b, t, 'admin_99_settings_${sec.split(' ').first.toLowerCase()}');
    }
  });
  await _step('admin closing assistant', () async {
    await _go(t, 'daily-closing');
    await _tap(t, find.byKey(const Key('closing-analyze')));
    await _pump(t, 2);
    if (find.textContaining('Re-analyze').evaluate().isEmpty) throw 'assistant did not run';
  });
  await _step('admin manual payslips', () async {
    await _go(t, 'payroll');
    await _tap(t, find.byKey(const Key('pay-manual')));
    if (!await _waitFor(t, find.text('Manual pay slips'), seconds: 8)) throw 'manual payslips missing';
    await shot(b, t, 'admin_99_manual_payslips');
    await _back(t);
  });

  await _back(t);
  if (failures.isNotEmpty) debugPrint('E2E FAILURES:\n${failures.join('\n')}');
}
