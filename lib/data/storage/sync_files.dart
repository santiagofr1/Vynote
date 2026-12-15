part of '../storage.dart';

/// Archivos para la sincronización (lib/sync), cerrados y del cuaderno abierto en vivo.
extension StorageSyncFiles on Storage {
  // ================= para la sincronización (lib/sync) =================
  // La sincronización escribe y borra archivos de cuadernos CERRADOS por acá (nunca los de uno abierto en el editor:
  // ver SyncEngine). Pasan por las mismas escrituras atómicas y colas que el resto, y solo se aceptan rutas conocidas.

  /// El archivo de [rel] (ruta relativa de sync_paths.dart o `sync_state.json`).
  File syncFile(String rel) => File('${dir.path}/${_checkSyncPath(rel)}');

  /// Escribe [rel] de forma atómica (temporal + rename), esperando que termine el guardado en curso de su cuaderno.
  Future<void> writeSyncFile(String rel, List<int> bytes) async {
    final nb = notebookIdOf(_checkSyncPath(rel));
    if (nb != null) await _idle(nb);
    if (rel == 'index.json') {
      await _writeIndexBytes(bytes); // el índice bueno de antes pasa a index.json.bak
    } else {
      await _writeBytes(syncFile(rel), bytes);
    }
    if (nb != null) {
      _disk.remove(nb); // lo que recuerda del disco ya no vale: al abrir se vuelve a leer
      _metaDone.remove(nb);
    }
  }

  Future<void> deleteSyncFile(String rel) async {
    final nb = notebookIdOf(_checkSyncPath(rel));
    if (nb != null) await _idle(nb);
    final f = syncFile(rel);
    if (await f.exists()) await f.delete();
    if (nb != null) {
      _disk.remove(nb);
      _metaDone.remove(nb);
    }
  }

  // ---- cuaderno ABIERTO en el editor (sincronización en vivo) ----
  // Ninguno de estos métodos hace `_disk.remove`: mantienen coherente lo que se recuerda del disco para que el guardado y
  // [unloadSheets] sigan andando. Ninguno llama a [onSaved]: lo que se aplica ya es lo de la nube, no hay nada que subir.

  /// El md5 del archivo [f] (null si no existe): el mismo que usa la sincronización.
  Future<String?> _fileMd5(File f) async => await f.exists() ? _hash(await f.readAsBytes()) : null;

  /// El md5 del archivo de la hoja [sheetId] en disco (null si no existe).
  @visibleForTesting
  Future<String?> sheetFileMd5(String nbId, String sheetId) => _fileMd5(sheetFile(nbId, sheetId));

  /// El md5 del `notebook.json` de [nbId] en disco (null si no existe). Sincrónico: se usa en el mismo turno en que se aplica
  /// algo a la memoria, sin que nada se cuele en el medio.
  String? notebookJsonMd5Sync(String nbId) {
    final f = _nbFile(nbId);
    return f.existsSync() ? _hash(f.readAsBytesSync()) : null;
  }

  /// Hay un guardado de [nbId] en curso.
  bool isSaving(String nbId) => _queues[nbId]?.running != null;

  /// En memoria hay datos del cuaderno (orden, títulos, secciones...) que todavía no están en su notebook.json. La última
  /// hoja vista de cada sección (`last`) no cuenta: cambia con cada scroll y no es un cambio que haya que guardar.
  bool hasUnsavedMeta(NotebookDoc doc) {
    final st = _disk[doc.nb.id];
    if (st == null) return true;
    String key(Object? j) {
      final m = Map<String, dynamic>.of(j as Map<String, dynamic>);
      m['sections'] = [
        for (final s in (m['sections'] as List? ?? const []))
          Map<String, dynamic>.of(s as Map<String, dynamic>)..remove('last'),
      ];
      return jsonEncode(m);
    }

    try {
      return key(_diskJson(doc.nb)) != key(jsonDecode(st.meta));
    } catch (_) {
      // no se pudo comparar: se asume que cambió
      return true;
    }
  }

