import 'dart:math';
import 'dart:typed_data';

import 'paint_shapes.dart';
import 'stroke.dart';
import 'values.dart';

part 'stroke_mesh_paint.dart';
part 'stroke_mesh_tips.dart';

/// Algo con memoria nativa que hay que soltar (el `ui.Vertices` que arma el painter).
abstract interface class NativeHandle {
  void dispose();
}

/// Ancho del borde difuminado en píxeles de pantalla: el antialias de las mallas (`drawVertices` no lo tiene).
const kFeatherPx = 1.0;

/// Borde difuminado vigente, en unidades de hoja (0 = sin borde: tests y miniaturas). Lo fija el editor según el zoom
/// (ver [featherForPxPerUnit]); las mallas recuerdan con cuál se armaron ([StrokeMesh.feather]).
double meshFeather = 0;

/// Borde (en unidades de hoja) que da [kFeatherPx] píxeles de pantalla con [pxPerUnit] píxeles por unidad (zoom por
/// devicePixelRatio). El factor se cuantiza a escalones de 2^(1/2) para no rearmar las mallas en cada cuadro del zoom.
double featherForPxPerUnit(double pxPerUnit) {
  if (!(pxPerUnit > 0) || pxPerUnit.isInfinite) return 0;
  final step = pow(2, (log(pxPerUnit) / ln2 * 2).round() / 2).toDouble();
  return kFeatherPx / step;
}

/// Un trozo de malla de triángulos (índices de 16 bits: máx. [maxVertices] vértices).
class MeshPart {
  final Float32List pos; // x, y por vértice, en coordenadas de hoja
  final Uint16List idx; // triángulos
  final Int32List? colors; // ARGB por vértice (lápiz, borde difuminado); null: color del paint
  /// Lo que el painter arma a partir de esto (`ui.Vertices`); se suelta con la malla.
  NativeHandle? native;
  MeshPart(this.pos, this.idx, this.colors);

  int get vertexCount => pos.length >> 1;
  int get bytes => pos.lengthInBytes + idx.lengthInBytes + (colors?.lengthInBytes ?? 0);
}

/// Geometría de un trazo: normalmente un solo [MeshPart]; los trazos larguísimos se parten.
class StrokeMesh {
  static const maxVertices = 65000;
  final List<MeshPart> parts;
  final int generation;

  /// Borde difuminado (unidades de hoja) con el que se armó; 0 si no lleva.
  final double feather;
  StrokeMesh(this.parts, this.generation, [this.feather = 0]);

  int get bytes => parts.fold(0, (a, p) => a + p.bytes);
  int get vertexCount => parts.fold(0, (a, p) => a + p.vertexCount);
  bool get colored => parts.isNotEmpty && parts.first.colors != null;

  void dispose() {
    for (final p in parts) {
      p.native?.dispose();
      p.native = null;
    }
  }
}

/// Malla del trazo [s] (null si no tiene puntos). Solo usa tipos de `dart:core`, `dart:math` y `dart:typed_data`:
/// se puede calcular en un isolate (al decodificar la hoja) y mandar sin copiar.
StrokeMesh? buildStrokeMesh(Stroke s, {double? feather}) {
  if (s.n == 0) return null;
  final f = feather ?? meshFeather;
  final parts = <MeshPart>[];
  if (isPaint(s.k)) {
    // partes de tamaño fijo y alineadas al inicio: al dibujar en vivo solo cambia la última
    for (var a = 0; a < s.n; a += _paintChunk) {
      _paintRange(s, a, min(a + _paintChunk, s.n), f, parts);
    }
  } else {
    _buildRange(s, 0, s.n, f, parts);
  }
  return StrokeMesh(parts, s.meshGen, f);
}

/// ¿La malla de [s] lleva colores por vértice ([StrokeMesh.colored])? Sale del trazo, sin armarla: lápiz y pintura
/// siempre; las puntas con alfa por vértice ([tipHasVertexAlpha]) también; el resto cuando hay borde difuminado
/// ([meshFeather] o [feather]).
bool meshIsColored(Stroke s, {double? feather}) =>
    isPaint(s.k) || tipHasVertexAlpha(s.k) || (feather ?? meshFeather) > 0;

/// Cota aproximada de los vértices de la malla de [s] sin armarla (para agrupar trazos en lotes): no depende del
/// borde difuminado, así los lotes no cambian al cambiar este.
int estimateMeshVertices(Stroke s) => _estimateVertices(s.k, s.n);

