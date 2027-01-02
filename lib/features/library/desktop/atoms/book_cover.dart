import 'dart:math' as math;

import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Tapa de un cuaderno: la primera hoja a la vista y el color solo en el lomo. Con [open] se abre apenas desde el lomo
/// y asoma una hoja rayada (sin animación si el sistema las apaga). Bloqueado: candado en vez del contenido.
class BookCover extends StatelessWidget {
  const BookCover({super.key, required this.color, this.page, this.open = false, this.locked = false, this.lockLabel});
  final Color color;

  /// La miniatura de la primera hoja (null mientras carga).
  final Widget? page;
  final bool open, locked;
  final String? lockLabel;

  static const _radius = BorderRadius.all(Radius.circular(9));

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final still = MediaQuery.disableAnimationsOf(context);
    final lid = ClipRRect(
      borderRadius: _radius,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: locked ? cs.surfaceContainerHighest : const Color(0xFFFFFEFB)),
          if (!locked && page != null) page!,
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Colors.white.withValues(alpha: .3), Colors.white.withValues(alpha: 0)],
                stops: const [0, .35],
              ),
            ),
          ),
          ColoredBox(color: color.withValues(alpha: .07)),
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              width: 15,
              decoration: BoxDecoration(
                color: color,
                border: const Border(right: BorderSide(color: Color(0x2E000000))),
              ),
            ),
          ),
          if (locked)
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Symbols.lock, size: 36, weight: 200, color: cs.onSurfaceVariant),
                if (lockLabel != null) ...[
                  const SizedBox(height: 6),
                  Text(lockLabel!, style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
                ],
              ],
            ),
        ],
      ),
    );
    return Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.none,
      children: [
        const DecoratedBox(
          decoration: BoxDecoration(color: Color(0xFFFFFEFA), borderRadius: _radius),
          child: CustomPaint(painter: _PagePainter()),
        ),
        TweenAnimationBuilder<double>(
          tween: Tween(end: open ? 1 : 0),
          duration: still ? Duration.zero : const Duration(milliseconds: 420),
          curve: Curves.easeOutCubic,
          builder: (context, t, child) => Transform(
            alignment: Alignment.centerLeft,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 1 / 900)
              ..rotateY(40 * math.pi / 180 * t),
            child: child,
          ),
          // el borde va encima para que la hoja no lo tape
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: _radius,
              border: Border.all(color: color.withValues(alpha: .45)),
            ),
            child: lid,
          ),
        ),
      ],
    );
  }
}

class _PagePainter extends CustomPainter {
  const _PagePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = const Color(0xFFD9E1EE);
    for (var y = 18.0; y < size.height - 6; y += 10) {
      canvas.drawRect(Rect.fromLTWH(0, y, size.width, 1), p);
    }
  }

  @override
  bool shouldRepaint(_PagePainter old) => false;
}
