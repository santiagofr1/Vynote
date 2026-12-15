part of '../storage.dart';

Future<R> _compute<R>(bool isolates, R Function() f) => isolates ? Isolate.run(f) : Future.sync(f);

// Los isolates se lanzan desde funciones sueltas: así el mensaje no arrastra a la [Storage].
Future<List<SheetContent?>> _decodeInIsolate(StorageOptions o, List<Uint8List?> raw) => _compute(
  o.isolates,
  () => [
    for (final b in raw)
      if (b == null) null else _tryDecode(b),
  ],
);

/// Decodifica y saca la huella del contenido de cada hoja.
///
/// Con varias hojas se reparten entre hasta [StorageOptions.loadParallelism] isolates que corren a la vez (decodificar, armar
/// las mallas y sacar la huella de una hoja de ~46k puntos son ~100 ms; en serie, abrir con 5 hojas eran ~0,5 s).
/// El resultado vuelve en el orden pedido.
Future<List<(SheetContent, String)?>> _decodeDigestInIsolate(
  StorageOptions o,
  List<Uint8List?> raw,
  List<bool> meshOf,
) async {
  final par = o.isolates ? min(o.loadParallelism, raw.length) : 1;
  final feather = meshFeather; // el global no viaja al isolate: se manda el vigente
  // (los estáticos no viajan al isolate: [meshOf] dice, por hoja, si se arman las mallas ahí)
  if (par <= 1) {
    return _compute(
      o.isolates,
      () => [
        for (var i = 0; i < raw.length; i++)
          if (raw[i] == null) null else _tryDecodeDigest(raw[i]!, meshOf[i], feather),
      ],
    );
  }
  // reparto alternado: una hoja por isolate si hay tantos como hojas
  final groups = <List<int>>[
    for (var g = 0; g < par; g++) [for (var i = g; i < raw.length; i += par) i],
  ];
  final parts = await Future.wait([
    for (final g in groups)
      _compute(o.isolates, () => [for (final i in g) raw[i] == null ? null : _tryDecodeDigest(raw[i]!, meshOf[i], feather)]),
  ]);
  final out = List<(SheetContent, String)?>.filled(raw.length, null);
  for (var g = 0; g < groups.length; g++) {
    for (var j = 0; j < groups[g].length; j++) {
      out[groups[g][j]] = parts[g][j];
    }
  }
  return out;
}

(SheetContent, String)? _tryDecodeDigest(Uint8List b, bool mesh, double feather) {
  final c = _tryDecode(b);
  if (c == null) return null;
  // las mallas de los trazos se arman acá, fuera del hilo de la UI (los buffers viajan sin copiarse)
  if (mesh) {
    for (final s in c.strokes) {
      s.mesh = buildStrokeMesh(s, feather: feather);
    }
  }
  return (c, sheetDigest(c));
}

// Desde una función suelta para que el isolate no arrastre la `Storage` (ni su estado) en el mensaje.
Future<List<StrokeMesh?>> _meshSpecs(
  StorageOptions o,
  List<(String, String, String, double, double, List<double>, PaintParams?)> specs,
  double feather,
) => _compute(
  o.isolates,
  () => [for (final s in specs) buildStrokeMesh(Stroke(s.$1, s.$2, s.$3, s.$4, s.$6, s.$5, s.$7), feather: feather)],
);

Future<List<String>> _digestInIsolate(StorageOptions o, List<SheetContent> contents) =>
    _compute(o.isolates, () => [for (final c in contents) sheetDigest(c)]);

/// (bytes, hash de los bytes, huella del contenido)
Future<List<(Uint8List, String, String)>> _encodeInIsolate(StorageOptions o, List<SheetContent> contents) =>
    _compute(o.isolates, () => [for (final c in contents) _encodeHashed(c)]);

(Uint8List, String, String) _encodeHashed(SheetContent c) {
  final b = encodeSheet(c);
  return (b, _hash(b), sheetDigest(c));
}

SheetContent? _tryDecode(Uint8List b) {
  try {
    return decodeSheet(b);
  } on SheetFormatException {
    return null;
  }
}

String _hash(Uint8List b) => md5.convert(b).toString();

List<SheetText> _textsOf(Uint8List b) {
  final c = _tryDecode(b);
  if (c == null) return [];
  return [
    for (final t in c.texts) (id: t.id, y: t.y, text: t.text, sticky: false),
    for (final it in c.items)
      if (it.type == 'sticky') (id: it.id, y: it.y, text: it.text, sticky: true),
  ];
}
