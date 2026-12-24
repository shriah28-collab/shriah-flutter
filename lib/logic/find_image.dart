// Picture search results without screens (tested in test/ai_test.dart).
import 'dart:math';

class FoundImage {
  final String thumbnail, image, title, source;
  final num width, height;
  const FoundImage(this.thumbnail, this.image, {this.title = '', this.source = '', this.width = 0, this.height = 0});

  static FoundImage of(Map x) {
    num n(dynamic v) => v is num ? v : num.tryParse('$v') ?? 0;
    final image = '${x['image'] ?? ''}', small = '${x['thumbnail'] ?? ''}';
    return FoundImage(small.isEmpty ? image : small, image, title: '${x['title'] ?? ''}', source: '${x['source'] ?? ''}', width: n(x['width']), height: n(x['height']));
  }
}

/// Best first: big enough and close to square; the search engine's own order decides between equals.
List<FoundImage> rankImages(List<FoundImage> list) {
  double score(int i) {
    final x = list[i];
    final own = x.width <= 0 || x.height <= 0 ? 1.0 : (min(x.width, x.height) >= 400 ? 2 : 0) + (1 - min(1, (x.width / x.height - 1).abs()));
    return own - i * .05;
  }

  final order = [for (var i = 0; i < list.length; i++) i]..sort((a, b) => score(b).compareTo(score(a)));
  return [for (final i in order) list[i]];
}
