// Runs on an Android emulator in CI against the TEST database only.
// Test accounts exist only in the test project (shriah-flutter-test).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shriah_erp/core/session.dart';
import 'package:shriah_erp/main.dart' as app;
import 'package:shriah_erp/screens/shell.dart';

import 'flows.dart';

const accounts = {
  'admin': 'hOen5xYACw',
  'cashier': '3cMxoPjPkV',
  'wholesaler': '3Tcb8oSEUz',
  'purchaser': 'NdrLhVH4FN',
  'verifier': 'soTBY2mzJD',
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
}

Future<void> logout(WidgetTester t) async {
  await AppSession.instance.signOut();
  await pumpFor(t, const Duration(seconds: 2));
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('ShRiAh ERP flows', (t) async {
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

    for (final user in ['admin', 'cashier', 'wholesaler']) {
      await login(t, user);
      expect(AppSession.instance.access, isNotNull, reason: '$user access loaded');
      await shot(binding, t, '${user}_01_home');
      await runFlows(binding, t, user, shot);
      await logout(t);
    }
    FlutterError.onError = origOnError;
    expect(failures, isEmpty, reason: failures.join('\n'));
  });
}
