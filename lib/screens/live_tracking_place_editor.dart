part of 'live_tracking_screen.dart';

/// Name a place: the pin stays in the middle, move the map under it; the circle shows the radius live.
class _PlaceEditor extends StatefulWidget {
  final double lat, lng;
  final TrackPlace? place;
  final String? suggestion;
  const _PlaceEditor({required this.lat, required this.lng, this.place, this.suggestion});
  @override
  State<_PlaceEditor> createState() => _PlaceEditorState();
}

class _PlaceEditorState extends State<_PlaceEditor> {
  final ctl = TrackMapController();
  late final name = TextEditingController(text: widget.place?.name ?? widget.suggestion ?? '');
  late double lat = widget.lat, lng = widget.lng;
  late double radius = (widget.place?.radius ?? 80).toDouble();
  late String kind = widget.place?.kind ?? 'shop';
  bool saving = false;

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (name.text.trim().isEmpty) {
      toast(tr('Enter a name'), error: true);
      return;
    }
    setState(() => saving = true);
    try {
      await PlaceNames.instance.save(id: widget.place?.id, name: name.text, lat: lat, lng: lng, radius: radius.round(), kind: kind);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      toastError(e);
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final addr = PlaceNames.instance.label(lat, lng);
    return Scaffold(
      appBar: SheetBar(title: Text(tr(widget.place == null ? 'Name this place' : 'Edit place'))),
      body: Column(children: [
        Expanded(
          child: Stack(children: [
            Positioned.fill(
              child: TrackMap(
                marks: const [],
                lines: const [],
                circles: [TCircle('edit', lat, lng, radius, _routeColor)],
                controller: ctl,
                onReady: () => ctl.moveTo(widget.lat, widget.lng, zoom: 17),
                onCameraMove: (a, b) {
                  if (a == lat && b == lng) return;
                  // Can fire while the map lays out: update after this frame.
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (!mounted) return;
                    setState(() {
                      lat = a;
                      lng = b;
                    });
                  });
                },
              ),
            ),
            // Fixed pin in the middle: its tip marks the place.
            const IgnorePointer(
                child: Center(child: Padding(padding: EdgeInsets.only(bottom: 40), child: Icon(Lucide.mapPin, size: 44, color: Color(0xFFEA4335))))),
            Positioned(
              left: 10,
              right: 10,
              top: 10,
              child: IgnorePointer(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: .94), borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
                  child: Text(tr('Move the map to put the pin on the place. Stops inside the circle get this name.'),
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF334155))),
                ),
              ),
            ),
          ]),
        ),
        Material(
          color: AppColors.card,
          elevation: 8,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + MediaQuery.viewInsetsOf(context).bottom),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(
                    addr.place == null && addr.title != tr('Unnamed place')
                        ? [addr.title, addr.sub].where((x) => x.isNotEmpty).join(' · ')
                        : '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: AppColors.muted)),
                const SizedBox(height: 8),
                Labeled(tr('Place name'),
                    child: TextField(
                      key: const Key('lt-place-name'),
                      controller: name,
                      maxLength: 80,
                      textCapitalization: TextCapitalization.words,
                      decoration: InputDecoration(hintText: tr('e.g. Shop 1 – Waly Al Ahd'), counterText: ''),
                    )),
                const SizedBox(height: 8),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final k in placeKinds)
                    ChoicePill(
                      label: Text('${placeKindIcon[k]} ${tr(placeKindLabel[k]!)}'),
                      selected: kind == k,
                      onSelected: (_) => setState(() => kind = k),
                    ),
                ]),
                const SizedBox(height: 4),
                Row(children: [
                  Text(tr('Radius'), style: const TextStyle(fontWeight: FontWeight.w700)),
                  Expanded(
                      child:
                          Slider(value: radius, min: 30, max: 300, divisions: 27, label: '${radius.round()} m', onChanged: (v) => setState(() => radius = v))),
                  SizedBox(width: 52, child: Text('${radius.round()} m', textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w800))),
                ]),
                Text(tr('Small shop ≈ 50 m · market ≈ 150 m'), style: TextStyle(fontSize: 12, color: AppColors.muted)),
                const SizedBox(height: 10),
                FilledButton(
                  key: const Key('lt-place-save'),
                  onPressed: saving ? null : _save,
                  child: Text(tr('Save')),
                ),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}

/// Tiny STOP / START sign for chips and legends (12 px).
class _MiniSign extends StatelessWidget {
  final bool stop;
  const _MiniSign({required this.stop});
  @override
  Widget build(BuildContext context) => SizedBox(
        width: 12,
        height: 12,
        child: stop
            ? ClipPath(clipper: const OctagonClipper(), child: Container(color: stopRed))
            : Container(
                decoration: const BoxDecoration(color: startGreen, shape: BoxShape.circle),
                child: const Icon(Lucide.play, size: 10, color: Colors.white),
              ),
      );
}

/// Resize grip in the map's bottom-right corner.
class _CornerPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0xAA2B2433)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final r = size.width - 7, b = size.height - 7;
    canvas.drawPath(
        Path()
          ..moveTo(r, b - 11)
          ..lineTo(r, b)
          ..lineTo(r - 11, b),
        p);
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}
