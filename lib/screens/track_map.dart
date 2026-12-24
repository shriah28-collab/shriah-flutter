import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart' as fm;
import 'package:google_maps_flutter/google_maps_flutter.dart' as gm;
import 'package:latlong2/latlong.dart' as ll;

import '../ui/lucide.dart';
import '../core/i18n.dart';

/// Google Maps when the build has a Maps API key (CI passes --dart-define=GMAPS=true),
/// otherwise OpenStreetMap, so a build without the key still works.
const kGoogleMaps = bool.fromEnvironment('GMAPS');

enum MarkKind { person, personOff, stop, start, end, playhead, place, num }

class TMark {
  final String id;
  final double lat, lng;
  final MarkKind kind;
  final String? label; // pill text above the marker (live view)
  final String title, body;
  final Color? color;
  final bool beside; // drawn up-right of its point, so a START never hides the STOP at the same spot
  final String? n; // stop numbers ("1, 6"), shown as a badge (matches the report timeline)
  final String? short; // place label when zoomed far out (icon only)
  const TMark(this.id, this.lat, this.lng, this.kind, {this.label, this.title = '', this.body = '', this.color, this.beside = false, this.n, this.short});
}

class TLine {
  final String id;
  final List<(double, double)> pts;
  final Color color;
  final double width;
  final bool dashed;
  const TLine(this.id, this.pts, this.color, {this.width = 4, this.dashed = false});
}

/// Area of a named place (radius in metres), drawn as a circle.
class TCircle {
  final String id;
  final double lat, lng, radius;
  final Color color;
  const TCircle(this.id, this.lat, this.lng, this.radius, this.color);
}

const stopRed = Color(0xFFDC2626);
const startGreen = Color(0xFF16A34A);
const _personBlue = Color(0xFF2563EB);
const _offGrey = Color(0xFF9CA3AF);
const _playOrange = Color(0xFFF97316);

class TrackMapController {
  _TrackMapState? _s;
  void fit(List<(double, double)> pts) => _s?._fit(pts);
  void moveTo(double lat, double lng, {double? zoom}) => _s?._moveTo(lat, lng, zoom: zoom);
  void select(String? id) => _s?._selectId(id);
  void zoomBy(double d) => _s?._zoomBy(d);
}

class TrackMap extends StatefulWidget {
  final List<TMark> marks;
  final List<TLine> lines;
  final TrackMapController controller;
  final VoidCallback? onReady;
  final void Function(double lat, double lng)? onLongPress;
  final void Function(double lat, double lng)? onCameraMove; // map centre while the user pans
  final List<TCircle> circles;
  const TrackMap(
      {super.key,
      required this.marks,
      required this.lines,
      required this.controller,
      this.onReady,
      this.onLongPress,
      this.onCameraMove,
      this.circles = const []});
  @override
  State<TrackMap> createState() => _TrackMapState();
}

class _TrackMapState extends State<TrackMap> {
  final _osm = fm.MapController();
  gm.GoogleMapController? _g;
  bool _ready = false;
  TMark? _sel;
  bool _far = false; // zoomed out: place labels shrink to their icon
  final Map<String, gm.BitmapDescriptor> _icons = {};
  final Set<String> _painting = {};

  @override
  void initState() {
    super.initState();
    widget.controller._s = this;
  }

  @override
  void didUpdateWidget(TrackMap old) {
    super.didUpdateWidget(old);
    widget.controller._s = this;
    if (_sel != null) {
      final still = widget.marks.where((m) => m.id == _sel!.id).firstOrNull;
      if (still == null || still.kind == MarkKind.playhead) _sel = null;
    }
  }

  @override
  void dispose() {
    if (widget.controller._s == this) widget.controller._s = null;
    super.dispose();
  }

  void _onReady() {
    _ready = true;
    widget.onReady?.call();
  }

  void _selectId(String? id) {
    final m = id == null ? null : widget.marks.where((x) => x.id == id).firstOrNull;
    setState(() => _sel = m);
    if (m != null) _moveTo(m.lat, m.lng);
  }

  void _fit(List<(double, double)> pts) {
    if (!_ready || pts.isEmpty) return;
    if (pts.length == 1 || _span(pts) < 0.0005) {
      _moveTo(pts.first.$1, pts.first.$2, zoom: 15);
      return;
    }
    var s = pts.first.$1, w = pts.first.$2, n = s, e = w;
    for (final p in pts) {
      s = math.min(s, p.$1);
      n = math.max(n, p.$1);
      w = math.min(w, p.$2);
      e = math.max(e, p.$2);
    }
    if (kGoogleMaps) {
      _g?.animateCamera(gm.CameraUpdate.newLatLngBounds(gm.LatLngBounds(southwest: gm.LatLng(s, w), northeast: gm.LatLng(n, e)), 50));
    } else {
      _osm.fitCamera(fm.CameraFit.bounds(bounds: fm.LatLngBounds(ll.LatLng(s, w), ll.LatLng(n, e)), padding: const EdgeInsets.all(50), maxZoom: 16));
    }
  }

