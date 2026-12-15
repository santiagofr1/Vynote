part of '../storage.dart';

/// Abrir cuadernos: lista de hojas, carga perezosa (y descarga) de hojas, mallas y lecturas sueltas.
extension StorageLoad on Storage {
  /// Completa [nb] (secciones y hojas) con lo que dice su notebook.json (vacío si falta o está roto). [nb].sheets queda con
  /// las hojas de la sección activa y [nb].otherSheets con las demás.
  Future<void> _readSheetList(Notebook nb) async {
    nb.clearSheets();
    final f = _nbFile(nb.id);
    var damaged = false;
    if (await f.exists()) {
      try {
        nb.loadSheetsJson(jsonDecode(await f.readAsString()) as Map);
      } catch (e, st) {
        Log.w('storage', 'notebook.json de ${nb.id} dañado: se rearman las hojas', e, st);
        nb.clearSheets();
        damaged = true;
      }
    }
    // notebook.json roto (o sin ninguna hoja pero con archivos de hojas): NUNCA se toma por "cuaderno vacío" (el barrido de
    // `_sweep` borraría todas las hojas). Se aparta una copia del roto y la lista se arma con los `.sheet` que hay.
    if (nb.allSheets.isEmpty) await _rebuildSheetList(nb, apart: damaged);
  }

  /// Arma la lista de hojas de [nb] con los archivos de `sheets/` (más viejos primero: es lo más parecido al orden de
  /// creación). Se pierden títulos, fondos y secciones de las hojas, no su contenido. [apart]: aparta el notebook.json roto.
  Future<void> _rebuildSheetList(Notebook nb, {required bool apart}) async {
    final d = _sheetsDir(nb.id);
    final found = <(DateTime, String)>[];
    if (await d.exists()) {
      await for (final e in d.list(followLinks: false)) {
        final name = e.uri.pathSegments.last;
        if (e is File && name.endsWith('.sheet') && isSafeId(name.substring(0, name.length - 6))) {
          found.add(((await e.stat()).modified, name.substring(0, name.length - 6)));
        }
      }
    }
    if (apart) {
      final f = _nbFile(nb.id);
      await f.rename('${f.path}.corrupto-${DateTime.now().millisecondsSinceEpoch}');
    }
    if (found.isEmpty) return;
    found.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
    for (final (_, id) in found) {
      nb.sheets.add(SheetMeta(id, bg: nb.bg, paper: nb.paper, spacing: nb.spacing, size: nb.size, section: nb.active));
    }
  }

  // ================= cuadernos =================
  /// Lee todas las hojas de la sección activa del cuaderno (decodificadas en otro isolate): todas quedan cargadas.
  /// Las de las otras secciones no se leen. Para los tests; la app abre con [openNotebook].
  /// Una hoja que falta o está rota queda vacía; la rota se aparta como `.roto` para no pisarla.
  Future<NotebookDoc> loadNotebook(Notebook nb) async {
    if (nb.sheets.isEmpty) await _readSheetList(nb);
    return openNotebook(nb, radius: nb.sheets.length, meshAll: true);
  }

  /// Abre el cuaderno leyendo notebook.json y SOLO las hojas de [around] - [radius] a [around] + [radius]
  /// (con [radius] negativo no carga ninguna). Las demás quedan sin cargar: se piden con [loadSheets]. La hoja [around] llega
  /// con las mallas de sus trazos armadas; las de las vecinas se arman enseguida en segundo plano ([meshesIdle]), salvo
  /// con [meshAll] (todas antes de devolver).
  ///
  /// Abre la sección activa de [nb]; las hojas de las otras secciones solo figuran en `onDisk` (para que ni el guardado
  /// ni la limpieza las tomen por sobrantes): sus archivos no se tocan.
  Future<NotebookDoc> openNotebook(Notebook nb, {int around = 0, int radius = 2, bool meshAll = false}) async {
    if (nb.sheets.isEmpty) await _readSheetList(nb);
    final onDisk = {for (final s in nb.allSheets) s.id};
    final doc = NotebookDoc.lazy(nb);
    // los hashes de las hojas sin cargar son desconocidos: no se tocan hasta leerlas
    _disk[nb.id] = _DiskState({}, jsonEncode(_diskJson(nb)), onDisk);
    final n = nb.sheets.length;
    if (radius >= 0 && n > 0) {
      final from = (around - radius).clamp(0, n - 1), to = (around + radius).clamp(0, n - 1);
      // la hoja inicial llega con las mallas armadas; las vecinas se arman enseguida, en segundo plano
      await loadSheets(doc, [
        for (var k = from; k <= to; k++) nb.sheets[k].id,
      ], meshFirst: meshAll ? null : {nb.sheets[around.clamp(0, n - 1)].id});
    }
    await _sweep(nb);
    return doc;
  }