/// Capacidad inicial del escritor para una parte de [n] puntos de la punta [k] (la cota, sin pasarse del tope).
int _capFor(String k, int n) => min(_estimateVertices(k, n), 70000);

int _estimateVertices(String k, int n) {
  if (isPaint(k)) return 60 * n + 30;
  return switch (k) {
    'pencil' => 16 * n + 30,
    'calli' => 8 * n + 20,
    // las nuevas: la línea suave tiene a lo sumo [_tipSteps] vértices por tramo de entrada (y se ralea); los puntos
    // y guiones además tienen tope duro por tramo (ver stroke_mesh_tips.dart)
    'dotted' => 2 * _dotMaxVertices * n + 30,
    'dashed' => 40 * n + 40,
    'chalk' => 36 * n + 100,
    'chisel' => 24 * n + 60,
    'neon' => 20 * n + 120,
    'double' => 26 * n + 100,
    _ => 4 * n + 34,
  };
}

const _chunk = 6000; // puntos por parte (con 4 vértices por punto queda lejos del tope de 65k)
const _paintChunk = 250; // la pintura lleva ~20 vértices por muestra y decoración: partes chicas

void _buildRange(Stroke s, int a, int b, double feather, List<MeshPart> out) {
  if (b - a > _chunk) {
    // se parte con un punto compartido: los cortes quedan tapados por tapas/uniones redondas
    final mid = (a + b) ~/ 2;
    _buildRange(s, a, mid + 1, feather, out);
    _buildRange(s, mid, b, feather, out);
    return;
  }
  final part = _buildPart(s, a, b, feather);
  if (part.vertexCount > StrokeMesh.maxVertices && b - a > 2) {
    final mid = (a + b) ~/ 2;
    _buildRange(s, a, mid + 1, feather, out);
    _buildRange(s, mid, b, feather, out);
    return;
  }
  out.add(part);
}

