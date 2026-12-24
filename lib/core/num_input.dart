// Numbers the way people type them: 12,5 · 1,250.50 · ১২.৫ · ١٢٫٥. A text that is not clearly one
// number is null, never 0.

import 'package:flutter/services.dart';

const _digits = {
  '০': '0',
  '১': '1',
  '২': '2',
  '৩': '3',
  '৪': '4',
  '৫': '5',
  '৬': '6',
  '৭': '7',
  '৮': '8',
  '৯': '9',
  '٠': '0',
  '١': '1',
  '٢': '2',
  '٣': '3',
  '٤': '4',
  '٥': '5',
  '٦': '6',
  '٧': '7',
  '٨': '8',
  '٩': '9',
  '۰': '0',
  '۱': '1',
  '۲': '2',
  '۳': '3',
  '۴': '4',
  '۵': '5',
  '۶': '6',
  '۷': '7',
  '۸': '8',
  '۹': '9',
  '٫': '.',
  '٬': ',',
  '،': ',',
  '−': '-'
};

/// Bengali and Arabic digits become 0–9; the length stays the same.
String latinDigits(String s) => s.split('').map((c) => _digits[c] ?? c).join();

double? parseNum(String? text, {bool negative = false}) {
  var s = latinDigits((text ?? '').trim()).replaceAll(' ', '');
  if (s.isEmpty) return null;
  final minus = s.startsWith('-');
  if (minus) s = s.substring(1);
  if (minus && !negative) return null;
  final dot = s.lastIndexOf('.'), comma = s.lastIndexOf(',');
  if (comma >= 0) {
    if (RegExp(r'^\d{1,3}(,\d{3})+(\.\d*)?$').hasMatch(s)) {
      s = s.replaceAll(',', ''); // 1,250 · 1,250.50
    } else if (dot < 0 && RegExp(r'^\d*,\d{1,2}$').hasMatch(s)) {
      s = s.replaceAll(',', '.'); // 12,5
    } else {
      return null;
    }
  }
  if (!RegExp(r'^(\d+\.?\d*|\.\d+)$').hasMatch(s)) return null;
  final v = double.tryParse(s);
  return v == null || !v.isFinite ? null : (minus ? -v : v);
}

/// What the user typed is wrong; the text is shown to him as it is.
class InputError implements Exception {
  final String message;
  const InputError(this.message);
  @override
  String toString() => message;
}

/// The number in a field for saving: empty means [empty]; anything unclear stops the save.
double needNum(String? text, String label, {double empty = 0, bool negative = false}) {
  if ((text ?? '').trim().isEmpty) return empty;
  final v = parseNum(text, negative: negative);
  if (v == null) throw InputError('$label: "${text!.trim()}" is not a correct number');
  return v;
}

/// Lets only a number be typed: digits (also Bengali and Arabic ones), a comma and one point.
class NumFormatter extends TextInputFormatter {
  final bool negative, decimal;
  const NumFormatter({this.negative = false, this.decimal = true});

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final t = latinDigits(newValue.text);
    final ok = RegExp('^${negative ? '-?' : ''}${decimal ? r'[\d,]*\.?\d*' : r'\d*'}\$').hasMatch(t);
    if (ok) return newValue.copyWith(text: t);
    // A pasted "SAR 1,250.50" keeps its number; a single wrong key changes nothing.
    final clean = RegExp(decimal ? r'\d[\d,]*\.?\d*' : r'\d+').firstMatch(t)?.group(0) ?? '';
    if (newValue.text.length - oldValue.text.length > 1 && clean.isNotEmpty) {
      return TextEditingValue(text: clean, selection: TextSelection.collapsed(offset: clean.length));
    }
    return oldValue;
  }
}

const numInput = <TextInputFormatter>[NumFormatter()];
const signedInput = <TextInputFormatter>[NumFormatter(negative: true)];
