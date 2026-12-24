part of 'track_map.dart';

/// Flutter widget version of a marker (OpenStreetMap + info card).
class MarkWidget extends StatelessWidget {
  final MarkKind kind;
  final String? label;
  final bool small;
  final Color? color;
  final String? n;
  const MarkWidget({super.key, required this.kind, this.label, this.small = false, this.color, this.n});

  Widget _dot(Color c, double s) => Container(
        width: s,
        height: s,
        decoration: BoxDecoration(
            color: c,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: small ? 2 : 3),
            boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 4)]),
      );

  @override
  Widget build(BuildContext context) {
    final Widget icon = switch (kind) {
      MarkKind.stop => SizedBox(
          width: small ? 20 : 28,
          height: small ? 20 : 28,
          child: ClipPath(
            clipper: const OctagonClipper(),
            child: Container(
              color: Colors.white,
              padding: const EdgeInsets.all(1.5),
              child: ClipPath(
                clipper: const OctagonClipper(),
                child: Container(
                    color: stopRed,
                    alignment: Alignment.center,
                    child: small
                        ? null
                        : const Text('STOP', style: TextStyle(color: Colors.white, fontSize: 6.5, fontWeight: FontWeight.w900, letterSpacing: .2))),
              ),
            ),
          ),
        ),
      MarkKind.start => Container(
          width: small ? 20 : 26,
          height: small ? 20 : 26,
          decoration: BoxDecoration(
              color: startGreen,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: small ? 2 : 3),
              boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 4)]),
          child: Icon(Lucide.play, color: Colors.white, size: small ? 12 : 15),
        ),
      MarkKind.end => _dot(color ?? _personBlue, small ? 16 : 18),
      MarkKind.place => Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: color ?? const Color(0xFF4A3F5C), width: 1.2),
            boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 3)],
          ),
          child: Text(label ?? '',
              maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFF2B2433))),
        ),
      MarkKind.num => Container(
          width: small ? 16 : 20,
          height: small ? 16 : 20,
          alignment: Alignment.center,
          decoration: BoxDecoration(
              color: color ?? _personBlue,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 1.6),
              boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 3)]),
          child: Text(n ?? '', style: const TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w800, height: 1)),
        ),
      MarkKind.playhead => _dot(_playOrange, small ? 16 : 24),
      MarkKind.person => _dot(color ?? _personBlue, small ? 16 : 18),
      MarkKind.personOff => _dot(_offGrey, small ? 16 : 18),
    };
    if (kind == MarkKind.place || kind == MarkKind.num) return Center(child: icon);
    if (n != null && !small) {
      return Center(
        child: SizedBox(
          width: 34,
          height: 34,
          child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
            icon,
            Positioned(
              right: -2,
              top: -3,
              child: Container(
                constraints: const BoxConstraints(minWidth: 15),
                height: 15,
                padding: const EdgeInsets.symmetric(horizontal: 3),
                alignment: Alignment.center,
                decoration:
                    BoxDecoration(color: const Color(0xFF0F172A), borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.white, width: 1.5)),
                child: Text('$n', style: const TextStyle(color: Colors.white, fontSize: 8.5, fontWeight: FontWeight.w800, height: 1)),
              ),
            ),
          ]),
        ),
      );
    }
    if (label == null || small) return Center(child: icon);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
            color: kind == MarkKind.personOff ? const Color(0xFF475569) : const Color(0xFF0F172A),
            borderRadius: BorderRadius.circular(10),
            boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 3)]),
        child: Text(label!,
            maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w700)),
      ),
      const SizedBox(height: 3),
      icon,
    ]);
  }
}

