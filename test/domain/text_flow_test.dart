import 'dart:ui';

import 'package:apuntes/core/domain/domain.dart';
import 'package:apuntes/rendering/text_layout.dart';
import 'package:flutter_test/flutter_test.dart';

TextBlock tb(String id, double x, double y, String text, {double w = 300}) => TextBlock(id, x, y, w, text);

void main() {
  const line = 40.0, size = 'a4';
  final left = flowLeft(size), width = flowWidth(size);

  test('un bloque ya en flujo no cambia', () {
    final t = tb('a', left, 100, 'hola', w: width);
    expect(mergeSheetFlow([t], line: line, size: size, heads: [], sheetTop: 0), isNull);
  });

  test('un bloque suelto pasa al margen con el ancho del flujo', () {
    final r = mergeSheetFlow([tb('a', 300, 100, 'hola')], line: line, size: size, heads: [], sheetTop: 0)!;
    expect(r.merged!.x, left);
    expect(r.merged!.w, width);
    expect(r.removed, isEmpty);
  });

  test('dos bloques con 2 renglones de hueco: dos párrafos vacíos en el medio', () {
    final a = tb('a', 300, 80, 'uno'), b = tb('b', 500, 80 + line * 3, 'dos');
    final r = mergeSheetFlow([b, a], line: line, size: size, heads: [], sheetTop: 0)!;
    final m = r.merged!;
    expect(m.id, 'a');
    expect(m.x, left);
    expect(m.y, 80);
    expect(r.removed, ['b']);
    expect(m.body.paras.map((p) => p.text).toList(), ['uno', '', '', 'dos']);
  });

  test('bloques lado a lado quedan uno debajo del otro sin vacíos', () {
    final a = tb('a', 100, 80, 'uno', w: 200), b = tb('b', 400, 80, 'dos', w: 200);
    final m = mergeSheetFlow([a, b], line: line, size: size, heads: [], sheetTop: 0)!.merged!;
    expect(m.body.paras.map((p) => p.text).toList(), ['uno', 'dos']);
  });

  test('un bloque vacío se descarta', () {
    final a = tb('a', 300, 80, 'uno'), b = tb('b', 300, 200, '  ');
    final r = mergeSheetFlow([a, b], line: line, size: size, heads: [], sheetTop: 0)!;
    expect(r.removed, ['b']);
    expect(r.merged!.body.paras.map((p) => p.text).toList(), ['uno']);
  });

  test('título con zona: se re-mapea al párrafo correcto', () {
    final a = tb('a', 300, 1000 + 80, 'uno'), b = tb('b', 300, 1000 + 80 + line * 2, 'dos\ntres');
    // el título marca "tres": segundo párrafo de b
    final h = Heading('h', ids: ['b'], box: const Rect.fromLTWH(0, line, 100, line), y: 80 + line * 3);
    final r = mergeSheetFlow([a, b], line: line, size: size, heads: [h], sheetTop: 1000)!;
    final m = r.merged!;
    expect(m.body.paras.map((p) => p.text).toList(), ['uno', '', 'dos', 'tres']);
    expect(h.ids, [m.id]);
    expect(h.box!.top, line * 3);
    expect(h.y, 80 + line * 3);
  });

  test('título sin zona de un bloque secundario queda con zona en sus párrafos', () {
    final a = tb('a', 300, 80, 'uno'), b = tb('b', 300, 80 + line * 2, 'dos\ntres');
    final h = Heading('h', ids: ['b'], y: 80 + line * 2);
    final m = mergeSheetFlow([a, b], line: line, size: size, heads: [h], sheetTop: 0)!.merged!;
    expect(h.ids, [m.id]);
    expect(h.box!.top, line * 2);
    expect(h.box!.height, closeTo(line * 2, .5));
    expect(h.y, 80 + line * 2);
    expect(textRect(m, line).height, greaterThan(line * 4 - 1));
  });
}
