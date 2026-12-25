// Regression tests of the December 2026 stabilization. The issue number is in each name.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shriah_erp/core/app_update.dart';
import 'package:shriah_erp/core/errors.dart';
import 'package:shriah_erp/core/format.dart';
import 'package:shriah_erp/core/log.dart';
import 'package:shriah_erp/core/num_input.dart';
import 'package:shriah_erp/core/once.dart';
import 'package:shriah_erp/data/books.dart';
import 'package:shriah_erp/logic/money.dart';
import 'package:shriah_erp/logic/payments.dart';
import 'package:shriah_erp/logic/shop_totals.dart';
import 'package:shriah_erp/ui/kept_pages.dart';
import 'package:shriah_erp/ui/load_state.dart';
import 'package:shriah_erp/ui/lucide.dart';
import 'package:shriah_erp/ui/unsaved.dart';
import 'package:shriah_erp/ui/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

void main() {
  group('ARC-02 money rows have one door', () {
    test('no screen writes a money table itself', () {
      final own = RegExp("from\\('(${Books.all.map((b) => b.table).join('|')})'\\)\\s*\\.(insert|update|delete|upsert)\\(");
      for (final f in [Directory('lib/screens'), Directory('lib/ui')]
          .expand((d) => d.listSync(recursive: true))
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))) {
        expect(own.hasMatch(f.readAsStringSync()), isFalse, reason: '${f.path}: use Books');
      }
    });
    test('an edit is never "saved" when nothing was changed', () {
      // An update by id must go through mustChange, a Book, or ask for the row back.
      final bare = RegExp(r"(?<!mustChange\()db\s*\.from\([^()]+\)\s*\.update\(\{[^{}]*\}\)\s*\.eq\('id', [^()]+\);");
      // The count goes on without its mark, and a missing picture link is only looked up again.
      final allowed = ["update({'status': 'in_progress'})", "update({'image_url': clean})"];
      for (final f in Directory('lib/screens').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
        for (final m in bare.allMatches(f.readAsStringSync())) {
          expect(allowed.any(m[0]!.contains), isTrue, reason: '${f.path}: ${m[0]}');
        }
      }
    });
    test('a broken number is refused before it is sent', () {
      expect(() => Book.checked({'amount': double.infinity}), throwsA(isA<InputError>()));
      expect(() => Book.checked({'amount': double.nan}), throwsA(isA<InputError>()));
      expect(Book.checked({'amount': 12.5, 'notes': null})['amount'], 12.5);
    });
  });

  group('MON-20 numbers people type', () {
    test('commas, Bengali and Arabic digits', () {
      const ok = {'12.5': 12.5, '12,5': 12.5, '1,250': 1250, '1,250.50': 1250.5, '1,250,000': 1250000, '১২.৫': 12.5, '١٢٫٥': 12.5, ' 7 ': 7, '.5': .5, '3.': 3};
      ok.forEach((k, v) => expect(parseNum(k), v, reason: k));
    });
    test('unclear text is no number, and never 0', () {
      for (final t in ['', 'abc', '1.2.3', '12a', '1,25,0', '-5', '1e5']) {
        expect(parseNum(t), isNull, reason: t);
      }
      expect(parseNum('-5', negative: true), -5);
      expect(needNum('', 'Paid'), 0);
      expect(() => needNum('12,34,5', 'Paid'), throwsA(isA<InputError>()));
    });
  });

  group('DAT-03 one tap, one entry', () {
    final url = Uri.parse('https://x.supabase.co/rest/v1/shop_purchases');
    test('what is guarded', () {
      expect(onceKey('POST', url, '{"a":1}'), isNotNull);
      expect(onceKey('PATCH', url, '{"a":1}'), isNull);
      expect(onceKey('POST', Uri.parse('https://x.supabase.co/rest/v1/rpc/payroll_mark_paid'), '{}'), isNotNull);
      expect(onceKey('POST', Uri.parse('https://x.supabase.co/rest/v1/rpc/customer_balances'), '{}'), isNull);
    });
    test('a second identical save gets the first answer; later it is a new save', () async {
      var t = DateTime(2026), sent = 0;
      final o = SendOnce(now: () => t);
      final wait = Completer<http.Response>();
      final a = o.run('k', () {
        sent++;
        return wait.future;
      });
      expect(o.running('k'), isNotNull);
      wait.complete(http.Response('[]', 201));
      await a;
      t = t.add(const Duration(seconds: 3));
      expect((await o.running('k')!).statusCode, 201);
      t = t.add(const Duration(seconds: 10));
      expect(o.running('k'), isNull);
      expect(sent, 1);
    });
    test('after a failure the retry uses the same row ids', () async {
      final o = SendOnce();
      o.keepIds('k', ['id-1']);
      await o.run('k', () async => http.Response('', 500));
      expect(o.running('k'), isNull);
      expect(o.idsOf('k'), ['id-1']);
      await o.run('k', () async => http.Response('', 201));
      expect(o.idsOf('k'), isNull);
    });
    testWidgets('SaveButton runs once however fast it is tapped', (tester) async {
      var saves = 0;
      final done = Completer<void>();
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: SaveButton(
                  onPressed: () {
                    saves++;
                    return done.future;
                  },
                  child: const Text('Save')))));
      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.tap(find.byType(SaveButton), warnIfMissed: false);
      await tester.pump();
      expect(saves, 1);
      done.complete();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      expect(saves, 2);
    });
  });

  group('MON-03/MON-13 one sale formula', () {
    test('cash + bank + credit − old dues; the machine total is only compared', () {
      final e = {'pos_sale': 1000, 'cash_sale': 700, 'bank_sale': 250, 'credit_sale': 100, 'due_receivable': 50};
      expect((shopSale(e), shopPlusMinus(e)), (1000.0, 0.0));
      expect(shopSale({'cash_sale': .1, 'bank_sale': .2}), .3);
      expect(
          shopSaleOf([
            e,
            {'cash_sale': '5.5'}
          ]),
          1005.5);
    });
  });

  test('MON-19 what a payment row means', () {
    expect(paymentMeaning('sale_partial', 'cash'), (label: 'Sale payment', flow: PayFlow.moneyIn));
    expect(paymentMeaning('payment_in', 'return_credit').flow, PayFlow.noCash);
    expect(paymentMeaning('refund', null), (label: 'Refund', flow: PayFlow.moneyOut));
    final l = [
      {'kind': 'payment_in', 'amount': 100},
      {'kind': 'sale_partial', 'amount': 40},
      {'kind': 'payment_in', 'method': 'return_credit', 'amount': 7},
      {'kind': 'refund', 'amount': 5}
    ];
    expect((moneyIn(l), moneyOut(l)), (140.0, 5.0));
  });

  group('MON-05/MON-21 a return follows the discount', () {
    test('part, then the rest: together exactly the bill', () {
      // 3 pieces at 100, discount 50: the bill was 250.
      final first = returnNet(gross: 100, subtotal: 300, total: 250, returnedBefore: 0, lastPieces: false);
      expect(first, 83.33);
      expect(returnNet(gross: 200, subtotal: 300, total: 250, returnedBefore: first, lastPieces: true), 166.67);
    });
    test(
        'never more than what is left of the bill', () => expect(returnNet(gross: 500, subtotal: 300, total: 250, returnedBefore: 200, lastPieces: false), 50));
  });

  test('MON-24 a quantity keeps its decimals', () => expect([1.5, 2.0, .333, 12.25].map(qtyText), ['1.5', '2', '0.333', '12.25']));

  test('FUN-03 invoice time is Saudi time, once', () {
    // 18:30 UTC is 21:30 in Makkah the same day.
    expect(fmtDateTime(DateTime.parse('2026-12-24T18:30:00Z').toUtc()), '24 Dec 2026, 09:30 PM');
  });

  group('MON-12 a part that did not load is not 0', () {
    test('sums', () {
      expect(sumKnown([1, null]), isNull);
      expect(sumKnown([1, 2.5]), 3.5);
    });
    test('the missing part has a name', () async {
      final p = LoadParts();
      expect(await p.get('Shops', () async => throw Exception('x')), isNull);
      expect(await p.get('Bank', () async => 5), 5);
      expect(p.failed, ['Shops']);
    });
    testWidgets('Money shows a dash', (t) async {
      await t.pumpWidget(const MaterialApp(home: Money(null)));
      expect(find.textContaining('—'), findsOneWidget);
    });
  });

  group('REL-02/REL-03/SEC-07 updates', () {
    const url = 'https://github.com/shriah28-collab/shriah-flutter/releases/download/x/app.apk';
    test('newer, required, step by step', () {
      expect(readUpdate({'build': 5, 'url': url}, current: 5, phone: 0), isNull);
      expect(readUpdate({'build': 6, 'url': url}, current: 5, phone: 99)!.required, isFalse);
      expect(readUpdate({'build': 6, 'min_build': 6, 'rollout': 0, 'url': url}, current: 5, phone: 99)!.required, isTrue);
      expect(readUpdate({'build': 6, 'rollout': 20, 'url': url}, current: 5, phone: 20), isNull);
      expect(readUpdate({'build': 6, 'rollout': 20, 'url': url}, current: 5, phone: 19), isNotNull);
    });
    test('PERF-06 a 32-bit phone gets its own file', () {
      final j = {'build': 6, 'url': url, 'url_arm32': url.replaceAll('app.apk', 'app32.apk')};
      expect(readUpdate(j, current: 5, phone: 0, arm32: true)!.url, endsWith('app32.apk'));
      expect(readUpdate(j, current: 5, phone: 0)!.url, endsWith('app.apk'));
    });
    test('a link to anywhere else is refused', () => expect(readUpdate({'build': 9, 'url': 'https://evil.example/app.apk'}, current: 5, phone: 0), isNull));
  });

  test('DAT-07 an edit sends only what changed', () {
    expect(changedOnly({'name': 'A', 'phone': '1', 'stock': 5}, {'name': 'A', 'phone': '2', 'stock': 5}), {'phone': '2'});
  });

  group('UX-03 errors in plain words', () {
    PostgrestException pg(String code, String m, [Object? d]) => PostgrestException(message: m, code: code, details: d);
    test('database codes', () {
      expect(plainError(pg('42501', 'new row violates row-level security policy for table "x"')).text, noPermission);
      expect(plainError(pg('42501', 'Only a Super Admin can do this')).text, 'Only a Super Admin can do this');
      expect(plainError(pg('23505', 'duplicate key value violates unique constraint "a"', 'Key (item_code)=(123) already exists.')),
          (text: 'This is already saved, it cannot be added twice.', detail: '123'));
      expect(plainError(pg('23514', 'new row for relation "shop_entries" violates check constraint "shop_entries_not_negative"')).text,
          'An amount cannot be negative.');
      expect(plainError(pg('P0001', 'Return qty for Rice, 5kg exceeds remaining (max 2)')).text, 'Return qty for Rice, 5kg exceeds remaining (max 2)');
      expect(plainError(pg('23514', 'CREDIT_LIMIT: this customer already owes 900.50, the limit is 1000.00.')).detail, '900.50 / 1000.00');
      expect(plainError(pg('PGRST202', 'Could not find the function')).text, contains('newer server'));
    });
    test('no program text reaches the user', () {
      expect(plainError(TimeoutException('x')).text, noInternet);
      expect(plainError(TypeError()).text, isNot(contains('TypeError')));
      expect(plainError(Exception('Pick a shop')).text, 'Pick a shop');
    });
  });

  test('REL-01 a report holds no personal data, and no internet is not reported', () {
    expect(cleanForReport('Key (phone)=(0553687388) a@b.com 123456789 eyJabc.def'), 'Key (phone)=(…) <email> ###### <token>');
    expect(worthSending(TimeoutException('x')), isFalse);
    expect(worthSending(StateError('x')), isTrue);
  });

  group('UX-01 pages stay as they were', () {
    test('Back goes to the page before, without repeats', () {
      final h = PageHistory()
        ..leave('summary', to: 'shop')
        ..leave('shop', to: 'reports')
        ..leave('reports', to: 'shop');
      expect([h.back(), h.back(), h.back()], ['reports', 'summary', null]);
    });
    testWidgets('a page keeps its state and is told when it is shown again', (t) async {
      final loads = <String, int>{};
      Widget app(String route) => MaterialApp(home: KeptPages(route: route, refresh: 0, build: (c, r) => _Page(r, loads)));
      await t.pumpWidget(app('shop'));
      await t.enterText(find.byType(TextField), 'filter');
      await t.pumpWidget(app('reports'));
      await t.pump();
      expect(find.text('filter'), findsNothing);
      await t.pumpWidget(app('shop'));
      await t.pump();
      expect(find.text('filter'), findsOneWidget);
      expect(loads, {'shop': 2, 'reports': 1});
      // a form page is always built new
      await t.pumpWidget(app('daily-closing'));
      await t.enterText(find.byType(TextField), 'x');
      await t.pumpWidget(app('shop'));
      await t.pumpWidget(app('daily-closing'));
      expect(find.text('x'), findsNothing);
    });
  });

  group('UX-02 nothing typed is thrown away by a wrong tap', () {
    Future<void> open(WidgetTester t, Widget form) async {
      await t.pumpWidget(
          MaterialApp(home: Scaffold(body: Builder(builder: (c) => TextButton(onPressed: () => showSheet<void>(c, (_) => form), child: const Text('open'))))));
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
    }

    Widget form({InputDecoration? look}) =>
        Column(mainAxisSize: MainAxisSize.min, children: [const PopupTitle('Form'), Material(child: TextField(key: const Key('f'), decoration: look))]);

    testWidgets('asks when something was typed, and stays when the answer is no', (t) async {
      await open(t, form());
      await t.enterText(find.byKey(const Key('f')), '125');
      await t.pumpAndSettle();
      await t.tap(find.byType(RoundClose));
      await t.pumpAndSettle();
      expect(find.text('Leave without saving?'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(find.text('125'), findsOneWidget);
      await t.tap(find.byType(RoundClose));
      await t.pumpAndSettle();
      await t.tap(find.text('Leave'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('f')), findsNothing);
    });
    testWidgets('a page form that was saved does not ask, and the next page starts clean', (t) async {
      final guard = GlobalKey<UnsavedGuardState>();
      late BuildContext inner;
      await t.pumpWidget(MaterialApp(
          home: Scaffold(
              body: UnsavedGuard(
                  key: guard,
                  route: false,
                  child: Builder(builder: (c) {
                    inner = c;
                    return const TextField();
                  })))));
      await t.tap(find.byType(TextField));
      await t.pump();
      await t.enterText(find.byType(TextField), '1000');
      await t.pump();
      expect(guard.currentState!.dirty, isTrue);
      UnsavedGuard.saved(inner);
      await t.pump();
      expect(await guard.currentState!.leave(), isTrue);
      await t.enterText(find.byType(TextField), '1200');
      expect(guard.currentState!.dirty, isTrue);
      guard.currentState!.forget();
      expect(guard.currentState!.dirty, isFalse);
    });

    testWidgets('a page that closes itself is closed once, not together with the page below', (t) async {
      final nav = GlobalKey<NavigatorState>();
      await t.pumpWidget(MaterialApp(navigatorKey: nav, home: const Text('home')));
      nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Text('list')));
      await t.pumpAndSettle();
      nav.currentState!.push(MaterialPageRoute<bool>(
          builder: (_) => UnsavedGuard(
              child: Builder(
                  builder: (c) => PopScope(
                      canPop: false,
                      onPopInvokedWithResult: (done, _) => done ? null : Navigator.pop(c, true),
                      child: const Text('details'))))));
      await t.pumpAndSettle();
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('details'), findsNothing);
      expect(find.text('list'), findsOneWidget);
    });

    testWidgets('a cart is reported while the page is being built', (t) async {
      final guard = GlobalKey<UnsavedGuardState>();
      await t.pumpWidget(MaterialApp(
          home: UnsavedGuard(
              key: guard,
              child: Builder(builder: (c) {
                UnsavedGuard.mark(c, true);
                return const Text('cart');
              }))));
      await t.pump();
      expect(t.takeException(), isNull);
      expect(guard.currentState!.dirty, isTrue);
    });

    testWidgets('a long press on the round button reaches the page', (t) async {
      var dial = 0;
      await t.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: GestureDetector(onLongPress: () => dial++, child: RoundFab(icon: Lucide.plus, tooltip: 'New sale', onPressed: () {}))))));
      await t.longPress(find.byType(RoundFab));
      await t.pumpAndSettle();
      expect(dial, 1);
    });

    testWidgets('closes at once when nothing was typed or it is only a search', (t) async {
      await open(t, form());
      await t.tap(find.byType(RoundClose));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('f')), findsNothing);
      await open(t, form(look: const InputDecoration(prefixIcon: Icon(Lucide.search))));
      await t.enterText(find.byKey(const Key('f')), 'rice');
      await t.pumpAndSettle();
      await t.tap(find.byType(RoundClose));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('f')), findsNothing);
    });
  });

  testWidgets('UI-01 the floating button goes away while the list moves down', (t) async {
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            floatingActionButton: AddFab(onPressed: () {}), body: ListView(children: [for (var i = 0; i < 60; i++) SizedBox(height: 60, child: Text('$i'))]))));
    double shown() => t.widget<AnimatedOpacity>(find.descendant(of: find.byType(HideOnScroll), matching: find.byType(AnimatedOpacity))).opacity;
    expect(shown(), 1);
    await t.drag(find.byType(ListView), const Offset(0, -300));
    await t.pumpAndSettle();
    expect(shown(), 0);
    await t.drag(find.byType(ListView), const Offset(0, 100));
    await t.pumpAndSettle();
    expect(shown(), 1);
  });

  testWidgets('PERF-03 a long list builds the first rows only', (t) async {
    var built = 0;
    await t.pumpWidget(MaterialApp(
        home: SingleChildScrollView(
            child: MoreRows(
                count: 500,
                row: (i) {
                  built++;
                  return Text('$i');
                }))));
    expect(built, 60);
    expect(find.textContaining('(440)'), findsOneWidget);
  });

  test('UI-06 text sizes and corners come from one scale', () {
    const fonts = {'12', '13', '14', '15', '16', '18', '20', '22', '24', '28'}, corners = {'4', '8', '12', '16', '24', '99'};
    // Printed papers, shared pictures and the map keep their own sizes.
    const own = {'invoice.dart', 'payslip_pdf.dart', 'share_pictures.dart', 'track_map.dart', 'track_map_mark_widget.dart', 'share_card.dart'};
    final odd = <String>[];
    for (final f in [...Directory('lib/screens').listSync(recursive: true), ...Directory('lib/ui').listSync()].whereType<File>()) {
      if (!f.path.endsWith('.dart') || own.contains(f.uri.pathSegments.last)) continue;
      final s = f.readAsStringSync();
      odd.addAll(RegExp(r'fontSize: ([\d.]+)')
          .allMatches(s)
          .map((m) => m[1]!)
          .where((v) => double.parse(v) < 29 && !fonts.contains(v))
          .map((v) => '${f.path}: font $v'));
      odd.addAll(RegExp(r'Radius\.circular\(([\d.]+)\)').allMatches(s).map((m) => m[1]!).where((v) => !corners.contains(v)).map((v) => '${f.path}: corner $v'));
    }
    expect(odd, isEmpty);
  });

  test('I18N-01 every text has a Bengali and an Arabic translation', () {
    final table = <String, List<String>>{
      for (final l in File('assets/i18n.tsv').readAsLinesSync().map((l) => l.split('\t')))
        if (l.length >= 3) l[0].trim(): [l[1].trim(), l[2].trim()],
    };
    final missing = <String>{
      for (final e in table.entries)
        if (e.value.any((v) => v.isEmpty)) e.key
    };
    final direct = RegExp(
        r'''\b(?:tr|toast|EmptyState|FieldLabel|SmallCaps|PopupTitle|SheetTitle|FormLabel|InputError|MissingParts)\(\s*(?:const \[)?'((?:[^'\\$]|\\.)*)'\s*[,)\]]''');
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      for (final m in direct.allMatches(f.readAsStringSync())) {
        final t = m[1]!.replaceAll(r"\'", "'").trim();
        if (RegExp('[A-Za-z]{3}').hasMatch(t) && !table.containsKey(t)) missing.add('$t   (${f.path})');
      }
    }
    expect(missing, isEmpty);
  });

  test('I18N-01 texts that reach the screen through a list or a parameter are translated too', () {
    final known = {
      for (final f in ['assets/i18n.tsv', 'test/fixtures/english_only.txt'])
        for (final l in File(f).readAsLinesSync()) l.split('\t').first.trim().toLowerCase(),
    };
    const own = ['/logic/', 'rba_registry', 'payslip_pdf', 'zatca', 'offline', 'core/log', 'export_kit', 'config.dart', 'share_auth'];
    final literal = RegExp(r"(?<![\w)\]r])'((?:[^'\\]|\\.)*)'"), missing = <String>{};
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart') && !own.any(f.path.contains))) {
      for (final line in f.readAsLinesSync().map((l) => l.trim())) {
        if (line.startsWith('//') || line.toLowerCase().contains('pdf') || RegExp(r'logError\(|RegExp\(|DateFormat\(|pw\.').hasMatch(line)) continue;
        for (final m in literal.allMatches(line)) {
          final t = m[1]!.replaceAll(r"\'", "'").trim(), before = line.substring(m.start < 26 ? 0 : m.start - 26, m.start);
          if (t.contains(r'$') || !RegExp(r'^([A-Z][A-Za-z]{2}|[A-Z] [a-z])').hasMatch(t) || known.contains(t.toLowerCase())) continue;
          if (RegExp(r'[{}<>=_;/]|\.dart|^[A-Z][a-zA-Z]+\d*$').hasMatch(t) && !RegExp(r'^[A-Z][a-z]+$').hasMatch(t)) continue;
          if (RegExp(r'fontFamily|Family: |Key\(|\[$|case |== |!= ').hasMatch(before)) continue;
          missing.add('$t   (${f.path})');
        }
      }
    }
    expect(missing, isEmpty);
  });

  test('A11Y-02 every icon button has a name', () {
    final odd = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      final s = f.readAsStringSync();
      for (final m in RegExp(r'\bIconButton(\.(?!styleFrom)\w+)?\(').allMatches(s)) {
        var d = 1, k = m.end;
        while (d > 0) {
          d += s[k] == '('
              ? 1
              : s[k] == ')'
                  ? -1
                  : 0;
          k++;
        }
        if (!s.substring(m.start, k).contains('tooltip:')) odd.add('${f.path}:${'\n'.allMatches(s.substring(0, m.start)).length + 1}');
      }
    }
    expect(odd, isEmpty);
  });

  test('FUN-06 a typed bracket or comma does not break the search', () => expect(searchTerm('  rice (5kg), "x"%'), 'rice 5kg x'));
}

class _Page extends StatefulWidget {
  final String name;
  final Map<String, int> loads;
  const _Page(this.name, this.loads);
  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> with ReloadOnShow {
  @override
  void initState() {
    super.initState();
    onShown();
  }

  @override
  void onShown() => widget.loads[widget.name] = (widget.loads[widget.name] ?? 0) + 1;

  @override
  Widget build(BuildContext context) => const Material(child: TextField());
}