  /// Pasa el cuaderno a la sección [id]: espera el guardado en curso, la activa y reabre (con la última hoja vista de
  /// esa sección). Quien llama tiene que haber guardado lo pendiente y soltado el documento viejo (que ya no vale).
  /// Escribe enseguida `notebook.json` (la sección activa se recuerda) y las hojas nuevas que hagan falta (una sección
  /// recién creada). Si falla, vuelve a la sección anterior y relanza el error.
  Future<NotebookDoc> openSection(Notebook nb, String id) async {
    await _idle(nb.id);
    final prev = nb.active;
    try {
      nb.activate(id);
      final doc = await openNotebook(nb, around: nb.last);
      _disk[nb.id]!.meta = ''; // lo que se recuerda de disco ya no es el notebook.json: se vuelve a escribir
      await saveNotebook(doc);
      return doc;
    } catch (_) {
      nb.activate(prev);
      rethrow;
    }
  }

  /// Carga de disco las hojas [ids] que no estén cargadas (leyendo y decodificando en otro isolate) y las pone en [doc].
  /// Devuelve los ids que cargó. Si falla la lectura no se carga NINGUNA (y se lanza el error): una hoja sin cargar
  /// no se pisa, pero una hoja "cargada vacía" por un error de lectura sí se guardaría vacía.
  ///
  /// [meshFirst]: si se da, solo las mallas de esas hojas se arman antes de devolver (llegan con la hoja); las de las
  /// demás se arman después en otros isolates ([_meshLater]) sin hacer esperar a quien llama. Si no, todas van con la hoja.
  Future<List<String>> loadSheets(NotebookDoc doc, Iterable<String> ids, {Set<String>? meshFirst}) async {
    final nb = doc.nb;
    final want = [
      for (final id in ids.toSet())
        if (!doc.isLoaded(id) && doc.indexOfSheet(id) >= 0) id,
    ];
    if (want.isEmpty) return [];
    final raw = <Uint8List?>[];
    final tRead = developer.TimelineTask()..start('ON loadSheets leer disco', arguments: {'hojas': want.length});
    try {
      for (final id in want) {
        final f = sheetFile(nb.id, id);
        raw.add(await f.exists() ? await f.readAsBytes() : null);
      }
    } catch (_) {
      if (want.every((id) => doc.indexOfSheet(id) < 0)) return []; // se borraron mientras tanto
      rethrow;
    } finally {
      tRead.finish();
    }
    final tDec = developer.TimelineTask()
      ..start('ON loadSheets decodificar (isolate)', arguments: {'hojas': want.length});
    final List<(SheetContent, String)?> decoded;
    try {
      decoded = await _decodeDigestInIsolate(options, raw, [
        for (final id in want) options.meshesOnLoad && (meshFirst?.contains(id) ?? true),
      ]);
    } finally {
      tDec.finish();
    }
    final state = _disk.putIfAbsent(nb.id, () => _DiskState({}, '', {for (final s in nb.allSheets) s.id}));
    final done = <String>[];
    final later = <Stroke>[];
    for (var i = 0; i < want.length; i++) {
      final id = want[i];
      if (doc.isLoaded(id) || doc.indexOfSheet(id) < 0) continue; // otro la cargó, o se borró: no se pisa nada
      final c = decoded[i]?.$1;
      if (c == null && raw[i] != null) {
        final f = sheetFile(nb.id, id);
        if (await f.exists()) await f.rename('${f.path}.roto');
      }
      if (doc.isLoaded(id) || doc.indexOfSheet(id) < 0) continue; // (el rename esperó)
      if (doc.attachSheet(id, c ?? SheetContent())) {
        if (c != null) {
          state.hashes[id] = _hash(raw[i]!);
          state.digests[id] = decoded[i]!.$2;
        }
        done.add(id);
        if (c != null && options.meshesOnLoad && meshFirst != null && !meshFirst.contains(id)) later.addAll(c.strokes);
      }
    }
    if (later.isNotEmpty) {
      final f = _meshLater(later);
      _meshJobs.add(f);
      unawaited(f.whenComplete(() => _meshJobs.remove(f)));
    }
    return done;
  }

  /// Se completa cuando terminaron las mallas que se están armando en segundo plano (para los tests).
  Future<void> get meshesIdle async {
    while (_meshJobs.isNotEmpty) {
      await Future.wait(List.of(_meshJobs));
    }
  }

  /// Arma en otros isolates las mallas de [strokes] que todavía no tienen (hojas vecinas de la inicial). Si mientras
  /// tanto el trazo cambió (otra [Stroke.meshGen]) o ya se armó la malla (el painter la arma al primer dibujo), el
  /// resultado se descarta. Los errores se ignoran: la malla se arma al primer dibujo, como siempre.
  Future<void> _meshLater(List<Stroke> strokes) async {
    final todo = [
      for (final s in strokes)
        if (s.mesh == null) s,
    ];
    if (todo.isEmpty) return;
    final par = options.isolates ? min(options.loadParallelism, (todo.length / 8).ceil()) : 1;
    final gens = [for (final s in todo) s.meshGen];
    final feather = meshFeather;
    // solo valores (no los Stroke, que arrastran a la UI): [k, c, w, o, copia de los puntos]
    final specs = [for (final s in todo) (s.id, s.k, s.c, s.w, s.o, Float64List.fromList(s.pts), s.pp)];
    final groups = <List<int>>[
      for (var g = 0; g < max(1, par); g++) [for (var i = g; i < todo.length; i += max(1, par)) i],
    ];
    try {
      final parts = await Future.wait([
        for (final g in groups) _meshSpecs(options, [for (final i in g) specs[i]], feather),
      ]);
      for (var gi = 0; gi < groups.length; gi++) {
        for (var j = 0; j < groups[gi].length; j++) {
          final i = groups[gi][j], s = todo[i], m = parts[gi][j];
          if (m != null && s.mesh == null && s.meshGen == gens[i]) s.mesh = m;
        }
      }
    } catch (e) {
      Log.w('storage', 'no se pudieron armar las mallas vecinas', e);
    }
  }

