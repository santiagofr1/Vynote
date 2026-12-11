import 'package:apuntes/core/domain/domain.dart';
import 'package:apuntes/rendering/text_layout.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  ParaLayout layout(Para p) => paraLayout(p, 1, 28);
  List<TextSpan> kids(TextSpan s) => s.children!.cast<TextSpan>();

  test('sin misspelled ni sel: un tramo por run, sin decoración', () {
    final l = layout(Para([const Run('hola '), const Run('mundo', RunStyle(bold: true))]));
    final s = l.span(lead: 'x');
    expect(s.toPlainText(), 'xhola mundo');
    expect(kids(s).map((k) => k.text), ['x', 'hola ', 'mundo']);
    expect(kids(s).every((k) => k.style?.decorationStyle != TextDecorationStyle.wavy), isTrue);
  });

  test('con selección sola: igual que siempre (antes, dentro, después)', () {
    final l = layout(Para([const Run('hola mundo')]));
    final s = l.span(sel: (2, 6));
    expect(kids(s).map((k) => k.text), ['ho', 'la m', 'undo']);
    expect(kids(s)[1].style?.backgroundColor, isNotNull);
    expect(kids(s)[0].style?.backgroundColor, isNull);
  });

  test('misspelled y sel superpuestos: texto completo en orden y ondulado donde corresponde', () {
    final l = layout(Para([const Run('una aplicacion '), const Run('nueva', RunStyle(underline: true))]));
    final s = l.span(lead: 'x', sel: (2, 8), misspelled: [(4, 14), (16, 18)]);
    expect(s.toPlainText(), 'xuna aplicacion nueva');
    final wavy = [for (final k in kids(s)) if (k.style?.decorationStyle == TextDecorationStyle.wavy) k.text!];
    expect(wavy.join(), 'aplicacionue');
    expect(kids(s).firstWhere((k) => k.text == 'ue').style!.decoration!.contains(TextDecoration.underline), isTrue);
    final sel = [for (final k in kids(s)) if (k.style?.backgroundColor != null) k.text!];
    expect(sel.join(), 'a apli');
    final mixed = kids(s).firstWhere((k) => k.text == 'apli').style!;
    expect(mixed.decorationStyle, TextDecorationStyle.wavy);
    expect(mixed.decorationColor, kSpellError);
  });
}
