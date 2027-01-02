import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Dibujo del anillo: entero, un arco, puntos o cortado.
enum SyncRingStyle { full, arc, dots, dashed }

/// Anillo de estado de la sincronización. [spin] lo gira y [pulse] lo hace latir; sin animaciones del sistema queda
/// quieto.
class SyncRing extends StatefulWidget {
  const SyncRing({super.key, required this.color, required this.style, this.spin = false, this.pulse = false});
  final Color color;
  final SyncRingStyle style;
  final bool spin, pulse;

  @override
  State<SyncRing> createState() => _SyncRingState();
}

class _SyncRingState extends State<SyncRing> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final moving = (widget.spin || widget.pulse) && !MediaQuery.disableAnimationsOf(context);
    if (moving && !_c.isAnimating) _c.repeat();
    if (!moving && _c.isAnimating) _c.reset();
    return SizedBox.square(
      dimension: 18,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, _) => CustomPaint(
          painter: _RingPainter(
            widget.color,
            widget.style,
            turn: widget.spin ? _c.value : 0,
            fade: widget.pulse ? 1 - .7 * math.sin(_c.value * math.pi) : 1,
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.color, this.style, {required this.turn, required this.fade});
  final Color color;
  final SyncRingStyle style;
  final double turn, fade;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTWH(0, 0, size.width, size.height).deflate(2);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    canvas.drawOval(r, p..color = color.withValues(alpha: .16));
    p.color = color.withValues(alpha: fade);
    final start = -math.pi / 2 + 2 * math.pi * turn;
    switch (style) {
      case SyncRingStyle.full:
        canvas.drawOval(r, p);
      case SyncRingStyle.arc:
        canvas.drawArc(r, start, 2 * math.pi * .28, false, p);
      case SyncRingStyle.dots:
        for (var i = 0; i < 10; i++) {
          canvas.drawArc(r, start + i * math.pi / 5, .06, false, p);
        }
      case SyncRingStyle.dashed:
        canvas.drawArc(r, start, 2 * math.pi * .75, false, p);
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.color != color || old.style != style || old.turn != turn || old.fade != fade;
}
