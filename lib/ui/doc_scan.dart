// Android document scanner (Google ML Kit, same as Google Drive scan): finds the page, crops, straightens and cleans it.
// Returns JPEG bytes per page; empty list when cancelled or on platforms without the scanner.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

const _docScan = MethodChannel('shriah/doc_scan');

Future<List<Uint8List>> nativeDocScan({int pageLimit = 6}) async {
  if (!Platform.isAndroid) return [];
  try {
    final pages = await _docScan.invokeListMethod<Uint8List>('scan', {'pageLimit': pageLimit, 'gallery': true});
    return pages ?? [];
  } on PlatformException catch (e) {
    if (e.code == 'CANCELLED') return [];
    rethrow;
  }
}
