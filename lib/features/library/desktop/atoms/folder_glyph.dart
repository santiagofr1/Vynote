import 'package:material_ui/material_ui.dart';

/// Carpeta chica y plana: el fondo con la pestaña, apagado, y el frente liso.
class FolderGlyph extends StatelessWidget {
  const FolderGlyph({super.key, required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(size: const Size(30, 26), painter: _GlyphPainter(color));
}

class _GlyphPainter extends CustomPainter {
  const _GlyphPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const r = Radius.circular(4);
    final back = Path()
      ..moveTo(0, 4)
      ..arcToPoint(const Offset(4, 0), radius: r)
      ..lineTo(11, 0)
      ..lineTo(15, 4)
      ..lineTo(26, 4)
      ..arcToPoint(const Offset(30, 8), radius: r)
      ..lineTo(30, 12)
      ..lineTo(0, 12)
      ..close();
    canvas.drawPath(back, Paint()..color = color.withValues(alpha: .55));
    canvas.drawRRect(RRect.fromLTRBR(0, 8, 30, 26, r), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_GlyphPainter old) => old.color != color;
}
