// Photos and attachments kept on the phone, so Price Compare photos, wallet bills and shop attachments
// still show without internet. A picture is saved the first time it is shown (or the moment it is
// uploaded) and read from the phone after that; product photo names never change, so the copy stays right.

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'log.dart';
import 'offline.dart' show Snapshot, cacheFileName, isNetworkError;

const _maxBytes = 200 * 1024 * 1024;

class ImageStore {
  ImageStore._();

  static Directory? _dir;
  static int _writes = 0;

  /// For tests: keep files here instead of the app folder.
  @visibleForTesting
  static set dirForTest(Directory d) => _dir = d;

  static Future<Directory> _folder() async {
    final d = _dir ??= Directory('${(await getApplicationSupportDirectory()).path}/offline/images');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  /// One name per picture: a storage file is the same picture whether its link is public or signed
  /// (signed links change every hour), other links drop their query.
  static String keyFor(String url) {
    final u = Uri.tryParse(url);
    if (u == null) return url;
    final m = RegExp(r'^/storage/v1/object/(?:sign/|public/|authenticated/)?(.+)$').firstMatch(u.path);
    if (m != null) return 'obj:${Uri.decodeComponent(m.group(1)!)}';
    return '${u.host}${u.path}';
  }

  static Future<File> _file(String url) async => File('${(await _folder()).path}/${cacheFileName(keyFor(url))}');

  static Future<bool> has(String url) async => (await _file(url)).exists();

  static Future<Uint8List?> read(String url) async {
    try {
      final f = await _file(url);
      return await f.exists() ? await f.readAsBytes() : null;
    } catch (e, st) {
      logError('image-store:read', e, st);
      return null;
    }
  }

  /// Saves [bytes] as the picture behind [url] (also used right after an upload, before it reaches the server).
  static Future<void> remember(String url, Uint8List bytes) async {
    if (bytes.isEmpty) return;
    try {
      final f = await _file(url);
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename(f.path);
      if (++_writes % 30 == 0) await _prune();
    } catch (e, st) {
      logError('image-store:write', e, st);
    }
  }

  /// The phone's copy first, else the internet (and keep it).
  static Future<Uint8List> load(String url) async {
    final saved = await read(url);
    if (saved != null) return saved;
    final r = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 30));
    if (r.statusCode != 200 || r.bodyBytes.isEmpty) throw Exception('image ${r.statusCode}');
    unawaited(remember(url, r.bodyBytes));
    return r.bodyBytes;
  }

  static Future<void> _prune() async {
    final d = await _folder();
    final files = <(File, int, DateTime)>[];
    var total = 0;
    await for (final f in d.list()) {
      if (f is! File) continue;
      final s = await f.stat();
      files.add((f, s.size, s.accessed.isAfter(s.modified) ? s.accessed : s.modified));
      total += s.size;
    }
    if (total <= _maxBytes) return;
    files.sort((a, b) => a.$3.compareTo(b.$3));
    for (final (f, size, _) in files) {
      if (total <= _maxBytes * 0.8) break;
      await f.delete();
      total -= size;
    }
  }

  static Future<int> size() async {
    var total = 0;
    try {
      await for (final f in (await _folder()).list()) {
        if (f is File) total += await f.length();
      }
    } catch (_) {
      // no folder yet
    }
    return total;
  }

  static Future<void> clear() async {
    final d = await _folder();
    if (await d.exists()) await d.delete(recursive: true);
  }
}

bool _prefetching = false;

/// Keeps the Price Compare product photos on the phone (new ones only), so the page shows them offline.
Future<void> prefetchProductPhotos(Map<String, Snapshot> tables) async {
  if (_prefetching) return;
  _prefetching = true;
  try {
    final urls = <String>{
      for (final r in tables['price_compare_products']?.rows ?? const <Map<String, dynamic>>[])
        if ('${r['image_url'] ?? ''}'.startsWith('http')) '${r['image_url']}',
    };
    var n = 0;
    for (final u in urls) {
      if (n >= 800) break;
      if (await ImageStore.has(u)) continue;
      n++;
      try {
        await ImageStore.load(u);
      } catch (e) {
        if (isNetworkError(e)) break; // no internet any more: try again on the next download
      }
    }
  } finally {
    _prefetching = false;
  }
}

/// Like NetworkImage, but kept on the phone (see [ImageStore]).
@immutable
class StoredImage extends ImageProvider<StoredImage> {
  final String url;
  const StoredImage(this.url);

  @override
  Future<StoredImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture<StoredImage>(this);

  @override
  ImageStreamCompleter loadImage(StoredImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _load(decode), scale: 1.0, debugLabel: url);

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    final bytes = await ImageStore.load(url);
    return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }

  @override
  bool operator ==(Object other) => other is StoredImage && ImageStore.keyFor(other.url) == ImageStore.keyFor(url);

  @override
  int get hashCode => ImageStore.keyFor(url).hashCode;
}