MeshPart _buildPart(Stroke s, int a, int b, double feather) {
  final p = s.pts;
  final n = b - a;
  double x(int i) => p[(a + i) * 3];
  double y(int i) => p[(a + i) * 3 + 1];
  double pr(int i) => p[(a + i) * 3 + 2];
  final argb = s.color.toARGB32();
  final rgb = argb & 0x00FFFFFF;
  int alpha(double al) => ((al.clamp(0.0, 1.0)) * 255).round() << 24 | rgb;

  switch (s.k) {
    case final k when isPaint(k):
      return _paintPart(s, a, b, feather); // (no pasa por acá: buildStrokeMesh arma la pintura aparte)
    case 'hl':
    case 'fine':
      final w = _W(feather > 0, _capFor(s.k, n));
      final xs = <double>[], ys = <double>[];
      _smoothCenterline(
        [
          for (var i = 0; i < n; i++) ...[x(i), y(i)],
        ],
        xs,
        ys,
      );
      if (xs.length < 2) {
        // un solo punto: el trazo viejo era una línea de .1 de largo
        xs.add(xs[0] + .1);
        ys.add(ys[0]);
      }
      final hw = _f64(xs.length, s.w / 2);
      final col = feather > 0 ? _u32(xs.length, argb) : null;
      _strip(w, xs, ys, hw, col, round: s.k == 'fine', feather: feather);
      return w.done();
    case 'dotted':
      return _dottedPart(s, a, b, feather);
    case 'dashed':
      return _dashedPart(s, a, b, feather);
    case 'chalk':
      return _chalkPart(s, a, b, feather);
    case 'chisel':
      return _chiselPart(s, a, b, feather);
    case 'neon':
      return _neonPart(s, a, b);
    case 'double':
      return _doublePart(s, a, b, feather);
    case 'pencil':
      final w = _W(true, _capFor(s.k, n));
      if (n == 1) {
        _circle(w, x(0), y(0), s.w * .4, alpha(s.o * .6), 12, feather: feather);
        return w.done();
      }
      // El dibujo viejo era un drawLine por tramo con tapas redondas: el alfa se apilaba en cada unión (cuentas) y
      // eso daba el grano. Acá la tira lleva un vértice en cada punto (alfa apilado: 1-(1-a)(1-b), con una variación
      // pseudoaleatoria estable) y otro en el medio de cada tramo (alfa del tramo): el color se interpola y queda la
      // misma cuenta periódica, sin pasadas superpuestas.
      double segA(int i) => s.o * (.28 + .6 * pr(i)); // alfa del tramo i-1..i
      double segH(int i) => s.w * (.55 + .6 * pr(i)) / 2;
      final xs = Float64List(2 * n - 1), ys = Float64List(2 * n - 1), hw = Float64List(2 * n - 1);
      final col = Uint32List(2 * n - 1);
      final gx = Float64List(n), gy = Float64List(n), ghw = Float64List(n);
      final gcol = Uint32List(n);
      for (var i = 0; i < n; i++) {
        final o = 2 * i; // los puntos van en las posiciones pares y los medios de tramo en las impares
        final i1 = i == 0 ? 1 : i; // el primer punto copia al segundo
        final next = i + 1 < n ? i + 1 : i;
        final a0 = segA(i1), a1 = segA(next);
        final stacked = i == 0 || i == n - 1 ? a0 : 1 - (1 - a0) * (1 - a1);
        xs[o] = x(i);
        ys[o] = y(i);
        hw[o] = i == 0 || i == n - 1 ? segH(i1) : (segH(i1) + segH(next)) / 2;
        col[o] = alpha(stacked * _grain(a + i, 1));
        if (i + 1 < n) {
          xs[o + 1] = (x(i) + x(i + 1)) / 2;
          ys[o + 1] = (y(i) + y(i + 1)) / 2;
          hw[o + 1] = segH(i + 1);
          col[o + 1] = alpha(a1);
        }
        // grano: una línea fina corrida, pseudoaleatoria pero estable
        final q = pr(i1);
        final j = ((max(1, a + i) * 7919) % 13 - 6) / 6 * s.w * .3;
        gx[i] = x(i) + j;
        gy[i] = y(i) - j;
        ghw[i] = s.w * .35 / 2;
        gcol[i] = alpha(s.o * (.12 + .25 * q));
      }
      _stripDedupe(w, xs, ys, hw, col, round: true, feather: feather);
      _stripDedupe(w, gx, gy, ghw, gcol, round: true, feather: feather);
      return w.done();
    case 'calli':
      final w = _W(feather > 0, _capFor(s.k, n));
      final col0 = feather > 0 ? argb : 0;
      // pluma: mucho contraste entre el hilo (en la dirección de la punta) y lo grueso, que crece con la presión (#82)
      final line = s.w * .1 / 2;
      if (n == 1) {
        _circle(w, x(0), y(0), line, col0, 8, feather: feather);
        return w.done();
      }
      // cinta: la punta plana a 45° (el ancho en cada dirección sale del vector fijo)
      const d = .7071;
      int? prev;
      for (var i = 0; i < n; i++) {
        final k = s.w * (.3 + 1.3 * pr(i));
        final int v0;
        if (feather > 0) {
          // borde solo en los costados largos (la cinta se abre sobre el vector fijo); las puntas quedan rectas
          final kc = max(k - feather / 2, k * .3), ko = k + feather / 2, c0 = argb & 0x00FFFFFF;
          v0 = w.v(x(i) + d * ko, y(i) - d * ko, c0);
          w.v(x(i) + d * kc, y(i) - d * kc, argb);
          w.v(x(i) - d * kc, y(i) + d * kc, argb);
          w.v(x(i) - d * ko, y(i) + d * ko, c0);
          if (prev != null) {
            for (var j = 0; j < 3; j++) {
              w.quad(prev + j, prev + j + 1, v0 + j + 1, v0 + j);
            }
          }
        } else {
          v0 = w.v(x(i) + d * k, y(i) - d * k, col0);
          w.v(x(i) - d * k, y(i) + d * k, col0);
          if (prev != null) w.quad(prev, prev + 1, v0 + 1, v0);
        }
        prev = v0;
      }
      final xs = Float64List(n), ys = Float64List(n);
      for (var i = 0; i < n; i++) {
        xs[i] = x(i);
        ys[i] = y(i);
      }
      final hw = _f64(n, line);
      _stripDedupe(w, xs, ys, hw, feather > 0 ? _u32(n, argb) : null, round: true, feather: feather);
      return w.done();
    default:
      // pen / fountain: grosor según presión y (pluma) velocidad, con la misma fórmula que el dibujo viejo
      final fountain = s.k == 'fountain';
      final cover = s.k == kCoverTip; // corrector: grosor parejo, sin presión
      final minF = cover ? 1.0 : (fountain ? .15 : .35), rangeF = cover ? 0.0 : (fountain ? 1.7 : 1.3);
      final w = _W(feather > 0, _capFor(s.k, n));
      if (n == 1) {
        _circle(w, x(0), y(0), s.w * (minF + rangeF * pr(0)) / 2, feather > 0 ? argb : 0, 16, feather: feather);
        return w.done();
      }
      final xs = Float64List(n), ys = Float64List(n), hw = Float64List(n);
      var f = 1.0;
      for (var i = 0; i < n; i++) {
        // el grosor del tramo i-1..i usa la presión del punto i; el primer punto copia al segundo
        final q = i == 0 ? 1 : i;
        if (i > 0 && fountain) {
          final dist = sqrt(pow(x(i) - x(i - 1), 2) + pow(y(i) - y(i - 1), 2));
          final target = (1.25 - dist / (s.w * 3 + 3)).clamp(.45, 1.15);
          f = f * .7 + target * .3;
        }
        xs[i] = x(i);
        ys[i] = y(i);
        hw[i] = s.w * (minF + rangeF * pr(q)) * (fountain ? (i == 0 ? 1 : f) : 1) / 2;
      }
      if (fountain) hw[0] = hw.length > 1 ? hw[1] : hw[0];
      _stripDedupe(w, xs, ys, hw, feather > 0 ? _u32(n, argb) : null, round: true, feather: feather);
      return w.done();
  }
}