  double _span(List<(double, double)> pts) {
    var d = 0.0;
    for (final p in pts) {
      d = math.max(d, (p.$1 - pts.first.$1).abs() + (p.$2 - pts.first.$2).abs());
    }
    return d;
  }

  void _moveTo(double lat, double lng, {double? zoom}) {
    if (!_ready) return;
    if (kGoogleMaps) {
      _g?.animateCamera(zoom == null ? gm.CameraUpdate.newLatLng(gm.LatLng(lat, lng)) : gm.CameraUpdate.newLatLngZoom(gm.LatLng(lat, lng), zoom));
    } else {
      final c = _osm.camera;
      if (zoom != null || !c.visibleBounds.contains(ll.LatLng(lat, lng))) _osm.move(ll.LatLng(lat, lng), zoom ?? c.zoom);
    }
  }

  void _zoomBy(double d) {
    if (!_ready) return;
    if (kGoogleMaps) {
      _g?.animateCamera(gm.CameraUpdate.zoomBy(d));
    } else {
      final c = _osm.camera;
      _osm.move(c.center, (c.zoom + d).clamp(3, 19).toDouble());
    }
  }

  void _zoomed(double z) {
    final far = z < 14.5;
    if (far == _far) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _far = far);
    });
  }

  String? _labelOf(TMark m) => m.kind == MarkKind.place && _far ? (m.short ?? m.label) : m.label;

  void _tap(TMark m) {
    if (m.title.isEmpty) return;
    setState(() => _sel = _sel?.id == m.id ? null : m);
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      Positioned.fill(child: kGoogleMaps ? _google() : _osmMap()),
      if (_sel != null)
        Positioned(
          left: 56,
          right: 10,
          top: 10,
          child: _InfoCard(mark: _sel!, onClose: () => setState(() => _sel = null)),
        ),
    ]);
  }

  // ---------------- Google ----------------
  Widget _google() {
    final markers = <gm.Marker>{};
    for (final m in [...widget.marks]..sort((a, b) => _z(a).compareTo(_z(b)))) {
      final key = _iconKey(m, _labelOf(m));
      final icon = _icons[key];
      if (icon == null) {
        _paint(m, key, _labelOf(m));
        continue;
      }
      markers.add(gm.Marker(
        markerId: gm.MarkerId(m.id),
        position: gm.LatLng(m.lat, m.lng),
        icon: icon,
        anchor: m.label != null ? const Offset(.5, 1) : (m.beside ? const Offset(-.15, 1.05) : const Offset(.5, .5)),
        consumeTapEvents: true,
        onTap: () => _tap(m),
      ));
    }
    final lines = {
      for (final l in widget.lines)
        if (l.pts.length > 1)
          gm.Polyline(
            polylineId: gm.PolylineId(l.id),
            points: [for (final p in l.pts) gm.LatLng(p.$1, p.$2)],
            color: l.color,
            width: l.width.round(),
            patterns: l.dashed ? [gm.PatternItem.dot, gm.PatternItem.gap(10)] : const [],
            jointType: gm.JointType.round,
            startCap: gm.Cap.roundCap,
            endCap: gm.Cap.roundCap,
          ),
    };
    return gm.GoogleMap(
      initialCameraPosition: const gm.CameraPosition(target: gm.LatLng(21.39, 39.82), zoom: 11),
      markers: markers,
      polylines: lines,
      circles: {
        for (final c in widget.circles)
          gm.Circle(
            circleId: gm.CircleId(c.id),
            center: gm.LatLng(c.lat, c.lng),
            radius: c.radius,
            fillColor: c.color.withValues(alpha: .15),
            strokeColor: c.color,
            strokeWidth: 2,
          ),
      },
      onCameraMove: (p) {
        _zoomed(p.zoom);
        widget.onCameraMove?.call(p.target.latitude, p.target.longitude);
      },
      myLocationButtonEnabled: false,
      mapToolbarEnabled: false,
      zoomControlsEnabled: false,
      compassEnabled: false,
      onTap: (_) {
        if (_sel != null) setState(() => _sel = null);
      },
      onLongPress: (p) => widget.onLongPress?.call(p.latitude, p.longitude),
      onMapCreated: (c) {
        _g = c;
        Future.delayed(const Duration(milliseconds: 300), _onReady);
      },
    );
  }

  String _iconKey(TMark m, String? label) => '${m.kind.name}|${label ?? ''}|${m.color?.toARGB32() ?? 0}|${m.n ?? ''}';

  Future<void> _paint(TMark m, String key, String? label) async {
    if (_painting.contains(key)) return;
    _painting.add(key);
    try {
      final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 3.0;
      final bytes = await paintMarker(m.kind, dpr, label: label, color: m.color, n: m.n);
      _icons[key] = gm.BitmapDescriptor.bytes(bytes, imagePixelRatio: dpr);
      if (mounted) setState(() {});
    } finally {
      _painting.remove(key);
    }
  }

  // ---------------- OpenStreetMap ----------------
  Widget _osmMap() {
    return fm.FlutterMap(
      mapController: _osm,
      options: fm.MapOptions(
        initialCenter: const ll.LatLng(21.39, 39.82),
        initialZoom: 11,
        onMapReady: _onReady,
        onLongPress: (_, p) => widget.onLongPress?.call(p.latitude, p.longitude),
        onPositionChanged: (camera, _) {
          _zoomed(camera.zoom);
          widget.onCameraMove?.call(camera.center.latitude, camera.center.longitude);
        },
        onTap: (_, __) {
          if (_sel != null) setState(() => _sel = null);
        },
      ),
      children: [
        fm.TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'com.shriahgroup.erp.flutter'),
        if (widget.circles.isNotEmpty)
          fm.CircleLayer(circles: [
            for (final c in widget.circles)
              fm.CircleMarker(
                point: ll.LatLng(c.lat, c.lng),
                radius: c.radius,
                useRadiusInMeter: true,
                color: c.color.withValues(alpha: .15),
                borderColor: c.color,
                borderStrokeWidth: 2,
              ),
          ]),
        fm.PolylineLayer(polylines: [
          for (final l in widget.lines)
            if (l.pts.length > 1)
              fm.Polyline(
                points: [for (final p in l.pts) ll.LatLng(p.$1, p.$2)],
                color: l.color,
                strokeWidth: l.width,
                pattern: l.dashed ? fm.StrokePattern.dotted(spacingFactor: 2) : const fm.StrokePattern.solid(),
              ),
        ]),
        fm.MarkerLayer(markers: [
          for (final m in [...widget.marks]..sort((a, b) => _z(a).compareTo(_z(b))))
            fm.Marker(
              point: ll.LatLng(m.lat, m.lng),
              width: m.kind == MarkKind.place ? 190 : (m.label != null ? 170 : 34),
              height: m.kind == MarkKind.place ? 26 : (m.label != null ? 48 : 34),
              alignment: m.label != null ? Alignment.topCenter : Alignment.center,
              child: GestureDetector(
                onTap: () => _tap(m),
                child: m.beside
                    ? Transform.translate(offset: const Offset(20, -17), child: MarkWidget(kind: m.kind, label: m.label, color: m.color))
                    : MarkWidget(kind: m.kind, label: _labelOf(m), color: m.color, n: m.n),
              ),
            ),
        ]),
        const fm.SimpleAttributionWidget(source: Text('OpenStreetMap'), alignment: Alignment.bottomLeft),
      ],
    );
  }

  int _z(TMark m) => switch (m.kind) { MarkKind.playhead => 6, MarkKind.num => 5, MarkKind.start => 3, MarkKind.stop => 2, MarkKind.place => 0, _ => 1 };
}

