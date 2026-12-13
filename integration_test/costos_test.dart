// Banco de costos de los procesos candidatos a pasar a Rust (NO es parte de app_test.dart). Mide tiempo y memoria de
// codificar/decodificar hojas, huella, mallas de trazos, abrir una hoja (el pipeline real de Storage), cifrado
// (Argon2id y XChaCha20) y PNG, con datos sintéticos deterministas (Random con semilla fija). No abre la app, no usa
// Storage y no escribe archivos: no puede tocar datos reales. Corre igual en la tablet y en la PC, así se comparan.
//
// Se corre con tool/costos.sh (build/drive en modo profile; deja build/costos/costos.json y costos.log):
//   tool/costos.sh            -> tablet (Android)
//   DEV=linux tool/costos.sh  -> PC (app de Linux en Xvfb)
//   COSTOS_CORRIDAS=15 tool/costos.sh  -> corridas medidas por medición (por defecto 7; antes van 2 de calentamiento)
//
// Qué mide cada número (por medición, todo en ms):
//   mediana / p90 / min   de las corridas medidas (Stopwatch en microsegundos), sin contar el calentamiento
//   n                     cantidad de corridas medidas
//   rss_*  maxrss_*       memoria residente del proceso (MB) antes y después de las corridas medidas, y su pico
// Las mediciones por hoja se llaman <medición>_<hoja> (hojas: chica ~3000 puntos, mediana = 25 renglones + 3
// resaltados, grande ~140000 puntos, pintura = 40 trazos de pintura):
//   codificar / decodificar   encodeSheet / decodeSheet
//   huella                    sheetDigest
//   mallas / mallas_borde     buildStrokeMesh de todos los trazos, sin borde y con el borde de la tablet (densidad 1,5)
//   abrir_hoja                decodificar + mallas con borde + huella en el mismo isolate (lo de Storage al abrir)
//   abrir_hoja_isolate        lo mismo dentro de Isolate.run (costo de lanzar el isolate y devolver el resultado)
// memoria_hoja_grande: KB por hoja decodificada, por sus mallas y por sus puntos como Float32List/Float64List, con 20
//   copias a la vez. El RSS es ruidoso (el heap de Dart crece por bloques), por eso se promedia sobre 20 copias, y
//   se ponen al lado los valores teóricos.
// Cifrado: argon2id_estandar (KdfParams.standard) y xchacha_{cifrar,descifrar}_{1,10}mb (con mb_s). png_hoja: opaquePng
//   de una hoja A4 a 200 dpi (1650x2333).
import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:apuntes/core/domain/domain.dart';
import 'package:apuntes/data/export_raster.dart';
import 'package:apuntes/data/sheet_codec.dart';
import 'package:apuntes/sync/e2e_crypto.dart';
import 'package:apuntes/sync/native_crypto_ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'hershey_script.dart';

const _corridas = int.fromEnvironment('COSTOS_CORRIDAS', defaultValue: 7);

const _phrases = [
  'La ley de Snell relaciona los angulos de incidencia',
  'Ecuacion de la recta y = 3x + 2 con pendiente 3',
  'Resumen del capitulo 4 de termodinamica y calor',
  'Ejercicio 12, calcular la velocidad media del tren',
  'El teorema de Pitagoras vale en triangulos rectos',
  'Pasos del metodo cientifico, observar y medir datos',
  'La derivada de x al cuadrado es dos veces x, siempre',
  'Importante para el parcial del jueves, repasar todo',
  'Fuerza igual a masa por aceleracion, segunda ley',
  'Integral definida entre 0 y 1, area bajo la curva',
  'Notas de la clase de hoy sobre ondas y sonido',
  'Revisar las unidades antes de reemplazar en la formula',
];

