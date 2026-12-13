import 'dart:math';
import 'dart:typed_data';

import 'package:apuntes/data/export_raster.dart';
import 'package:apuntes/data/native_png_ffi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;

/// El PNG nativo (Rust) tiene que tener exactamente los píxeles de la hoja (RGB, sin alfa), igual que el de Dart.
void main() {
  Uint8List hoja(int w, int h, int seed) {
    final r = Random(seed);
    final rgba = Uint8List(w * h * 4)..fillRange(0, w * h * 4, 255);
    for (var k = 0; k < 200; k++) {
      final x = r.nextInt(w), y = r.nextInt(h), c = r.nextInt(1 << 24);
      for (var i = 0; i < 30 && x + i < w; i++) {
        final p = (y * w + x + i) * 4;
        rgba[p] = c >> 16 & 255;
        rgba[p + 1] = c >> 8 & 255;
        rgba[p + 2] = c & 255;
      }
    }
    return rgba;
  }

  Uint8List rgbOf(Uint8List rgba) => Uint8List.fromList([
    for (var i = 0; i < rgba.length; i += 4) ...[rgba[i], rgba[i + 1], rgba[i + 2]],
  ]);

  test('el PNG nativo tiene los mismos píxeles que la hoja', () {
    for (final (w, h) in [(1, 1), (37, 21), (413, 585)]) {
      final rgba = hoja(w, h, w);
      final png = nativeOpaquePng(rgba, w, h);
      expect(png, isNotNull, reason: 'la librería nativa no está (¿compiló el hook?)');
      final d = im.decodePng(png!)!;
      expect((d.width, d.height, d.numChannels), (w, h, 3));
      expect(d.getBytes(order: im.ChannelOrder.rgb), rgbOf(rgba), reason: '$w x $h');
    }
  });

  test('datos que no cierran: null (y opaquePng usa el de Dart)', () async {
    expect(nativeOpaquePng(Uint8List(10), 2, 2), isNull);
    expect(nativeOpaquePng(Uint8List(0), 0, 0), isNull);
  });

  test('opaquePng da los mismos píxeles con el nativo y con el de Dart', () async {
    const w = 211, h = 300;
    final rgba = hoja(w, h, 3);
    final nativo = await opaquePng(rgba, w, h);
    forceDartPng = true;
    addTearDown(() => forceDartPng = false);
    final dart = await opaquePng(rgba, w, h);
    expect(nativo, isNot(dart), reason: 'son codificadores distintos');
    expect(im.decodePng(nativo)!.getBytes(order: im.ChannelOrder.rgb), im.decodePng(dart)!.getBytes(order: im.ChannelOrder.rgb));
  });
}