  /// Reemplaza el contenido de la hoja [sheetId] de [doc] (abierto) por [bytes] (un `.sheet` válido). Solo si el archivo en
  /// disco sigue teniendo el md5 [expectDiskMd5] y la hoja se puede soltar ([canUnload] además de las reglas de
  /// [unloadSheets]: no sucia, sin guardado en curso, igual a su archivo). Si estaba cargada se suelta, se escribe y se vuelve
  /// a cargar (el editor se entera por [NotebookDoc.addLoadListener]). Si el usuario dibuja en la hoja mientras está suelta,
  /// el trazo queda "caído" y al cargarla se junta y se marca sucia: no se pierde. false = no se pudo, no se tocó nada.
  Future<bool> replaceSheetLive(
    NotebookDoc doc,
    String sheetId,
    Uint8List bytes,
    String expectDiskMd5, {
    bool Function(String id)? canUnload,
  }) async {
    final nb = doc.nb;
    if (!nb.allSheets.any((m) => m.id == sheetId)) {
      return false; // (una hoja de otra sección no está en [doc]: solo su archivo)
    }
    await _idle(nb.id);
    final f = sheetFile(nb.id, sheetId);
    if (await _fileMd5(f) != expectDiskMd5) return false;
    final wasLoaded = doc.isLoaded(sheetId);
    if (wasLoaded) {
      final r = await unloadSheets(doc, [sheetId], canUnload: canUnload);
      if (!r.unloaded.contains(sheetId)) return false;
    }
    try {
      if (await _fileMd5(f) != expectDiskMd5 || _queues[nb.id]?.running != null) return false;
      await _writeBytes(f, bytes);
      final st = _disk[nb.id];
      st?.hashes.remove(sheetId); // se vuelven a anotar al cargar
      st?.digests.remove(sheetId);
      return true;
    } finally {
      if (wasLoaded) await loadSheets(doc, [sheetId]);
    }
  }

  /// Escribe el archivo de una hoja que [nb] todavía no tiene (llega antes que el notebook.json que la nombra). false si el
  /// cuaderno ya la tiene o si el archivo ya existe.
  Future<bool> writeNewSheetLive(Notebook nb, String sheetId, Uint8List bytes) async {
    if (nb.allSheets.any((m) => m.id == sheetId)) return false;
    final f = sheetFile(nb.id, sheetId);
    if (await f.exists()) return false;
    await _writeBytes(f, bytes); // el guardado solo borra ids de `onDisk` / `hashes`: este no está en ninguno
    return true;
  }

  /// Borra el archivo de una hoja que [nb] ya no tiene. false si la sigue teniendo o si en disco no está lo que se esperaba.
  Future<bool> deleteSheetLive(Notebook nb, String sheetId, String expectDiskMd5) async {
    if (nb.allSheets.any((m) => m.id == sheetId)) return false;
    await _idle(nb.id);
    final f = sheetFile(nb.id, sheetId);
    if (await _fileMd5(f) != expectDiskMd5 || nb.allSheets.any((m) => m.id == sheetId)) return false;
    await f.delete();
    final st = _disk[nb.id];
    st?.hashes.remove(sheetId);
    st?.digests.remove(sheetId);
    st?.onDisk.remove(sheetId);
    return true;
  }

  /// Después de aplicar en memoria un notebook.json de la nube: lo escribe tal cual ([bytes]: así su md5 en disco es el de la
  /// base de la sincronización y no hay ida y vuelta) y deja anotado que lo que hay en memoria es lo guardado. Se llama en el
  /// mismo turno en que se aplicó a la memoria (sin await antes): la escritura queda encolada antes que cualquier guardado
  /// posterior, que además lleva la estructura nueva. Quien llama se asegura de que no haya un guardado en curso ([isSaving]).
  Future<void> adoptNotebookJsonLive(NotebookDoc doc, Uint8List bytes) {
    final nb = doc.nb;
    final write = _writeBytes(_nbFile(nb.id), bytes);
    final st = _disk[nb.id];
    if (st != null) {
      st.meta = jsonEncode(_diskJson(nb));
      st.onDisk = {for (final m in nb.allSheets) m.id};
    }
    _metaDone[nb.id] = jsonEncode(_metaOf(nb));
    return write;
  }

  /// Saca las carpetas vacías de un cuaderno al que la sincronización le borró todos los archivos.
  Future<void> pruneEmptyNotebookDir(String id) async {
    final sheets = _sheetsDir(id);
    if (await sheets.exists() && await sheets.list().isEmpty) await sheets.delete();
    final d = nbDir(id);
    if (await d.exists() && await d.list().isEmpty) await d.delete();
  }
}

String _checkSyncPath(String rel) {
  if (rel != kSyncStateFile && rel != kSyncCryptoCacheFile && !isSyncPath(rel)) {
    throw ArgumentError('ruta no sincronizable: $rel');
  }
  return rel;
}