/// PNG bytes for a Google Maps marker icon, drawn at the screen's pixel ratio.
Future<Uint8List> paintMarker(MarkKind kind, double dpr, {String? label, Color? color, String? n}) async {
  if (kind == MarkKind.place || kind == MarkKind.num) return _paintSimple(kind, dpr, label ?? n ?? '', color);
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  const iconSize = 28.0;
  double w = iconSize + 6, h = iconSize + 6;
  TextPainter? tp;
  if (label != null) {
    tp = TextPainter(
      text: TextSpan(text: label, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: 180);
    w = math.max(w, tp.width + 18);
    h = iconSize + 6 + tp.height + 12;
  }
  c.scale(dpr);
  final shadow = Paint()
    ..color = Colors.black38
    ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2);
  if (tp != null) {
    final pill = RRect.fromRectAndRadius(Rect.fromLTWH((w - tp.width - 16) / 2, 0, tp.width + 16, tp.height + 8), const Radius.circular(9));
    c.drawRRect(pill.shift(const Offset(0, 1)), shadow);
    c.drawRRect(pill, Paint()..color = kind == MarkKind.personOff ? const Color(0xFF475569) : const Color(0xFF0F172A));
    tp.paint(c, Offset((w - tp.width) / 2, 4));
  }
  final top = tp == null ? 3.0 : tp.height + 11;
  final r = Rect.fromLTWH((w - iconSize) / 2, top, iconSize, iconSize);
  switch (kind) {
    case MarkKind.stop:
      c.drawPath(_octagon(r).shift(const Offset(0, 1)), shadow);
      c.drawPath(_octagon(r), Paint()..color = Colors.white);
      c.drawPath(_octagon(r.deflate(2)), Paint()..color = stopRed);
      final t = TextPainter(
          text: const TextSpan(text: 'STOP', style: TextStyle(color: Colors.white, fontSize: 7, fontWeight: FontWeight.w900)), textDirection: TextDirection.ltr)
        ..layout();
      t.paint(c, r.center - Offset(t.width / 2, t.height / 2));
      if (n != null) {
        final nt = TextPainter(
            text: TextSpan(text: n, style: const TextStyle(color: Colors.white, fontSize: 8.5, fontWeight: FontWeight.w800)), textDirection: TextDirection.ltr)
          ..layout();
        final bw = math.max(14.0, nt.width + 6);
        final badge = RRect.fromRectAndRadius(Rect.fromLTWH(r.right - bw + 3, r.top - 1.5, bw, 14), const Radius.circular(7));
        c.drawRRect(badge.inflate(1.5), Paint()..color = Colors.white);
        c.drawRRect(badge, Paint()..color = const Color(0xFF0F172A));
        nt.paint(c, badge.center - Offset(nt.width / 2, nt.height / 2));
      }
    case MarkKind.start:
      final rr = r.deflate(1);
      c.drawCircle(rr.center + const Offset(0, 1), rr.width / 2, shadow);
      c.drawCircle(rr.center, rr.width / 2, Paint()..color = Colors.white);
      c.drawCircle(rr.center, rr.width / 2 - 3, Paint()..color = startGreen);
      final o = rr.center;
      c.drawPath(
          Path()
            ..moveTo(o.dx - 3.5, o.dy - 5.5)
            ..lineTo(o.dx + 6, o.dy)
            ..lineTo(o.dx - 3.5, o.dy + 5.5)
            ..close(),
          Paint()..color = Colors.white);
    default:
      final col = switch (kind) { MarkKind.playhead => _playOrange, MarkKind.personOff => _offGrey, _ => color ?? _personBlue };
      final rad = kind == MarkKind.playhead ? 12.0 : 9.5;
      c.drawCircle(r.center + const Offset(0, 1), rad, shadow);
      c.drawCircle(r.center, rad, Paint()..color = Colors.white);
      c.drawCircle(r.center, rad - 3, Paint()..color = col);
  }
  final img = await rec.endRecording().toImage((w * dpr).ceil(), (h * dpr).ceil());
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

/// Place name pill or trip number circle for Google Maps.
Future<Uint8List> _paintSimple(MarkKind kind, double dpr, String text, Color? color) async {
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  final tp = TextPainter(
    text: TextSpan(
        text: text,
        style: TextStyle(
            color: kind == MarkKind.num ? Colors.white : const Color(0xFF2B2433), fontSize: kind == MarkKind.num ? 9.5 : 10.5, fontWeight: FontWeight.w800)),
    textDirection: TextDirection.ltr,
    maxLines: 1,
    ellipsis: '…',
  )..layout(maxWidth: 170);
  final w = kind == MarkKind.num ? 22.0 : tp.width + 18, h = kind == MarkKind.num ? 22.0 : tp.height + 8;
  c.scale(dpr);
  final r = Rect.fromLTWH(1, 1, w - 2, h - 2);
  if (kind == MarkKind.num) {
    c.drawCircle(r.center, r.width / 2, Paint()..color = Colors.white);
    c.drawCircle(r.center, r.width / 2 - 1.6, Paint()..color = color ?? _personBlue);
  } else {
    final rr = RRect.fromRectAndRadius(r, const Radius.circular(9));
    c.drawRRect(rr, Paint()..color = Colors.white);
    c.drawRRect(
        rr,
        Paint()
          ..color = color ?? const Color(0xFF4A3F5C)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2);
  }
  tp.paint(c, r.center - Offset(tp.width / 2, tp.height / 2));
  final img = await rec.endRecording().toImage((w * dpr).ceil(), (h * dpr).ceil());
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}