// ---------------------------------------------------------------- datos
/// Hoja de renglones a mano: o [renglones] fijos, o los que hagan falta hasta llegar a [puntosObjetivo] puntos.
/// Después se agregan 3 resaltados, como en perf_test.
SheetContent _hoja({int? puntosObjetivo, int? renglones, required int semilla}) {
  final r = Random(semilla);
  final c = SheetContent();
  var puntos = 0, desplazamiento = 0.0;
  for (var i = 0;; i++) {
    if (renglones != null ? i >= renglones : puntos >= puntosObjetivo!) break;
    if (i % 25 == 0 && i > 0) desplazamiento += 7; // para no superponer exacto
    final base = 90.0 + (i % 25) * 38.1;
    final text = _phrases[r.nextInt(_phrases.length)];
    final nuevos = handwrite(text, Offset(120 + desplazamiento, base - 3), rnd: r, size: 1.12, maxWidth: 800);
    for (final st in nuevos) {
      puntos += st.n;
    }
    c.strokes.addAll(nuevos);
  }
  for (var h = 0; h < 3; h++) {
    final y = 90.0 + r.nextInt(24) * 38.1 - 12, x0 = 120.0 + r.nextInt(200), x1 = x0 + 200 + r.nextInt(400);
    final pts = <double>[];
    for (var x = x0; x <= x1; x += 3) {
      pts.addAll([x, y + (r.nextDouble() - .5) * .6, .5]);
    }
    c.strokes.add(Stroke(newId('s'), 'hl', '#fde047', 16, pts, .4));
  }
  return c;
}

SheetContent _pintura() {
  final c = SheetContent();
  for (var k = 0; k < 40; k++) {
    final pts = <double>[];
    for (var j = 0; j < 150; j++) {
      pts.addAll([100.0 + j * 4, 100.0 + k * 25 + sin(j / 8) * 10, .5]);
    }
    c.strokes.add(Stroke(newId('s'), 'paint-stars', '#e11d48', 18, pts, 1, const PaintParams())..z = k);
  }
  return c;
}

// ---------------------------------------------------------------- medición
final _resultados = <String, Object>{};
final _tabla = <String>[];
int _sumidero = 0; // acumula algo de cada resultado para que el compilador no descarte el trabajo

double _redondeo(double v, int dec) => double.parse(v.toStringAsFixed(dec));
double _mb(int bytes) => _redondeo(bytes / 1048576, 1);

void _usar(Object? o) {
  if (o is Uint8List) {
    _sumidero += o.length;
  } else if (o is List) {
    _sumidero += o.length;
  } else if (o != null) {
    _sumidero += o.hashCode;
  }
}

Future<Map<String, Object>> _medir(
  String nombre,
  FutureOr<Object?> Function() f, {
  int? corridas,
  int calentar = 2,
  Map<String, Object> extra = const {},
}) async {
  for (var i = 0; i < calentar; i++) {
    _usar(await f());
  }
  final n = corridas ?? _corridas;
  final rssAntes = ProcessInfo.currentRss, maxAntes = ProcessInfo.maxRss;
  final us = <int>[];
  final sw = Stopwatch();
  for (var i = 0; i < n; i++) {
    sw.reset();
    sw.start();
    final r = await f();
    sw.stop();
    us.add(sw.elapsedMicroseconds);
    _usar(r);
  }
  final rssDespues = ProcessInfo.currentRss, maxDespues = ProcessInfo.maxRss;
  us.sort();
  double ms(int i) => _redondeo(us[i] / 1000, 2);
  final mediana = ms(us.length ~/ 2), p90 = ms(min(us.length - 1, (us.length * 0.9).ceil() - 1)), mn = ms(0);
  final res = <String, Object>{
    'mediana_ms': mediana,
    'p90_ms': p90,
    'min_ms': mn,
    'n': n,
    'rss_antes_mb': _mb(rssAntes),
    'rss_despues_mb': _mb(rssDespues),
    'maxrss_antes_mb': _mb(maxAntes),
    'maxrss_despues_mb': _mb(maxDespues),
    ...extra,
  };
  _resultados[nombre] = res;
  _tabla.add('$nombre mediana=${mediana}ms p90=${p90}ms min=${mn}ms n=$n${extra.entries.map((e) => ' ${e.key}=${e.value}').join()}');
  return res;
}

/// Lo que hace Storage al abrir una hoja (copia de isolates.dart `_tryDecodeDigest`, que es privada).
(SheetContent, String) _abrir(Uint8List bytes, double feather) {
  final c = decodeSheet(bytes);
  for (final s in c.strokes) {
    s.mesh = buildStrokeMesh(s, feather: feather);
  }
  return (c, sheetDigest(c));
}

