import 'dart:ui';

import 'package:apuntes/core/domain/domain.dart';
import 'package:apuntes/rendering/text_flow.dart';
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

  group('remapHeadsAfterOverflow (#53)', () {
    const top0 = 0.0, top1 = 1000.0;
    final texts = [for (var i = 0; i < 10; i++) 'renglon $i'];

    /// Hace lo mismo que el editor: parte [before] en (cutPara, off) y arma la hoja siguiente (con [cont] si hay).
    ({TextBlock? head, TextBlock next, int tails}) split(TextBlock before, int cutPara, int off, TextBlock? cont) {
      final (h, tail) = before.body.splitAt(cutPara, off);
      final cutG = before.body.globalOf(cutPara, off);
      final head = cutG == 0 ? null : (before.copy()..body = h);
      const startY = top1 + 80.0;
      final next = cont != null
          ? (cont.copy(d: Offset(0, startY - cont.y))..body = tail.followedBy(cont.body))
          : (TextBlock('n', before.x, startY, before.w, '', body: tail));
      return (head: head, next: next, tails: tail.paras.length);
    }

    /// El texto de los párrafos de [b] que cubre la zona [box] (relativa a [b]).
    String marked(TextBlock b, Rect box) {
      final ps = layoutBlock(b, line).paras;
      return [
        for (var i = 0; i < ps.length; i++)
          if (ps[i].top < box.bottom - .01 && ps[i].bottom > box.top + .01) b.body.paras[i].text,
      ].join('|');
    }

    Heading mark(TextBlock b, int para, {String id = 'h'}) {
      final r = layoutBlock(b, line).paras[para];
      return Heading(id, ids: [b.id], box: r, y: b.y + r.top - top0);
    }

    TextBlock block() => TextBlock('t', left, 100, width, texts.join('\n'));

    test('el título de un párrafo que queda en la hoja se queda, con su zona', () {
      final t = block(), h = mark(t, 2);
      final from = [h], to = <Heading>[];
      final r = split(t, 6, 0, null);
      remapHeadsAfterOverflow(
        fromHeads: from, toHeads: to, before: t, head: r.head, contBefore: null, next: r.next,
        cutPara: 6, tailParas: r.tails, line: line, fromSheetTop: top0, toSheetTop: top1,
      );
      expect(from, [h]);
      expect(to, isEmpty);
      expect(h.ids, ['t']);
      expect(marked(r.head!, h.box!), 'renglon 2');
      expect(h.y, closeTo(r.head!.y + h.box!.top - top0, .01));
    });

    for (final off in [0, 3]) {
      test('el título de un párrafo que se va se muda a la hoja siguiente (corte ${off == 0 ? 'entre' : 'a mitad de'} párrafos)', () {
        final t = block(), h = mark(t, 8), stays = mark(t, 1, id: 'k');
        final from = [stays, h], to = <Heading>[];
        final r = split(t, 6, off, null);
        remapHeadsAfterOverflow(
          fromHeads: from, toHeads: to, before: t, head: r.head, contBefore: null, next: r.next,
          cutPara: 6, tailParas: r.tails, line: line, fromSheetTop: top0, toSheetTop: top1,
        );
        expect(from, [stays]);
        expect(to, [h]);
        expect(h.ids, ['n']);
        expect(marked(r.next, h.box!), 'renglon 8');
        expect(h.y, closeTo(r.next.y + h.box!.top - top1, .01));
        expect(h.box!.top, closeTo(layoutBlock(r.next, line).paras[8 - 6].top, .01));
      });
    }

    test('un título del párrafo cortado a la mitad se queda en la hoja (su primera parte está ahí)', () {
      final t = block(), h = mark(t, 6);
      final from = [h], to = <Heading>[];
      final r = split(t, 6, 3, null);
      remapHeadsAfterOverflow(
        fromHeads: from, toHeads: to, before: t, head: r.head, contBefore: null, next: r.next,
        cutPara: 6, tailParas: r.tails, line: line, fromSheetTop: top0, toSheetTop: top1,
      );
      expect(from, [h]);
      expect(marked(r.head!, h.box!), 'renglon 6'.substring(0, 3));
    });

    test('el título de todo el bloque (sin zona) se queda si algo queda y se muda si no', () {
      final t = block();
      final h1 = Heading('a', ids: ['t'], y: 100), h2 = Heading('b', ids: ['t'], y: 100);
      var r = split(t, 6, 0, null);
      remapHeadsAfterOverflow(
        fromHeads: [h1], toHeads: [], before: t, head: r.head, contBefore: null, next: r.next,
        cutPara: 6, tailParas: r.tails, line: line, fromSheetTop: top0, toSheetTop: top1,
      );
      expect(h1.y, 100);
      final from = [h2], to = <Heading>[];
      r = split(t, 0, 0, null);
      remapHeadsAfterOverflow(
        fromHeads: from, toHeads: to, before: t, head: null, contBefore: null, next: r.next,
        cutPara: 0, tailParas: r.tails, line: line, fromSheetTop: top0, toSheetTop: top1,
      );
      expect(from, isEmpty);
      expect(to, [h2]);
      expect(h2.ids, ['n']);
      expect(h2.y, r.next.y - top1);
    });

    test('los títulos del bloque que ya estaba en la hoja siguiente (más abajo del margen) bajan con lo antepuesto', () {
      final t = block();
      final cont = TextBlock('c', left, top1 + 720, width, 'B1\nB2\nB3');
      final hc = mark(cont, 2), hcAll = Heading('all', ids: ['c'], y: cont.y - top1);
      hc.y = cont.y + hc.box!.top - top1;
      final to = [hc, hcAll], from = <Heading>[];
      final r = split(t, 6, 3, cont);
      expect(r.next.id, 'c');
      remapHeadsAfterOverflow(
        fromHeads: from, toHeads: to, before: t, head: r.head, contBefore: cont, next: r.next,
        cutPara: 6, tailParas: r.tails, line: line, fromSheetTop: top0, toSheetTop: top1,
      );
      expect(marked(r.next, hc.box!), 'B3');
      expect(hc.y, closeTo(r.next.y + hc.box!.top - top1, .01));
      expect(hcAll.y, closeTo(r.next.y - top1, .01));
    });

    test('el bloque que se va entero lleva sus títulos con la misma zona', () {
      final t = block(), h = mark(t, 4);
      final box = h.box;
      final from = [h], to = <Heading>[];
      final next = t.copy(d: Offset(0, top1 + 80 - t.y));
      remapHeadsAfterOverflow(
        fromHeads: from, toHeads: to, before: t, head: null, contBefore: null, next: next,
        cutPara: 0, tailParas: t.body.paras.length, line: line, fromSheetTop: top0, toSheetTop: top1,
      );
      expect(from, isEmpty);
      expect(to, [h]);
      expect(h.box, box);
      expect(h.y, closeTo(next.y + box!.top - top1, .01));
      expect(h.ids, ['t']);
    });

    test('la zona redondeada al guardar no arrastra al párrafo vecino', () {
      final t = block(), h0 = mark(t, 74 % 10);
      final h = Heading.fromJson(h0.toJson()); // el archivo redondea la zona a 0,1
      final from = [h], to = <Heading>[];
      final r = split(t, 2, 0, null);
      remapHeadsAfterOverflow(
        fromHeads: from, toHeads: to, before: t, head: r.head, contBefore: null, next: r.next,
        cutPara: 2, tailParas: r.tails, line: line, fromSheetTop: top0, toSheetTop: top1,
      );
      expect(marked(r.next, h.box!), 'renglon 4');
    });

    test('un título que marca además otros elementos no los pierde', () {
      final t = block(), h = mark(t, 8)..ids.add('stroke1');
      final from = [h], to = <Heading>[];
      final r = split(t, 6, 0, null);
      remapHeadsAfterOverflow(
        fromHeads: from, toHeads: to, before: t, head: r.head, contBefore: null, next: r.next,
        cutPara: 6, tailParas: r.tails, line: line, fromSheetTop: top0, toSheetTop: top1,
      );
      expect(h.ids, containsAll(['stroke1', 'n']));
      expect(h.ids, isNot(contains('t')));
    });
  });
}