  /// Suelta de memoria las hojas [ids] cargadas. Solo suelta una hoja si TODO esto se cumple:
  /// no hay un guardado en curso, no tiene cambios sin guardar, se conoce su archivo en disco, [canUnload] lo permite
  /// y el contenido en memoria tiene la misma huella ([sheetDigest]) que el archivo (si no, se la marca sucia para que se guarde:
  /// va en [healed], hay que pedir un guardado). Lo que no se suelta queda cargado.
  Future<({List<String> unloaded, List<String> healed})> unloadSheets(
    NotebookDoc doc,
    Iterable<String> ids, {
    bool Function(String id)? canUnload,
  }) async {
    final nb = doc.nb;
    final unloaded = <String>[], healed = <String>[];
    await _idle(nb.id);
    final state = _disk[nb.id];
    bool ok(String id) =>
        doc.isLoaded(id) &&
        !doc.isSheetDirty(id) &&
        state != null &&
        state.hashes.containsKey(id) &&
        state.digests.containsKey(id) &&
        (canUnload?.call(id) ?? true);
    final cand = [
      for (final id in ids.toSet())
        if (ok(id)) id,
    ];
    if (state == null || cand.isEmpty) return (unloaded: unloaded, healed: healed);
    final contents = trace('ON unloadSheets splitSheets', () => doc.splitSheets(cand.toSet()));
    final tDig = developer.TimelineTask()..start('ON unloadSheets huella (isolate)', arguments: {'hojas': cand.length});
    final List<String> digests;
    try {
      digests = await _digestInIsolate(options, [for (final id in cand) contents[id]!]);
    } finally {
      tDig.finish();
    }
    for (var i = 0; i < cand.length; i++) {
      final id = cand[i];
      // desde acá todo es sincrónico: lo que se chequea es lo que vale al soltar
      if (_queues[nb.id]?.running != null) continue; // empezó un guardado mientras se codificaba: otra vez será
      if (!ok(id)) continue;
      if (state.digests[id] != digests[i]) {
        Log.w('storage', 'la hoja $id en memoria no es igual a su archivo: se marca para guardar y no se suelta');
        doc.markDirtySheet(doc.indexOfSheet(id));
        healed.add(id);
        continue;
      }
      if (doc.detachSheet(id)) unloaded.add(id);
    }
    return (unloaded: unloaded, healed: healed);
  }

  /// Espera a que no haya ningún guardado en curso de ese cuaderno.
  Future<void> _idle(String nbId) async {
    while (true) {
      final r = _queues[nbId]?.running;
      if (r == null) return;
      try {
        await r;
      } catch (_) {
        // el error de esa escritura ya le llegó a quien la pidió
      }
    }
  }

  /// El contenido de la hoja [m] leído de disco, sin tocar ningún documento (vacío si falta o está rota).
  Future<SheetContent> readSheetContent(Notebook nb, SheetMeta m) async {
    final f = sheetFile(nb.id, m.id);
    if (!await f.exists()) return SheetContent();
    return (await _decodeInIsolate(options, [await f.readAsBytes()])).single ?? SheetContent();
  }

  /// Los textos y notas de la hoja [m] leyéndola de disco (en otro isolate), sin dejarla en memoria. Para buscar
  /// en las hojas sin cargar. `y` es local a la hoja.
  Future<List<SheetText>> readSheetTexts(Notebook nb, SheetMeta m) async {
    final f = sheetFile(nb.id, m.id);
    if (!await f.exists()) return [];
    final bytes = await f.readAsBytes();
    return _compute(options.isolates, () => _textsOf(bytes));
  }

  /// Una sola hoja (miniatura de la biblioteca), sin tocar el resto del cuaderno.
  Future<NotebookDoc?> loadSheetDoc(Notebook nb, int index) async {
    if (index < 0 || index >= nb.sheets.length) return null;
    final meta = nb.sheets[index];
    try {
      final bytes = await sheetFile(nb.id, meta.id).readAsBytes();
      return NotebookDoc.single(meta, (await _decodeInIsolate(options, [bytes])).single ?? SheetContent());
    } catch (e, st) {
      Log.w('storage', 'no se pudo leer la hoja ${meta.id}: se muestra vacía', e, st);
      return NotebookDoc.single(meta, SheetContent());
    }
  }
}
