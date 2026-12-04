// Per-module checks are added here as screens are finished.
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

typedef Shot = Future<void> Function(IntegrationTestWidgetsFlutterBinding b, WidgetTester t, String name);

Future<void> runFlows(IntegrationTestWidgetsFlutterBinding b, WidgetTester t, String user, Shot shot) async {}