/// Número pseudoaleatorio estable en [0, 1) a partir de dos enteros (hash de bits, sin Random).
double _rnd(int i, int salt) {
  var x = (i * 374761393 + salt * 668265263) & 0xFFFFFFFF;
  x = ((x ^ (x >> 16)) * 0x45d9f3b) & 0xFFFFFFFF;
  x = ((x ^ (x >> 16)) * 0x45d9f3b) & 0xFFFFFFFF;
  x ^= x >> 16;
  return x / 4294967296.0;
}

/// Mezcla el color [rgb] hacia [to] (ambos 0xRRGGBB) una fracción [t].
int _mix(int rgb, int to, double t) {
  int ch(int sh) => (((rgb >> sh) & 255) * (1 - t) + ((to >> sh) & 255) * t).round().clamp(0, 255);
  return ch(16) << 16 | ch(8) << 8 | ch(0);
}

/// Variación de alfa del lápiz por vértice: pseudoaleatoria pero estable (depende solo del índice global del punto),
/// entre [_grainLo] y [_grainHi] (se probó: más variación aleja al lápiz del dibujo viejo en la métrica del test).
const double _grainLo = .85, _grainHi = 1.15;
double _grain(int i, int salt) {
  final h = ((i * 7919 + salt * 104729) * 2654435761 >> 7) % 1021;
  return _grainLo + (_grainHi - _grainLo) * h / 1020;
}

/// Curva del trazo suave: pasa por los puntos medios con los puntos como control (como el `Path` viejo).
void _smoothCenterline(List<double> p, List<double> xs, List<double> ys, {int maxSteps = 8}) {
  final n = p.length ~/ 2;
  xs.add(p[0]);
  ys.add(p[1]);
  if (n == 1) return;
  var cx = p[0], cy = p[1]; // desde dónde sale el tramo
  for (var i = 1; i < n - 1; i++) {
    final qx = p[i * 2], qy = p[i * 2 + 1];
    final ex = (qx + p[i * 2 + 2]) / 2, ey = (qy + p[i * 2 + 3]) / 2;
    final len = (qx - cx).abs() + (qy - cy).abs() + (ex - qx).abs() + (ey - qy).abs();
    final steps = (len / 5).ceil().clamp(1, maxSteps);
    for (var k = 1; k <= steps; k++) {
      final t = k / steps, u = 1 - t;
      xs.add(u * u * cx + 2 * u * t * qx + t * t * ex);
      ys.add(u * u * cy + 2 * u * t * qy + t * t * ey);
    }
    cx = ex;
    cy = ey;
  }
  xs.add(p[n * 2 - 2]);
  ys.add(p[n * 2 - 1]);
}

class _W implements ShapeSink {
  final bool colored;
  // búferes tipados que crecen (se duplican al llenarse): sin un objeto por número y sin copias intermedias
  Float32List _pos;
  Uint16List _idx;
  Int32List? _cols;
  int _nv = 0, _ni = 0;

  /// [vertices]: cantidad de vértices esperada (capacidad inicial; crece sola si hace falta).
  _W(this.colored, [int vertices = 64])
    : _pos = Float32List(max(vertices, 8) * 2),
      _idx = Uint16List(max(vertices, 8) * 3),
      _cols = colored ? Int32List(max(vertices, 8)) : null;

