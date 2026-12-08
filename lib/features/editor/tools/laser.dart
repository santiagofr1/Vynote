import 'package:flutter/widgets.dart';

// Puntero láser: estela roja que se desvanece sola y nunca se guarda en la hoja.

const _kHaloWidth = 9.0; // grosores y radios en píxeles de pantalla (se dividen por la escala)
const _kHaloAlpha = .28;
const _kCoreWidth = 3.5;
const _kDotHaloRadius = 9.0;
const _kDotRadius = 4.5;
const _kDotCenterRadius = 1.6;
const _kDotCenterAlpha = .9;
const _kLevels = 6; // niveles de opacidad: una sola Path por nivel (sin blur, que es carísimo en la GPU de la tablet)
const _kMinStep = .5; // unidades de página: más cerca que esto del último punto no suma

/// Estela del puntero láser: puntos con la hora en que se marcaron; se desvanecen solos y nunca se guardan.
class LaserTrails {
  static const fade = Duration(milliseconds: 700); // vida de cada punto de la estela
  static const dotLinger = Duration(milliseconds: 1500); // el punto del hover se apaga si el lápiz no se mueve/se va

  /// Una lista por trazo; la última es la del trazo en curso si [drawing].
  final List<List<(Offset, Duration)>> trails = [];
  bool drawing = false;

  /// Punto (cabeza) del láser y cuándo se movió por última vez.
  Offset? dot;
  Duration dotAt = Duration.zero;

  void start(Offset p, Duration now) {
    trails.add([(p, now)]);
    drawing = true;
    dot = p;
    dotAt = now;
  }

  void add(Offset p, Duration now) {
    if (drawing && trails.isNotEmpty) {
      final t = trails.last;
      if ((t.last.$1 - p).distance > _kMinStep) t.add((p, now));
    }
    dot = p;
    dotAt = now;
  }

  void end(Duration now) => drawing = false; // la estela sigue desvaneciéndose

  void hover(Offset p, Duration now) {
    dot = p;
    dotAt = now;
  }

  void hideDot() => dot = null;

  /// Saca los puntos más viejos que [fade] (y las estelas vacías); apaga el punto si pasó [dotLinger] sin moverse
  /// y no se está dibujando. Devuelve true si todavía queda algo para pintar (estelas o punto).
  bool prune(Duration now) {
    for (final t in trails) {
      t.removeWhere((q) => now - q.$2 > fade);
    }
    trails.removeWhere((t) => t.isEmpty);
    if (!drawing && dot != null && now - dotAt > dotLinger) dot = null;
    return !isEmpty;
  }

  bool get isEmpty => trails.isEmpty && dot == null;

  void clear() {
    trails.clear();
    drawing = false;
    dot = null;
  }
}

/// Pinta las estelas y el punto en coordenadas de página. [scale] = píxeles por unidad de página (grosores fijos en pantalla).
/// Las estelas se juntan en una Path por nivel de opacidad (cuantizada) y se dibujan con dos drawPath por nivel.
void paintLaser(Canvas c, LaserTrails l, Duration now, double scale, Color color) {
  double opacity((Offset, Duration) q) =>
      (1 - (now - q.$2).inMicroseconds / LaserTrails.fade.inMicroseconds).clamp(0.0, 1.0);
  final paths = List<Path?>.filled(_kLevels + 1, null);
  final dotPaint = Paint();
  for (final t in l.trails) {
    if (t.length == 1) {
      final o = opacity(t.first);
      c.drawCircle(t.first.$1, _kCoreWidth / 2 / scale, dotPaint..color = color.withValues(alpha: o));
      continue;
    }
    for (var i = 1; i < t.length; i++) {
      final lvl = (opacity(t[i]) * _kLevels).ceil().clamp(0, _kLevels); // el punto más nuevo del segmento
      if (lvl == 0) continue;
      (paths[lvl] ??= Path())
        ..moveTo(t[i - 1].$1.dx, t[i - 1].$1.dy)
        ..lineTo(t[i].$1.dx, t[i].$1.dy);
    }
  }
  final halo = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..strokeWidth = _kHaloWidth / scale;
  final core = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..strokeWidth = _kCoreWidth / scale;
  for (var lvl = 1; lvl <= _kLevels; lvl++) {
    final p = paths[lvl];
    if (p == null) continue;
    final a = lvl / _kLevels;
    c.drawPath(p, halo..color = color.withValues(alpha: _kHaloAlpha * a));
    c.drawPath(p, core..color = color.withValues(alpha: a));
  }
  final d = l.dot;
  if (d != null) {
    c.drawCircle(d, _kDotHaloRadius / scale, dotPaint..color = color.withValues(alpha: _kHaloAlpha));
    c.drawCircle(d, _kDotRadius / scale, dotPaint..color = color);
    c.drawCircle(
      d,
      _kDotCenterRadius / scale,
      dotPaint..color = const Color(0xFFFFFFFF).withValues(alpha: _kDotCenterAlpha),
    );
  }
}

/// Capa propia del láser: se repinta con [laserTick] sin tocar la capa en vivo. Mismas coordenadas que [LivePainter]
/// (la escala se aplica con `c.scale`, el pintado es en unidades de página).
class LaserPainter extends CustomPainter {
  final LaserTrails laser;
  final Duration Function() now;
  final double scale;
  final Color color;
  LaserPainter(this.laser, this.now, this.scale, this.color, Listenable repaint) : super(repaint: repaint);

  @override
  void paint(Canvas c, Size size) {
    if (!laser.isEmpty) {
      c.save();
      c.scale(scale);
      paintLaser(c, laser, now(), scale, color);
      c.restore();
    }
  }

  @override
  bool shouldRepaint(LaserPainter o) => o.scale != scale || o.color != color || o.laser != laser;
}
