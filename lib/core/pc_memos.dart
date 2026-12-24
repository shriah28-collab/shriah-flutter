// Port of web lib/price-compare/memos.tsx: invoice / memo files live in the private bucket "pc-memos".
// New files are stored as "pc-memos/<uid>/<name>"; older memos are public web links and still open.
import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart' show FileOptions;

import '../ui/attachments.dart';
import 'rules.dart';
import 'session.dart';

const pcMemoBucket = 'pc-memos';
const _prefix = '$pcMemoBucket/';

bool isPrivateMemo(String? v) => (v ?? '').startsWith(_prefix);

/// Where the memo can be opened from right now (signed for private files), or null.
Future<String?> resolveMemo(String? v) async {
  if (v == null || v.isEmpty) return null;
  return isPrivateMemo(v) ? signedAttachmentUrl(v.substring(_prefix.length), bucket: pcMemoBucket) : v;
}

Future<String> uploadMemo(PickedFile f) async {
  final pdf = f.ext == 'pdf';
  final path =
      '${AppSession.instance.user!.id}/${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 32).toRadixString(16)}.${pdf ? 'pdf' : 'jpg'}';
  await db.storage
      .from(pcMemoBucket)
      .uploadBinary(path, f.bytes, fileOptions: FileOptions(contentType: pdf ? 'application/pdf' : 'image/jpeg', cacheControl: '0'));
  return '$_prefix$path';
}