/// Desde una función suelta: la clausura solo lleva [bytes] y [feather] (dentro del test arrastraría el binding).
Future<SheetContent> _abrirEnIsolate(Uint8List bytes, double feather) =>
    Isolate.run(() => _abrir(bytes, feather).$1);

(int, int) _tamMallas(SheetContent c, double feather) {
  var b = 0, v = 0;
  for (final s in c.strokes) {
    final m = buildStrokeMesh(s, feather: feather);
    if (m != null) {
      b += m.bytes;
      v += m.vertexCount;
    }
  }
  return (b, v);
}

Uint8List _azar(int n, int semilla) {
  final r = Random(semilla);
  return Uint8List.fromList([for (var i = 0; i < n; i++) r.nextInt(256)]);
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('costos', (tester) async {
    final borde = featherForPxPerUnit(1.5); // la tablet: densidad 1,5 a zoom 1
    final hojas = <String, SheetContent>{
      'chica': _hoja(puntosObjetivo: 3000, semilla: 1),
      'mediana': _hoja(renglones: 25, semilla: 2),
      'grande': _hoja(puntosObjetivo: 140000, semilla: 3),
      'pintura': _pintura(),
    };
    final bytesDe = <String, Uint8List>{for (final e in hojas.entries) e.key: encodeSheet(e.value)};
    final info = <String, Object>{};
    for (final e in hojas.entries) {
      info[e.key] = {
        'trazos': e.value.strokes.length,
        'puntos': e.value.strokes.fold<int>(0, (a, s) => a + s.n),
        'bytes': bytesDe[e.key]!.length,
      };
      _tabla.add('hoja_${e.key} ${info[e.key]}');
    }

    for (final e in hojas.entries) {
      final nombre = e.key, c = e.value, bytes = bytesDe[nombre]!;
      await _medir('codificar_$nombre', () => encodeSheet(c));
      await _medir('decodificar_$nombre', () => decodeSheet(bytes));
      await _medir('huella_$nombre', () => sheetDigest(c));
      final (mb0, v0) = _tamMallas(c, 0);
      await _medir('mallas_$nombre', () {
        for (final s in c.strokes) {
          _usar(buildStrokeMesh(s, feather: 0));
        }
        return null;
      }, extra: {'mallas_kb': _redondeo(mb0 / 1024, 1), 'vertices': v0});
      final (mb1, v1) = _tamMallas(c, borde);
      await _medir('mallas_borde_$nombre', () {
        for (final s in c.strokes) {
          _usar(buildStrokeMesh(s, feather: borde));
        }
        return null;
      }, extra: {'mallas_kb': _redondeo(mb1 / 1024, 1), 'vertices': v1});
      await _medir('abrir_hoja_$nombre', () => _abrir(bytes, borde));
      if (nombre == 'mediana' || nombre == 'grande') {
        await _medir('abrir_hoja_isolate_$nombre', () => _abrirEnIsolate(bytes, borde));
      }
    }

    // ------------------------------------------------ memoria de la hoja grande
    {
      const copias = 20;
      final bytes = bytesDe['grande']!;
      final rss0 = ProcessInfo.currentRss;
      final keep = <SheetContent>[for (var i = 0; i < copias; i++) decodeSheet(bytes)];
      final rss1 = ProcessInfo.currentRss;
      for (final c in keep) {
        for (final s in c.strokes) {
          s.mesh = buildStrokeMesh(s, feather: borde);
        }
      }
      final rss2 = ProcessInfo.currentRss;
      var teoricoMallas = 0, ptsDobles = 0;
      for (final s in keep.first.strokes) {
        teoricoMallas += s.mesh?.bytes ?? 0;
        ptsDobles += s.pts.length;
      }
      var f32 = <Float32List>[
        for (final c in keep) for (final s in c.strokes) Float32List.fromList(s.pts),
      ];
      final rss3 = ProcessInfo.currentRss;
      var f64 = <Float64List>[
        for (final c in keep) for (final s in c.strokes) Float64List.fromList(s.pts),
      ];
      final rss4 = ProcessInfo.currentRss;
      double kb(int a, int b) => _redondeo((b - a) / copias / 1024, 1);
      final mem = <String, Object>{
        'copias': copias,
        'ram_hoja_decodificada_kb': kb(rss0, rss1),
        'ram_mallas_kb': kb(rss1, rss2),
        'mallas_teorico_kb': _redondeo(teoricoMallas / 1024, 1),
        'ram_pts_float32_kb': kb(rss2, rss3),
        'ram_pts_float64_kb': kb(rss3, rss4),
        'pts_dobles': ptsDobles,
        'pts_teorico_float32_kb': _redondeo(ptsDobles * 4 / 1024, 1),
        'pts_teorico_float64_kb': _redondeo(ptsDobles * 8 / 1024, 1),
      };
      _sumidero += f32.length + f64.length;
      _resultados['memoria_hoja_grande'] = mem;
      _tabla.add('memoria_hoja_grande${mem.entries.map((e) => ' ${e.key}=${e.value}').join()}');
      for (final c in keep) {
        for (final s in c.strokes) {
          s.releaseMesh();
        }
      }
      keep.clear();
      f32 = [];
      f64 = [];
    }

    // ------------------------------------------------ cifrado
    _tabla.add('cifrado_nativo ${NativeCrypto.available}');
    final salt = Uint8List.fromList(List.generate(16, (i) => i + 1));
    await _medir('argon2id_estandar', () => deriveKey('frase de prueba para medir', salt, KdfParams.standard),
        calentar: 1, corridas: 3);
    final vault = Vault(Uint8List.fromList(List.generate(32, (i) => 255 - i)));
    const path = 'cuaderno/hoja.sheet';
    for (final mb in [1, 10]) {
      final plano = _azar(mb * 1048576, 7);
      final cifrado = await vault.encrypt(path, plano);
      final corr = mb == 10 ? 3 : null, cal = mb == 10 ? 1 : 2;
      double mbs(Map<String, Object> r) => _redondeo(mb / ((r['mediana_ms'] as double) / 1000), 1);
      var r = await _medir('xchacha_cifrar_${mb}mb', () => vault.encrypt(path, plano), corridas: corr, calentar: cal);
      _ponerExtra('xchacha_cifrar_${mb}mb', r, 'mb_s', mbs(r));
      r = await _medir('xchacha_descifrar_${mb}mb', () => vault.decrypt(path, cifrado), corridas: corr, calentar: cal);
      _ponerExtra('xchacha_descifrar_${mb}mb', r, 'mb_s', mbs(r));
    }

    // ------------------------------------------------ PNG
    {
      const w = 1650, h = 2333;
      final rgba = Uint8List(w * h * 4);
      final r = Random(5);
      for (var y = 0; y < h; y++) {
        final linea = y % 76 < 2; // renglones
        for (var x = 0; x < w; x++) {
          final o = (y * w + x) * 4;
          final v = linea ? 150 : 250 - (r.nextInt(10) == 0 ? r.nextInt(60) : 0);
          rgba[o] = v;
          rgba[o + 1] = v;
          rgba[o + 2] = linea ? 230 : v;
          rgba[o + 3] = 255;
        }
      }
      final png = await opaquePng(rgba, w, h);
      await _medir('png_hoja', () => opaquePng(rgba, w, h),
          calentar: 1, corridas: 3, extra: {'kb': _redondeo(png.length / 1024, 1)});
    }

    // ------------------------------------------------ resultado
    for (final l in _tabla) {
      debugPrint('COSTOS $l');
    }
    binding.reportData = <String, dynamic>{
      'dispositivo': {
        'so': Platform.operatingSystem,
        'version': Platform.operatingSystemVersion,
        'nucleos': Platform.numberOfProcessors,
        'dart': Platform.version,
        'corridas': _corridas,
        'cifrado_nativo': NativeCrypto.available,
      },
      'hojas': info,
      'resultados': Map<String, Object>.of(_resultados)..remove('memoria_hoja_grande'),
      'memoria': _resultados['memoria_hoja_grande'],
      'tabla': _tabla,
      'sumidero': _sumidero,
    };
  }, timeout: const Timeout(Duration(minutes: 60)));
}

/// Agrega [clave]=[valor] al resultado ya guardado y a su línea de la tabla (el mb_s se conoce recién después de medir).
void _ponerExtra(String nombre, Map<String, Object> res, String clave, Object valor) {
  res[clave] = valor;
  _tabla[_tabla.length - 1] = '${_tabla.last} $clave=$valor';
}