  @override
  int get count => _nv;
  @override
  int v(double x, double y, [int c = 0]) {
    if (_nv * 2 + 2 > _pos.length) {
      _pos = Float32List(_pos.length * 2)..setRange(0, _nv * 2, _pos);
    }
    _pos[_nv * 2] = x;
    _pos[_nv * 2 + 1] = y;
    if (colored) {
      var cs = _cols!;
      if (_nv + 1 > cs.length) {
        cs = _cols = Int32List(cs.length * 2)..setRange(0, _nv, cs);
      }
      cs[_nv] = c;
    }
    return _nv++;
  }

  @override
  void tri(int a, int b, int c) {
    if (_ni + 3 > _idx.length) {
      _idx = Uint16List(_idx.length * 2)..setRange(0, _ni, _idx);
    }
    _idx[_ni] = a;
    _idx[_ni + 1] = b;
    _idx[_ni + 2] = c;
    _ni += 3;
  }

  void quad(int a, int b, int c, int d) {
    tri(a, b, c);
    tri(a, c, d);
  }

  /// Copias exactas del largo usado (sin la capacidad sobrante).
  MeshPart done() => MeshPart(_pos.sublist(0, _nv * 2), _idx.sublist(0, _ni), _cols?.sublist(0, _nv));
}

/// Arreglos de doubles / colores ARGB (sin signo: el valor leído es el mismo que en una lista común) de largo [n] con
/// todo en [x]: la VM no guarda un objeto por elemento.
Float64List _f64(int n, double x) => Float64List(n)..fillRange(0, n, x);
Uint32List _u32(int n, int x) => Uint32List(n)..fillRange(0, n, x);

const _capSteps = 8;

/// Círculo (abanico) de [steps] lados. Con [feather] > 0 (y colores por vértice) el borde es un anillo de alfa 0.
void _circle(_W w, double cx, double cy, double r, int col, int steps, {double feather = 0}) {
  if (feather > 0 && w.colored) {
    final rc = max(r - feather / 2, r * .3), ro = r + feather / 2, c0 = col & 0x00FFFFFF;
    final c = w.v(cx, cy, col);
    final inner = w.count, outer = inner + steps;
    for (var k = 0; k < steps; k++) {
      final a = 2 * pi * k / steps;
      w.v(cx + rc * cos(a), cy + rc * sin(a), col);
    }
    for (var k = 0; k < steps; k++) {
      final a = 2 * pi * k / steps;
      w.v(cx + ro * cos(a), cy + ro * sin(a), c0);
    }
    for (var k = 0; k < steps; k++) {
      final k1 = (k + 1) % steps;
      w.tri(c, inner + k, inner + k1);
      w.quad(inner + k, outer + k, outer + k1, inner + k1);
    }
    return;
  }
  final c = w.v(cx, cy, col);
  final first = w.v(cx + r, cy, col);
  var prev = first;
  for (var k = 1; k < steps; k++) {
    final a = 2 * pi * k / steps;
    final cur = w.v(cx + r * cos(a), cy + r * sin(a), col);
    w.tri(c, prev, cur);
    prev = cur;
  }
  w.tri(c, prev, first);
}

/// Media vuelta de abanico en ([cx],[cy]): del lado [nx],[ny] por el sentido [dx],[dy] al lado opuesto.
void _semi(_W w, double cx, double cy, double nx, double ny, double dx, double dy, double r, int col) {
  final c = w.v(cx, cy, col);
  var prev = w.v(cx + nx * r, cy + ny * r, col);
  for (var k = 1; k <= _capSteps; k++) {
    final a = pi * k / _capSteps;
    final ca = cos(a), sa = sin(a);
    final cur = w.v(cx + (nx * ca + dx * sa) * r, cy + (ny * ca + dy * sa) * r, col);
    w.tri(c, prev, cur);
    prev = cur;
  }
}

