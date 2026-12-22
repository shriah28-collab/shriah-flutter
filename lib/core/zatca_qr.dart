// ZATCA Phase 1 QR (Base64 TLV): tag 1 seller, 2 VAT no., 3 timestamp, 4 total incl. VAT, 5 VAT amount.
import 'dart:convert';

/// Returns tag → value, or null when the text is not a ZATCA TLV QR.
Map<int, String>? decodeZatcaQr(String raw) {
  final List<int> bytes;
  try {
    bytes = base64.decode(raw.trim());
  } catch (_) {
    return null;
  }
  final out = <int, String>{};
  var i = 0;
  while (i + 2 <= bytes.length) {
    final tag = bytes[i];
    final len = bytes[i + 1];
    i += 2;
    if (i + len > bytes.length) return null;
    out[tag] = utf8.decode(bytes.sublist(i, i + len), allowMalformed: true);
    i += len;
  }
  return out.isEmpty ? null : out;
}
