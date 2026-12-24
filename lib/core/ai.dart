// AI and Find Image: calls to the edge function flutter-ai. The keys stay on the server.
import 'dart:convert';
import 'dart:typed_data';

import 'session.dart';

Future<Map<String, dynamic>> callAi(String action, [Map<String, dynamic> data = const {}]) async {
  final r = await callServer('flutter-ai', action, data).timeout(const Duration(seconds: 140), onTimeout: () => throw Exception('This took too long. Check the internet and try again.'));
  return Map<String, dynamic>.from(r as Map);
}

/// JPEG / PNG / WebP by the first bytes; null for anything else (e.g. a PDF).
String? photoType(Uint8List b) {
  if (b.length < 12) return null;
  if (b[0] == 0xff && b[1] == 0xd8) return 'image/jpeg';
  if (b[0] == 0x89 && b[1] == 0x50) return 'image/png';
  if (b[0] == 0x52 && b[1] == 0x49 && b[8] == 0x57) return 'image/webp';
  return null;
}

String aiPhoto(Uint8List bytes) {
  final type = photoType(bytes);
  if (type == null) throw Exception('AI can read photos only (JPG or PNG), not PDF.');
  if (bytes.length > 5000000) throw Exception('This photo is too big. Take it again a little further away.');
  return 'data:$type;base64,${base64Encode(bytes)}';
}
