import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Carpeta de vidrio con dos hojas que asoman; con [open] el frente se inclina y las hojas suben. Con las animaciones
/// del sistema apagadas cambia de golpe.
class FolderArt extends StatelessWidget {
  const FolderArt({super.key, required this.color, this.open = false});
  final Color color;
  final bool open;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final back = Color.lerp(color, Colors.black, .22)!;
    return SizedBox(
      width: 96,
      height: 74,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: open ? 1 : 0),
        duration: still ? Duration.zero : const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
        builder: (context, t, _) => Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: 0,
              top: 0,
              width: 40,
              height: 14,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: back,
                  borderRadius: const BorderRadius.only(topLeft: Radius.circular(8), topRight: Radius.circular(10)),
                ),
              ),
            ),
            Positioned.fill(
              top: 8,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: back,
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(6),
                    topRight: Radius.circular(12),
                    bottomLeft: Radius.circular(12),
                    bottomRight: Radius.circular(12),
                  ),
                ),
              ),
            ),
            _sheet(Offset(-5 * t, -13 * t), -3 - 5 * t),
            _sheet(Offset(5 * t, 5 - 13 * t), 2 + 5 * t),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 52,
              child: Transform(
                alignment: Alignment.bottomCenter,
                transform: Matrix4.identity()
                  ..setEntry(3, 2, 1 / 420)
                  ..rotateX(32 * math.pi / 180 * t),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(9), bottom: Radius.circular(12)),
                    border: Border.all(color: Colors.white.withValues(alpha: .25)),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color.lerp(color, Colors.white, .42)!.withValues(alpha: .9),
                        color.withValues(alpha: .86),
                      ],
                      stops: const [0, .6],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sheet(Offset move, double degrees) => Positioned(
    left: 10,
    right: 10,
    top: 14,
    height: 48,
    child: Transform.translate(
      offset: move,
      child: Transform.rotate(
        angle: degrees * math.pi / 180,
        child: const DecoratedBox(
          decoration: BoxDecoration(color: Color(0xFFFFFEFA), borderRadius: BorderRadius.all(Radius.circular(5))),
          child: CustomPaint(painter: _LinesPainter()),
        ),
      ),
    ),
  );
}

class _LinesPainter extends CustomPainter {
  const _LinesPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = const Color(0xFFD9E1EE);
    for (var y = 7.0; y < size.height; y += 8) {
      canvas.drawRect(Rect.fromLTWH(0, y, size.width, 1), p);
    }
  }

  @override
  bool shouldRepaint(_LinesPainter old) => false;
}
