import 'dart:async';

import 'package:flutter/foundation.dart';

/// Set in main(): sends one error to the server, where an admin can read it (Settings › App errors).
Future<void> Function(String where, String error, String? stack)? sendError;

final _sent = <String>{};
bool _sending = false;

/// Records an error that the app deliberately recovers from (optional data, cleanup, best-effort
/// sync). Use instead of an empty `catch (_) {}` so nothing fails silently: it shows up in the
/// device log (adb logcat / flutter logs) with where it happened, and each kind goes to the server once per start.
void logError(String where, Object error, [StackTrace? stack]) {
  debugPrint('[ShRiAh][$where] $error');
  if (stack != null && kDebugMode) debugPrint(stack.toString());
  _report(where, error, stack);
}

/// Without internet everything fails; those errors tell nothing about the app.
bool worthSending(Object error) =>
    !RegExp('SocketException|ClientException|TimeoutException|HandshakeException|HttpException|Failed host lookup|AuthRetryableFetch')
        .hasMatch('${error.runtimeType} $error');

/// Personal data and amounts stay on the phone: quoted values, long numbers, e-mails and row contents are taken out.
String cleanForReport(String s) => s
    .replaceAll(RegExp(r'[\w.+-]+@[\w-]+\.[\w.]+'), '<email>')
    .replaceAll(RegExp(r'\)=\(.*?\)'), ')=(…)')
    .replaceAll(RegExp(r'Failing row contains.*'), 'Failing row …')
    .replaceAll(RegExp(r'eyJ[\w.-]+'), '<token>')
    .replaceAll(RegExp(r'\d{6,}'), '######');

void _report(String where, Object error, StackTrace? stack) {
  final send = sendError;
  if (send == null || _sending || !worthSending(error)) return;
  final text = cleanForReport('$error');
  if (_sent.length >= 20 || !_sent.add('$where|${text.length > 80 ? text.substring(0, 80) : text}')) return;
  _sending = true;
  unawaited(send(where, text, stack?.toString().split('\n').take(25).join('\n')).catchError((_) {}).whenComplete(() => _sending = false));
}
