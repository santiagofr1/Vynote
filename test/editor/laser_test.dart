import 'dart:ui';

import 'package:apuntes/features/editor/tools/laser.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const t0 = Duration(seconds: 1);
  const red = Color(0xFFFF2D2D);

  LaserTrails drawn() => LaserTrails()
    ..start(const Offset(0, 0), t0)
    ..add(const Offset(10, 0), t0)
    ..add(const Offset(20, 0), t0)
    ..add(const Offset(30, 0), t0);

  test('start + 3 add dan una estela de 4 puntos; un paso menor a 0.5 no suma', () {
    final l = drawn();
    expect(l.trails.length, 1);
    expect(l.trails.single.length, 4);
    l.add(const Offset(30.3, 0), t0);
    expect(l.trails.single.length, 4);
    expect(l.dot, const Offset(30.3, 0), reason: 'el punto sí sigue al lápiz');
  });

  test('prune: a 699 ms deja los puntos, a 701 ms saca la estela, y al final también el punto', () {
    final l = drawn()..end(t0);
    expect(l.prune(t0 + const Duration(milliseconds: 699)), isTrue);
    expect(l.trails.single.length, 4);
    expect(l.prune(t0 + const Duration(milliseconds: 701)), isTrue, reason: 'todavía queda el punto');
    expect(l.trails, isEmpty);
    expect(l.dot, isNotNull);
    expect(l.prune(t0 + LaserTrails.dotLinger + const Duration(milliseconds: 1)), isFalse);
    expect(l.isEmpty, isTrue);
  });

  test('dibujando, el punto no se apaga por dotLinger', () {
    final l = drawn();
    l.prune(t0 + const Duration(seconds: 10));
    expect(l.dot, isNotNull);
  });

  test('hover no crea estela, solo el punto; clear deja todo vacío', () {
    final l = LaserTrails()..hover(const Offset(5, 5), t0);
    expect(l.trails, isEmpty);
    expect(l.dot, const Offset(5, 5));
    expect(l.isEmpty, isFalse);
    l.add(const Offset(50, 50), t0);
    expect(l.trails, isEmpty, reason: 'sin apoyar, add no arma estela');
    l.clear();
    expect(l.isEmpty, isTrue);
  });

  test('paintLaser pinta estelas de uno y de varios puntos sin tirar', () {
    final rec = PictureRecorder();
    final c = Canvas(rec);
    final one = LaserTrails()..start(const Offset(3, 3), t0);
    paintLaser(c, one, t0 + const Duration(milliseconds: 100), 1.5, red);
    paintLaser(c, drawn(), t0 + const Duration(milliseconds: 300), 2, red);
    paintLaser(c, drawn(), t0 + const Duration(seconds: 5), 2, red); // todo vencido: opacidad 0, sin tirar
    rec.endRecording().dispose();
  });

  test('paintLaser con 200 puntos de edades distintas pinta sin tirar', () {
    final l = LaserTrails()..start(const Offset(0, 0), t0);
    for (var i = 1; i < 200; i++) {
      l.add(Offset(i * 2.0, (i % 7) * 3.0), t0 + Duration(milliseconds: i * 4));
    }
    final rec = PictureRecorder();
    paintLaser(Canvas(rec), l, t0 + const Duration(milliseconds: 900), 2, red);
    rec.endRecording().dispose();
  });

  test('LaserPainter.shouldRepaint: cambia con la escala o el color', () {
    final l = LaserTrails();
    final tick = ValueNotifier(0);
    LaserPainter mk(double s, Color c) => LaserPainter(l, () => t0, s, c, tick);
    expect(mk(1, red).shouldRepaint(mk(1, red)), isFalse);
    expect(mk(2, red).shouldRepaint(mk(1, red)), isTrue);
    expect(mk(1, const Color(0xFF00FF00)).shouldRepaint(mk(1, red)), isTrue);
  });
}
