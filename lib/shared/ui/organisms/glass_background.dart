import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/appearance.dart';
import '../../../core/theme/glass_style.dart';

/// Fondo del estilo cristal: color liso y cuatro manchas suaves de la paleta, con [child] encima. Las manchas se
/// mueven solo si la apariencia lo pide y el sistema no apaga las animaciones.
class GlassBackground extends StatefulWidget {
  const GlassBackground({super.key, this.child});
  final Widget? child;

  @override
  State<GlassBackground> createState() => _GlassBackgroundState();
}

class _GlassBackgroundState extends State<GlassBackground> with SingleTickerProviderStateMixin {
  /// Sin [AppearanceScope] arriba, la de fábrica.
  static final _fallback = Appearance();

  final _time = ValueNotifier(Duration.zero);
  late final Ticker _ticker = createTicker((t) => _time.value = _start + t);
  Duration _start = Duration.zero;
  Timer? _rotation;
  int _step = 0;

  @override
  void dispose() {
    _rotation?.cancel();
    _ticker.dispose();
    _time.dispose();
    super.dispose();
  }

  void _setMoving(bool v) {
    if (v == _ticker.isActive) return;
    if (v) {
      _ticker.start();
    } else {
      _start = _time.value; // al volver a prender sigue desde donde quedó
      _ticker.stop();
    }
  }

  void _setRotating(bool v) {
    if (v == (_rotation != null)) return;
    _rotation?.cancel();
    _rotation = v ? Timer.periodic(kPaletteStep, (_) => setState(() => _step++)) : null;
  }

  @override
  Widget build(BuildContext context) {
    final appearance = AppearanceScope.maybeOf(context, listen: true) ?? _fallback;
    final still = MediaQuery.disableAnimationsOf(context);
    final changing = appearance.palette == kChangingPalette;
    _setMoving(appearance.motion && !still);
    _setRotating(changing);
    final names = kBlobPalettes.keys.toList();
    final pair = kBlobPalettes[changing ? names[_step % names.length] : appearance.palette]!;
    final colors = Theme.of(context).brightness == Brightness.dark ? pair.$2 : pair.$1;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: RepaintBoundary(
            child: ColoredBox(
              color: GlassStyle.from(context).base,
              child: TweenAnimationBuilder<List<Color>>(
                tween: _ColorsTween(end: colors),
                duration: still ? Duration.zero : Duration(milliseconds: changing ? 7000 : 800),
                builder: (context, c, _) => CustomPaint(painter: _BlobPainter(c, _time), size: Size.infinite),
              ),
            ),
          ),
        ),
        if (widget.child != null) widget.child!,
      ],
    );
  }
}

class _ColorsTween extends Tween<List<Color>> {
  _ColorsTween({super.end});

  @override
  List<Color> lerp(double t) => [for (var i = 0; i < end!.length; i++) Color.lerp(begin![i], end![i], t)!];
}

class _BlobPainter extends CustomPainter {
  _BlobPainter(this.colors, this.time) : super(repaint: time);
  final List<Color> colors;
  final ValueListenable<Duration> time;

  /// Segundos de ida de cada mancha y cuánto va adelantada.
  static const _drift = [(26.0, 0.0), (34.0, 9.0), (30.0, 17.0), (38.0, 5.0)];

  /// Desenfoque (desvío de la campana) del borde de cada mancha. Es un desenfoque de verdad y no un degradado
  /// radial: en Linux el degradado se veía cortado en un círculo de borde duro.
  static const _sigma = 70.0;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final blobs = [
      const Rect.fromLTWH(-90, -80, 520, 520),
      Rect.fromLTWH(w - 400, 130, 480, 480),
      Rect.fromLTWH(360, h - 210, 540, 440),
      Rect.fromLTWH(w * .38, h * .18, 380, 380),
    ];
    final seconds = time.value.inMicroseconds / Duration.microsecondsPerSecond;
    for (var i = 0; i < blobs.length; i++) {
      var e = 0.0;
      if (seconds > 0) {
        final (length, ahead) = _drift[i];
        final phase = ((seconds + ahead) / length) % 2;
        e = Curves.easeInOut.transform(math.min(phase, 2 - phase));
      }
      final r = blobs[i];
      canvas.save();
      canvas.translate(r.center.dx + 140 * e, r.center.dy + 90 * e);
      canvas.scale(1 + .18 * e, (1 + .18 * e) * r.height / r.width);
      canvas.drawCircle(
        Offset.zero,
        r.width / 2,
        Paint()
          ..color = colors[i]
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, _sigma),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_BlobPainter old) => !listEquals(old.colors, colors);
}
