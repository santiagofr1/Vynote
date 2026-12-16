import 'dart:io';
import 'dart:typed_data';

import 'package:apuntes/core/font_name.dart';
import 'package:flutter_test/flutter_test.dart';

/// Lectura del nombre y del tipo de un archivo de fuente (con las fuentes de fábrica de assets/fonts).
void main() {
  Uint8List font(String f) => File('assets/fonts/$f').readAsBytesSync();

  test('el nombre de la familia de las fuentes de fábrica', () {
    expect(fontFamilyName(font('AtkinsonHyperlegible-Regular.ttf')), 'Atkinson Hyperlegible');
    expect(fontFamilyName(font('Lora-Regular.ttf')), 'Lora');
    expect(fontFamilyName(font('JetBrainsMono-Regular.ttf')), 'JetBrains Mono');
    expect(fontFamilyName(font('Caveat-Regular.ttf')), 'Caveat');
    expect(fontFamilyName(font('Lora-BoldItalic.ttf')), 'Lora', reason: 'el de la familia, no el del estilo');
  });

  test('fontKindOf: TTF, OTF y lo demás', () {
    expect(fontKindOf(font('Lora-Regular.ttf')), FontKind.ttf);
    Uint8List head(String tag) => Uint8List.fromList([...tag.codeUnits, ...List.filled(20, 0)]);
    expect(fontKindOf(head('OTTO')), FontKind.otf);
    expect(fontKindOf(head('true')), FontKind.ttf);
    expect(fontKindOf(head('wOFF')), isNull);
    expect(fontKindOf(head('wOF2')), isNull);
    expect(fontKindOf(head('ttcf')), isNull);
    expect(fontKindOf(Uint8List(0)), isNull);
    expect(fontKindOf(Uint8List.fromList([0, 1, 0, 0, 0])), isNull, reason: 'menos de 12 bytes');
    expect(fontKindOf(Uint8List.fromList(List.generate(200, (i) => i))), isNull);
  });

  test('basura, vacío y archivos truncados: null y nunca una excepción', () {
    expect(fontFamilyName(Uint8List(0)), isNull);
    expect(fontFamilyName(Uint8List.fromList(List.generate(500, (i) => i * 7 % 256))), isNull);
    expect(fontFamilyName(Uint8List.fromList([0, 1, 0, 0, 0xFF, 0xFF, 0, 0, 0, 0, 0, 0])), isNull);
    final whole = font('Lora-Regular.ttf');
    for (final n in [4, 12, 30, 100, 400, 1000, whole.length ~/ 2]) {
      expect(() => fontFamilyName(whole.sublist(0, n)), returnsNormally, reason: 'cortado en $n');
    }
    expect(fontFamilyName(whole.sublist(0, 100)), isNull);
  });
}
