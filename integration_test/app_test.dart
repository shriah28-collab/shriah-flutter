// Runs on an Android emulator in CI against the TEST database only.
// Test accounts exist only in the test project (shriah-flutter-test).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shriah_erp/core/session.dart';
import 'package:shriah_erp/main.dart' as app;
import 'package:shriah_erp/screens/shell.dart';

import 'flows.dart';

// Test-account passwords come from the E2E_ACCOUNTS GitHub secret ("admin:pw,cashier:pw,...")
// passed with --dart-define. They are not kept in the code.
const _accountsDefine = String.fromEnvironment('E2E_ACCOUNTS');
final Map<String, String> accounts = {
  for (final pair in _accountsDefine.split(',').where((x) => x.contains(':')))
    pair.substring(0, pair.indexOf(':')).trim(): pair.substring(pair.indexOf(':') + 1).trim(),
};

Future<void> pumpFor(WidgetTester t, Duration d) async {
  final end = DateTime.now().add(d);
  while (DateTime.now().isBefore(end)) {
    await t.pump(const Duration(milliseconds: 200));
  }
}

Future<void> waitFor(WidgetTester t, Finder f, {int seconds = 25}) async {
  final end = DateTime.now().add(Duration(seconds: seconds));
  while (DateTime.now().isBefore(end)) {
    await t.pump(const Duration(milliseconds: 250));
    if (f.evaluate().isNotEmpty) return;
  }
  throw TestFailure('Timed out waiting for $f');
}

Future<void> shot(IntegrationTestWidgetsFlutterBinding b, WidgetTester t, String name) async {
  await t.pump(const Duration(milliseconds: 300));
  try {
    await b.takeScreenshot(name);
  } catch (e) {
    debugPrint('screenshot $name failed: $e');
  }
}

Future<void> tapSubmit(WidgetTester t) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await pumpFor(t, const Duration(seconds: 1));
  await t.ensureVisible(find.byKey(const Key('login-submit')));
  await t.pump();
  await t.tap(find.byKey(const Key('login-submit')));
}

Future<void> login(WidgetTester t, String user) async {
  await waitFor(t, find.byKey(const Key('login-id')));
  await t.enterText(find.byKey(const Key('login-id')), user);
  await t.enterText(find.byKey(const Key('login-pw')), accounts[user]!);
  await tapSubmit(t);
  try {
    await waitFor(t, find.byType(Shell), seconds: 40);
  } catch (e) {
    final texts = find.byType(Text).evaluate().map((e) => (e.widget as Text).data ?? '').where((x) => x.isNotEmpty).take(40).join(' | ');
    debugPrint('LOGIN-DEBUG user=$user signedIn=${AppSession.instance.user != null} access=${AppSession.instance.access != null} screen: $texts');
    rethrow;
  }
  await pumpFor(t, const Duration(seconds: 3));
  // Someone may have switched location tracking on for this test user (the emulator has no
  // location permission): an admin can skip the "Allow location" screen.
  if (find.byKey(const Key('loc-skip')).evaluate().isNotEmpty) {
    await t.tap(find.byKey(const Key('loc-skip')));
    await pumpFor(t, const Duration(seconds: 1));
  }
}

Future<void> logout(WidgetTester t) async {
  await AppSession.instance.signOut();
  await pumpFor(t, const Duration(seconds: 2));
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('ShRiAh ERP flows', (t) async {
    expect(accounts.keys.toSet(), {'admin', 'cashier', 'wholesaler', 'purchaser', 'verifier'},
        reason: 'E2E_ACCOUNTS secret is missing or incomplete (Settings → Secrets and variables → Actions).');
    final origOnError = FlutterError.onError;
    // Debug-only framework assertion when a route is pushed over a TabBarView that sits on a
    // non-zero tab (TickerMode change -> jumpToPage rounding). Harmless in release builds.
    FlutterError.onError = (d) {
      if (d.toString().contains('_TabStyle widget cannot be marked as needing to build')) return;
      origOnError?.call(d);
    };
    app.main();
    await pumpFor(t, const Duration(seconds: 4));
    await binding.convertFlutterSurfaceToImage();
    await t.pump();
    await shot(binding, t, '00_login');

    // Wrong password must be refused.
    await waitFor(t, find.byKey(const Key('login-id')));
    await t.enterText(find.byKey(const Key('login-id')), 'admin');
    await t.enterText(find.byKey(const Key('login-pw')), 'wrong-password');
    await tapSubmit(t);
    await pumpFor(t, const Duration(seconds: 5));
    expect(AppSession.instance.user, isNull, reason: 'wrong password must not sign in');

    String? cashier;
    for (final user in ['admin', 'cashier', 'wholesaler', 'purchaser', 'verifier']) {
      await login(t, user);
      expect(AppSession.instance.access, isNotNull, reason: '$user access loaded');
      await shot(binding, t, '${user}_01_home');
      if (user == 'admin') await rememberNewest();
      if (user == 'cashier') cashier = AppSession.instance.user!.id;
      await runFlows(binding, t, user, shot);
      if (user == 'admin') await runLooks(binding, t, shot);
      if (user == 'admin') await cleanUp();
      await logout(t);
    }
    // A cashier may not delete, so the owner takes away what the cashier made.
    await login(t, 'admin');
    await cleanUp(by: cashier);
    await logout(t);
    FlutterError.onError = origOnError;
    expect(failures, isEmpty, reason: failures.join('\n'));
  });
}
