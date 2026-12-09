import 'dart:ui' as ui;

import 'package:apuntes/core/domain/domain.dart';
import 'package:apuntes/rendering/paper.dart';
import 'package:apuntes/shared/widgets/pixel_snap.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Lienzo que anota las rayas que se dibujan (en píxeles físicos, con la escala que se le aplicó).
class _Lines implements ui.Canvas {
  double sx = 1, sy = 1, tx = 0, ty = 0;
  final h = <double>[], v = <double>[];
  final colors = <int>{};
  @override
  void scale(double x, [double? y]) {
    sx *= x;
    sy *= y ?? x;
  }

  @override
  void translate(double dx, double dy) {
    tx += dx * sx;
    ty += dy * sy;
  }

  @override
  void drawLine(Offset a, Offset b, Paint p) {
    colors.add(p.color.toARGB32());
    if (a.dy == b.dy) h.add(ty + a.dy * sy);
    if (a.dx == b.dx) v.add(tx + a.dx * sx);
  }

  @override
  void save() {}
  @override
  void restore() {}
  @override
  void clipRect(Rect r, {ui.ClipOp clipOp = ui.ClipOp.intersect, bool doAntiAlias = true}) {}
  @override
  void drawRect(Rect r, Paint p) {}
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

void main() {
  test('(#66) el papel del editor dibuja cada raya en el centro de un píxel', () {
    for (final bg in ['grid', 'lined', 'mm']) {
      for (final (scale, dpr) in [(0.8333, 1.0), (0.61, 1.0), (1.17, 1.0), (0.7, 2.0)]) {
        final c = _Lines();
        SheetPainter([SheetMeta('a', bg: bg), SheetMeta('b', bg: bg)], scale, 0, 1, dpr: dpr).paint(c, Size.zero);
        expect(c.h, isNotEmpty);
        for (final y in [...c.h, ...c.v]) {
          // c anota en píxeles lógicos * escala de la hoja: se pasa a físicos
          final p = y * dpr;
          expect((p - p.floorToDouble() - .5).abs(), lessThan(1e-6), reason: '$bg escala $scale: raya en $p');
        }
      }
    }
  });

  test('(#66) en PC los renglones y la cuadrícula van con el tono más marcado', () {
    final c = _Lines();
    SheetPainter([SheetMeta('a', bg: 'grid')], 1, 0, 0, ruleColor: kDeskRuleColor).paint(c, Size.zero);
    expect(c.colors, {kDeskRuleColor.toARGB32()});
    final tablet = _Lines();
    SheetPainter([SheetMeta('a', bg: 'grid')], 1, 0, 0).paint(tablet, Size.zero);
    expect(tablet.colors, isNot(contains(kDeskRuleColor.toARGB32())));
  });

  testWidgets('(#66) PixelSnap deja la capa del hijo sobre un píxel entero', (t) async {
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final k = GlobalKey();
    Future<void> at(double top, double left, {bool enabled = true}) async {
      await t.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Padding(
            padding: EdgeInsets.only(top: top, left: left),
            child: Align(
              alignment: Alignment.topLeft,
              child: PixelSnap(
                enabled: enabled,
                child: RepaintBoundary(key: k, child: const SizedBox(width: 50, height: 50)),
              ),
            ),
          ),
        ),
      );
    }

    OffsetLayer layer() => t.renderObject(find.byKey(k)).debugLayer! as OffsetLayer;
    await at(10.37, 4.5);
    expect(layer().offset.dy, closeTo(10, 1e-9));
    expect(layer().offset.dx.roundToDouble(), layer().offset.dx);
    await at(10.37, 4.5, enabled: false);
    expect(layer().offset.dy, closeTo(10.37, 1e-9));
  });
}
