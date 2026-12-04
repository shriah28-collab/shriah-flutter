import 'package:flutter/foundation.dart';

/// Records an error that the app deliberately recovers from (optional data, cleanup, best-effort
/// sync). Use instead of an empty `catch (_) {}` so nothing fails silently: it shows up in the
/// device log (adb logcat / flutter logs) with where it happened.
void logError(String where, Object error, [StackTrace? stack]) {
  debugPrint('[ShRiAh][$where] $error');
  if (stack != null && kDebugMode) debugPrint(stack.toString());
}
