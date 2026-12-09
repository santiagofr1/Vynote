import 'package:apuntes/core/domain/domain.dart';
import 'package:apuntes/rendering/text_layout.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('cada párrafo ocupa al menos un renglón, también títulos y listas', () {
    final t = TextBlock('t', 0, 0, 600, 'a\nb\nc');
    expect(textRect(t, 40).height, 120);
    t.body = t.body.setParaStyle(0, 0, ParaStyle.title).setList(2, 2, ListKind.bullet).indent(4, 4, 2);
    expect(textRect(t, 40).height, 120, reason: 'el título no rompe la grilla del renglón');
  });

  test('la sangría y el marcador corren el texto', () {
    final t = TextBlock('t', 0, 0, 600, 'hola');
    final plain = textRect(t, 40).width;
    t.body = t.body.setList(0, 0, ListKind.bullet).indent(0, 0, 1);
    expect(textRect(t, 40).width, greaterThan(plain + 40));
  });

  test('alineado al centro ocupa todo el ancho', () {
    final t = TextBlock('t', 0, 0, 600, 'hola');
    t.body = t.body.setAlign(0, 0, ParaAlign.center);
    expect(textRect(t, 40).width, 600);
  });

  test('el mismo bloque con y sin formato mide igual de alto', () {
    final a = TextBlock('t', 0, 0, 600, 'hola mundo');
    final b = TextBlock('t', 0, 0, 600, 'hola mundo');
    b.body = b.body.toggle(0, 4, Fmt.bold).toggle(0, 10, Fmt.italic);
    expect(textRect(b, 40).height, textRect(a, 40).height);
  });

  group('tamaño en pt', () {
    final line = textLine('lined', 8); // rayado de 8 mm
    Para para(double? pt) => Para([Run('hola', RunStyle(size: pt))]);

    test('el renglón del párrafo crece en renglones enteros', () {
      expect(paraLines(para(24), line), 2);
      expect(paraLines(para(8), line), 1);
      expect(paraLines(para(null), line), 1);
      expect(paraLines(para(12), line), 1);
      expect(paraLines(para(48), line), 3);
      expect(paraLines(Para([const Run('a'), const Run('b', RunStyle(size: 36))]), line), 2);
    });

    test('el título automático sigue en un renglón; paraLayout usa pt reales', () {
      final t = Para(const [Run('x')], style: ParaStyle.title);
      expect(paraLines(t, line), 1);
      final pl = paraLayout(para(24), 0, line, scale: 2);
      expect(pl.lines, 2);
      expect(pl.strut.height! * pl.strut.fontSize!, closeTo(2 * line * 2, .001));
      expect(runStyle(const RunStyle(size: 24), scale: 2).fontSize, closeTo(ptToUnits(24) * 2, .001));
    });

    test('textRect cuenta los renglones extra', () {
      final t = TextBlock('t', 0, 0, 600, 'hola');
      t.body = t.body.setSize(0, 4, 24);
      expect(textRect(t, line).height, closeTo(2 * line, 1));
      t.body = t.body.setSize(0, 4, 8);
      expect(textRect(t, line).height, closeTo(line, 1));
    });
  });

  group('corte al final de la hoja (#53)', () {
    test('si entra todo, no corta', () {
      expect(overflowCut(TextBlock('t', 0, 0, 600, 'a\nb\nc'), 40, 120), isNull);
    });

    test('corta al principio del primer párrafo que no entra', () {
      expect(overflowCut(TextBlock('t', 0, 0, 600, 'a\nb\nc\nd'), 40, 100), (2, 0));
    });

    test('un párrafo largo se parte en el renglón que no entra, al principio de una palabra', () {
      final words = List.generate(80, (i) => 'palabra$i').join(' ');
      final t = TextBlock('t', 0, 0, 400, words);
      final total = textRect(t, 40).height;
      expect(total, greaterThan(160));
      final cut = overflowCut(t, 40, 120)!;
      expect(cut.$1, 0);
      expect(cut.$2, greaterThan(0));
      expect(words[cut.$2 - 1], ' ', reason: 'corta entre palabras');
      // lo de antes del corte entra en 120
      final (head, tail) = t.body.splitAt(cut.$1, cut.$2);
      expect(textRect(TextBlock('h', 0, 0, 400, '', body: head), 40).height, lessThanOrEqualTo(120));
      expect(head.plainText + tail.plainText, words);
    });

    test('no entra ni el primer renglón', () {
      expect(overflowCut(TextBlock('t', 0, 0, 600, 'a'), 40, 20), (0, 0));
    });

    test('partir y unir conserva el formato de los párrafos', () {
      var b = RichBody.plain('uno\ndos tres\ncuatro');
      b = b.toggle(4, 7, Fmt.bold).setList(4, 4, ListKind.bullet);
      final (head, tail) = b.splitAt(1, 4);
      expect(head.paras.map((p) => p.text), ['uno', 'dos ']);
      expect(tail.paras.map((p) => p.text), ['tres', 'cuatro']);
      expect(head.paras[1].list, ListKind.bullet);
      expect(tail.paras[0].list, ListKind.bullet);
      expect(head.paras[1].runs.first.style.bold, isTrue);
      final (h0, t0) = b.splitAt(2, 0);
      expect(h0.paras.length, 2);
      expect(t0.paras.single.text, 'cuatro');
      expect(t0.followedBy(h0).paras.map((p) => p.text), ['cuatro', 'uno', 'dos tres']);
    });
  });
}
