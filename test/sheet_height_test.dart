import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shriah_erp/ui/widgets.dart';

void main() {
  Future<void> open(WidgetTester t, WidgetBuilder body, {bool searchOnTop = false}) async {
    t.view.physicalSize = const Size(400, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: Builder(
          builder: (c) => TextButton(
                onPressed: () => pushSheet<void>(
                  c,
                  (c) => Scaffold(
                      key: const Key('form'),
                      appBar: const SheetBar(title: Text('Form')),
                      bottomNavigationBar: const SizedBox(height: 60),
                      body: searchOnTop ? Column(children: [const SizedBox(height: 50), Expanded(child: body(c))]) : body(c)),
                ),
                child: const Text('open'),
              )),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
  }

  double h(WidgetTester t) => t.getSize(find.byKey(const Key('form'))).height;

  testWidgets('short form opens as high as its content and grows with it', (t) async {
    var size = 200.0;
    late StateSetter set;
    await open(
        t,
        (_) => StatefulBuilder(builder: (_, s) {
              set = s;
              return ListView(padding: EdgeInsets.zero, children: [SizedBox(height: size)]);
            }));
    expect(h(t), closeTo(56 + 200 + 60, 2));
    set(() => size = 350);
    await t.pumpAndSettle(const Duration(milliseconds: 120));
    await t.pumpAndSettle();
    expect(h(t), closeTo(56 + 350 + 60, 2));
    set(() => size = 150);
    await t.pumpAndSettle(const Duration(milliseconds: 120));
    await t.pumpAndSettle();
    expect(h(t), closeTo(56 + 150 + 60, 2));
  });
  testWidgets('scroll view bodies fit too', (t) async {
    await open(t, (_) => const SingleChildScrollView(child: SizedBox(height: 240)));
    expect(h(t), closeTo(56 + 240 + 60, 2));
  });
  testWidgets('long form stays at most 92 % of the screen', (t) async {
    await open(t, (_) => ListView(children: [for (var i = 0; i < 40; i++) const SizedBox(height: 60)]));
    expect(h(t), lessThanOrEqualTo(736));
    expect(h(t), greaterThan(650));
  });
  testWidgets('page with a fixed part above its list keeps the full height', (t) async {
    await open(t, (_) => ListView(children: const [SizedBox(height: 100)]), searchOnTop: true);
    expect(h(t), greaterThan(650));
  });
}
