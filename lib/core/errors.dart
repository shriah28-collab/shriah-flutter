// What went wrong, in words the user understands. The technical text goes to the error log only.
import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'num_input.dart';

/// [text] is a key for tr(); [detail] is shown after it as it is (a value, a number).
typedef PlainError = ({String text, String? detail});

const _byCode = {
  '23503': 'Other records still use this, so it cannot be removed.',
  '22P02': 'One of the values has the wrong form. Check the numbers and dates.',
  '22003': 'One of the numbers is too big.',
  '22007': 'One of the dates is not correct.',
  '22008': 'One of the dates is not correct.',
  '40001': 'The server is busy. Try again.',
  '40P01': 'The server is busy. Try again.',
  '55P03': 'The server is busy. Try again.',
  '57014': 'The server took too long. Try again.',
  '53300': 'The server is busy. Try again.',
  'PGRST116': 'This record was not found. It may have been deleted.',
  'PGRST301': 'Your sign-in has expired. Sign in again.',
  'PGRST303': 'Your sign-in has expired. Sign in again.',
  '42703': 'This part of the app needs a newer server or a newer app. Tell the admin.',
  '42P01': 'This part of the app needs a newer server or a newer app. Tell the admin.',
  '42883': 'This part of the app needs a newer server or a newer app. Tell the admin.',
  'PGRST202': 'This part of the app needs a newer server or a newer app. Tell the admin.',
  'PGRST204': 'This part of the app needs a newer server or a newer app. Tell the admin.',
  'PGRST205': 'This part of the app needs a newer server or a newer app. Tell the admin.',
};
const noInternet = 'No internet, or the connection is too slow. Check it and try again.';
const noPermission = "You don't have permission to do this.";

bool isConnectionError(Object e) =>
    e is SocketException ||
    e is http.ClientException ||
    e is HandshakeException ||
    e is TimeoutException ||
    e is HttpException ||
    e is AuthRetryableFetchException;

/// Text of a rule we wrote ourselves in the database ("Return qty for … exceeds remaining"), not of the database program.
bool _ownWords(String m) =>
    m.isNotEmpty &&
    !RegExp(r'violates|permission denied|relation "|column "|row-level|syntax error|null value in|duplicate key', caseSensitive: false).hasMatch(m);

PlainError plainError(Object e) {
  if (e is InputError) return (text: e.message, detail: null);
  if (isConnectionError(e)) return (text: noInternet, detail: null);
  if (e is PostgrestException) {
    final code = e.code ?? '', m = e.message.trim(), more = '${e.details ?? ''}';
    if (m.startsWith('CREDIT_LIMIT: ')) {
      final n = RegExp(r'[\d.]+').allMatches(m).map((x) => x.group(0)!.replaceFirst(RegExp(r'\.$'), '')).toList();
      return (text: 'The customer would go over the credit limit. Take a payment first, or ask an admin.', detail: n.length < 2 ? null : '${n[0]} / ${n[1]}');
    }
    if (m.startsWith('MONTH_CLOSED')) return (text: 'This month is closed. Entries cannot be added or changed.', detail: null);
    if (m.startsWith('FUTURE_DATE')) return (text: 'The date is in the future.', detail: null);
    if (code == '23505') return (text: 'This is already saved, it cannot be added twice.', detail: RegExp(r'\)=\((.+?)\)').firstMatch(more)?.group(1));
    if (code == '23502') return (text: 'A needed field is empty.', detail: RegExp(r'column "(\w+)"').firstMatch(m)?.group(1)?.replaceAll('_', ' '));
    if (code == '23514' && !_ownWords(m)) {
      final c = RegExp(r'constraint "(\w+)"').firstMatch(m)?.group(1) ?? '';
      return (
        text: c.contains('not_negative') || c.contains('amount') ? 'An amount cannot be negative.' : 'One of the values is not allowed here.',
        detail: null
      );
    }
    if (_byCode[code] case final t?) return (text: t, detail: null);
    if (code == '42501' && !_ownWords(m) || m.contains('row-level security') || m.startsWith('permission denied')) return (text: noPermission, detail: null);
    if (_ownWords(m)) return (text: m, detail: null);
    if (code.startsWith('5')) return (text: 'The server has a problem. Try again in a minute.', detail: null);
    return (text: 'This could not be done.', detail: code.isEmpty ? null : code);
  }
  if (e is FunctionException) {
    final d = e.details;
    final m = d is Map ? '${d['error'] ?? d['message'] ?? ''}' : '';
    if (m.isNotEmpty && _ownWords(m)) return (text: m, detail: null);
    return e.status == 401
        ? (text: 'Your sign-in has expired. Sign in again.', detail: null)
        : e.status == 403
            ? (text: noPermission, detail: null)
            : (text: 'The server has a problem. Try again in a minute.', detail: null);
  }
  if (e is StorageException) {
    if (e.statusCode == '403' || e.message.contains('row-level')) return (text: noPermission, detail: null);
    if (e.statusCode == '413') return (text: 'The file is too big.', detail: null);
    return (text: _ownWords(e.message) ? e.message : 'The file could not be saved. Try again.', detail: null);
  }
  if (e is AuthException) return (text: e.message, detail: null);
  final s = '$e'.replaceFirst(RegExp(r'^(Exception|Error|Bad state|FormatException): '), '');
  // A programming error ("type 'Null' is not a subtype of …") says nothing to the user.
  if (e is Error || s.contains('is not a subtype') || s.contains('Null check operator')) {
    return (text: 'Something went wrong on this page. The error was reported.', detail: null);
  }
  return (text: s, detail: null);
}