class _InfoCard extends StatelessWidget {
  final TMark mark;
  final VoidCallback onClose;
  const _InfoCard({required this.mark, required this.onClose});
  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        elevation: 6,
        shadowColor: Colors.black38,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
                padding: const EdgeInsets.only(top: 2),
                child: SizedBox(width: 20, height: 20, child: MarkWidget(kind: mark.kind, small: true, color: mark.color))),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(mark.title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: Color(0xFF1E293B))),
                if (mark.body.isNotEmpty)
                  Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(mark.body, style: const TextStyle(fontSize: 12, color: Color(0xFF475569), height: 1.35))),
              ]),
            ),
            IconButton(
                visualDensity: VisualDensity.compact, tooltip: tr('Close'), onPressed: onClose, icon: const Icon(Lucide.x, size: 18, color: Color(0xFF64748B))),
          ]),
        ),
      );
}

/// Octagon for STOP signs.
class OctagonClipper extends CustomClipper<Path> {
  const OctagonClipper();
  @override
  Path getClip(Size s) => _octagon(Offset.zero & s);
  @override
  bool shouldReclip(covariant CustomClipper<Path> old) => false;
}

Path _octagon(Rect r) {
  final a = r.width * .3, b = r.width * .7, c = r.height * .3, d = r.height * .7;
  return Path()
    ..moveTo(r.left + a, r.top)
    ..lineTo(r.left + b, r.top)
    ..lineTo(r.right, r.top + c)
    ..lineTo(r.right, r.top + d)
    ..lineTo(r.left + b, r.bottom)
    ..lineTo(r.left + a, r.bottom)
    ..lineTo(r.left, r.top + d)
    ..lineTo(r.left, r.top + c)
    ..close();
}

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
