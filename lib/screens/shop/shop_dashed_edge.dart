part of 'shop_screen.dart';

/// Dashed line on the left of a delivery row (border-dashed border-l-2).
class _DashedEdge extends CustomPainter {
  final Color color;
  _DashedEdge(this.color);
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 2;
    for (double y = 2; y < size.height; y += 8) {
      canvas.drawLine(Offset(1, y), Offset(1, y + 5 > size.height ? size.height : y + 5), p);
    }
  }

  @override
  bool shouldRepaint(_DashedEdge old) => old.color != color;
}