/// Como [_strip] pero sacando antes los puntos repetidos (el ancho de un repetido se pierde).
void _stripDedupe(
  _W w,
  List<double> x,
  List<double> y,
  List<double> hw,
  List<int>? col, {
  required bool round,
  required double feather,
}) {
  // buferes del largo de entrada (el de salida es a lo sumo ese); [c] es cuántos se usaron
  final bx = Float64List(x.length), by = Float64List(x.length), bh = Float64List(x.length);
  final bc = col == null ? null : Uint32List(x.length);
  bx[0] = x[0];
  by[0] = y[0];
  bh[0] = hw[0];
  bc?[0] = col![0];
  var c = 1;
  for (var i = 1; i < x.length; i++) {
    if ((x[i] - bx[c - 1]).abs() + (y[i] - by[c - 1]).abs() < .02) {
      bh[c - 1] = hw[i];
      bc?[c - 1] = col![i];
      continue;
    }
    bx[c] = x[i];
    by[c] = y[i];
    bh[c] = hw[i];
    bc?[c] = col![i];
    c++;
  }
  final xs = Float64List.sublistView(bx, 0, c), ys = Float64List.sublistView(by, 0, c);
  final hs = Float64List.sublistView(bh, 0, c);
  final cs = bc == null ? null : Uint32List.sublistView(bc, 0, c);
  if (xs.length < 2) {
    _circle(w, xs[0], ys[0], hs[0], cs?[0] ?? 0, 16, feather: cs == null ? 0 : feather);
    return;
  }
  _strip(w, xs, ys, hs, cs, round: round, feather: feather);
}

/// Tira de triángulos a lo largo de la línea [x],[y] (sin puntos repetidos, al menos 2) con semiancho [hw] en
/// cada punto. Uniones suaves por bisectriz; en giros de más de 60° se corta la tira y se agrega un círculo
/// chico en el punto. Tapas redondas (o rectas si [round] es false). Con [feather] > 0 cada borde lleva una
/// franja exterior de alfa 0 (antialias barato; hace falta [col]).
void _strip(
  _W w,
  List<double> x,
  List<double> y,
  List<double> hw,
  List<int>? col, {
  required bool round,
  required double feather,
}) {
  final m = x.length;
  final dx = _f64(m - 1, 0), dy = _f64(m - 1, 0);
  for (var i = 0; i < m - 1; i++) {
    final ex = x[i + 1] - x[i], ey = y[i + 1] - y[i];
    final l = sqrt(ex * ex + ey * ey);
    dx[i] = ex / l;
    dy[i] = ey / l;
  }
  int colAt(int i) => col == null ? 0 : col[i];
  final fe = feather > 0 && col != null;
  // un "par" son 2 vértices (o 4 con borde difuminado) consecutivos: devuelve el índice del primero
  int pair(int i, double nx, double ny, double scale) {
    final h = hw[i] * scale;
    if (!fe) {
      final v0 = w.v(x[i] + nx * h, y[i] + ny * h, colAt(i));
      w.v(x[i] - nx * h, y[i] - ny * h, colAt(i));
      return v0;
    }
    final hc = max(h - feather / 2, h * .3), ho = h + feather / 2;
    final c0 = colAt(i) & 0x00FFFFFF;
    final v0 = w.v(x[i] + nx * ho, y[i] + ny * ho, c0);
    w.v(x[i] + nx * hc, y[i] + ny * hc, colAt(i));
    w.v(x[i] - nx * hc, y[i] - ny * hc, colAt(i));
    w.v(x[i] - nx * ho, y[i] - ny * ho, c0);
    return v0;
  }

  final k = fe ? 4 : 2;
  void join(int a, int b) {
    for (var j = 0; j < k - 1; j++) {
      w.quad(a + j, a + j + 1, b + j + 1, b + j);
    }
  }

  // tapa de arranque
  if (round) _semi(w, x[0], y[0], -dy[0], dx[0], -dx[0], -dy[0], hw[0], colAt(0));
  var prev = pair(0, -dy[0], dx[0], 1);
  for (var i = 1; i < m - 1; i++) {
    final dot = dx[i - 1] * dx[i] + dy[i - 1] * dy[i];
    if (dot >= .5) {
      var bx = -dy[i - 1] - dy[i], by = dx[i - 1] + dx[i];
      final bl = sqrt(bx * bx + by * by);
      bx /= bl;
      by /= bl;
      final scale = 1 / max(bx * -dy[i] + by * dx[i], .5);
      final cur = pair(i, bx, by, scale);
      join(prev, cur);
      prev = cur;
    } else {
      // giro cerrado: termina el tramo anterior, empieza otro y se redondea el vértice
      join(prev, pair(i, -dy[i - 1], dx[i - 1], 1));
      _circle(w, x[i], y[i], hw[i], colAt(i), 10, feather: fe ? feather : 0);
      prev = pair(i, -dy[i], dx[i], 1);
    }
  }
  join(prev, pair(m - 1, -dy[m - 2], dx[m - 2], 1));
  if (round) _semi(w, x[m - 1], y[m - 1], -dy[m - 2], dx[m - 2], dx[m - 2], dy[m - 2], hw[m - 1], colAt(m - 1));
}
