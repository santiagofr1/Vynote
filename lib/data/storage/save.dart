part of '../storage.dart';

/// Guardar cuadernos: cola de guardado, escritura de hojas, barrido, copia y borrado.
extension StorageSave on Storage {
  /// Copia los archivos de las hojas de [src] a [copy] (con sus mismas hojas y ids) sin cargar nada.
  Future<void> copyNotebookFiles(Notebook src, Notebook copy) async {
    await _idle(src.id);
    if (src.sheets.isEmpty) await _readSheetList(src);
    for (final m in src.allSheets) {
      final from = sheetFile(src.id, m.id);
      if (!await from.exists()) continue;
      final to = sheetFile(copy.id, m.id);
      await to.parent.create(recursive: true);
      final tmp = File('${to.path}.tmp');
      await from.copy(tmp.path);
      await tmp.rename(to.path);
    }
    await _writeJson(_nbFile(copy.id), _diskJson(copy));
  }

  /// Espera a que termine el guardado en curso de [nbId] (para leer sus archivos al exportar).
  Future<void> settle(String nbId) => _idle(nbId);

  /// Escribe en disco un cuaderno que viene de afuera (importar un `.vynote`): los archivos de las hojas tal cual
  /// ([sheetFiles]: id de hoja → bytes) y su notebook.json. Si algo falla borra lo escrito.
  Future<void> writeImportedNotebook(Notebook nb, Map<String, Uint8List> sheetFiles) async {
    try {
      for (final e in sheetFiles.entries) {
        await _writeBytes(sheetFile(nb.id, e.key), e.value);
      }
      await _writeJson(_nbFile(nb.id), _diskJson(nb));
    } catch (_) {
      await removeNotebookFiles(nb.id);
      rethrow;
    }
  }

  /// Guarda el cuaderno: codifica en otro isolate SOLO las hojas sucias (ver [NotebookDoc.takeDirty]) y escribe
  /// las que cambiaron (más notebook.json si cambió algún dato de las hojas). Los guardados de un mismo cuaderno
  /// se hacen de a uno; si llegan varios mientras se guarda, se juntan en uno solo.
  Future<void> saveNotebook(NotebookDoc doc) {
    final q = _queues.putIfAbsent(doc.id, _SaveQueue.new);
    if (q.running == null) return q.running = _drain(doc, q);
    q.waiting = doc;
    return (q.waiters ??= Completer<void>()).future;
  }

  Future<void> _drain(NotebookDoc doc, _SaveQueue q) async {
    try {
      await _saveNow(doc);
    } catch (e, st) {
      final w = q.waiters;
      q.waiters = null;
      q.waiting = null;
      q.running = null;
      w?.completeError(e, st);
      rethrow;
    }
    final next = q.waiting, w = q.waiters;
    q.waiting = null;
    q.waiters = null;
    if (next == null) {
      q.running = null;
      return;
    }
    // lo que se pidió mientras tanto: un guardado más, con el estado de ahora
    final again = q.running = _drain(next, q);
    unawaited(again.then((_) => w?.complete(), onError: (Object e, StackTrace st) => w?.completeError(e, st)));
    await again;
  }

  Future<void> _saveNow(NotebookDoc doc) async {
    final nb = doc.nb;
    // lo sucio se toma y se copia SIN esperar nada en el medio: lo que se edite desde ahora
    // se marca de nuevo y queda para el próximo guardado
    final taken = doc.takeDirty();
    try {
      final sheets = List.of(nb.sheets);
      final disk = _disk[nb.id];
      final loaded = doc.loadedSheets;
      // sin estado en disco (primer guardado) o todo sucio: se guardan todas las CARGADAS.
      // Si no, las sucias y las que nunca se escribieron (hojas nuevas, o una rota que se apartó).
      // Las hojas sin cargar NUNCA entran: su archivo es la verdad y no hay nada en memoria para escribir.
      final ids = <String>{
        for (final m in sheets)
          if (loaded.contains(m.id) &&
              (disk == null || taken.all || taken.ids.contains(m.id) || !disk.hashes.containsKey(m.id)))
            m.id,
      };
      assert(ids.every(loaded.contains), 'se intenta guardar una hoja sin cargar');
      final contents = doc.splitSheets(ids); // copia solo esas hojas: se puede seguir editando
      final order = [
        for (final m in sheets)
          if (ids.contains(m.id) && contents.containsKey(m.id)) m,
      ];
      final encoded = await _encodeInIsolate(options, [for (final m in order) contents[m.id]!]);
      final state = _disk.putIfAbsent(nb.id, () => _DiskState({}, '', {}));
      final now = DateTime.now().millisecondsSinceEpoch;
      var wrote = false; // se escribió algún archivo (para avisar a la sincronización)
      for (var k = 0; k < order.length; k++) {
        final m = order[k];
        final (bytes, hash, digest) = encoded[k];
        if (!doc.isLoaded(m.id)) {
          Log.e('storage', 'NO se escribe la hoja ${m.id}: no está cargada');
          continue;
        }
        if (state.hashes[m.id] == hash && await sheetFile(nb.id, m.id).exists()) {
          state.digests[m.id] = digest;
          continue;
        }
        m
          ..rev += 1
          ..updated = now;
        await _writeBytes(sheetFile(nb.id, m.id), bytes);
        onSheetWrite?.call(nb.id, m.id);
        wrote = true;
        state.hashes[m.id] = hash;
        state.digests[m.id] = digest; // ya está en disco: si algo falla más adelante, el hash es el cierto
      }
      final metaJson = jsonEncode(_diskJson(nb));
      if (metaJson != state.meta || !await _nbFile(nb.id).exists()) {
        await _writeBytes(_nbFile(nb.id), utf8.encode(metaJson));
        state.meta = metaJson;
        _metaDone[nb.id] = jsonEncode(_metaOf(nb));
        wrote = true;
      }
      // las hojas borradas, al final: si se corta antes, solo sobran archivos
      // (también las que no estaban cargadas: su archivo se conoce por notebook.json)
      // OJO: las hojas de TODAS las secciones (las de las otras secciones no están en `sheets` y no se pueden borrar)
      final alive = {for (final m in nb.allSheets) m.id};
      for (final gone in {...state.onDisk, ...state.hashes.keys}.where((id) => !alive.contains(id)).toList()) {
        final f = sheetFile(nb.id, gone);
        if (await f.exists()) await f.delete();
        wrote = true;
        state.hashes.remove(gone);
        state.digests.remove(gone);
      }
      state.onDisk = alive;
      if (wrote) onSaved?.call(nb.id);
    } catch (_) {
      doc.restoreDirty(taken); // no se guardó: sigue sucio
      rethrow;
    }
  }

  /// Borra los archivos sueltos de una hoja que ya no está en el cuaderno ni en el disco cache.
  ///
  /// Solo los que son MÁS VIEJOS que el notebook.json: los que dejó un guardado cortado (el guardado escribe notebook.json
  /// y recién después borra las hojas que se fueron). Uno más nuevo es una hoja que bajó la sincronización antes que el
  /// notebook.json que la nombra (las hojas se bajan primero): borrarlo hacía que la próxima pasada lo tomara por un
  /// borrado del usuario y lo borrara de la nube y de los otros dispositivos (pasó el 12/12 y el 16/12).
  Future<void> _sweep(Notebook nb) async {
    if (nb.sheets.isEmpty) return;
    final d = _sheetsDir(nb.id);
    if (!await d.exists()) return;
    final ids = {for (final s in nb.allSheets) '${s.id}.sheet'}; // de todas las secciones
    final nbStat = await _nbFile(nb.id).stat();
    if (nbStat.type == FileSystemEntityType.notFound) return;
    await for (final e in d.list()) {
      if (e is! File) continue;
      final name = e.uri.pathSegments.last;
      if (name.endsWith('.tmp')) {
        await e.delete();
      } else if (name.endsWith('.sheet') && !ids.contains(name)) {
        if ((await e.stat()).modified.isAfter(nbStat.modified)) continue; // llegó por la sync: su notebook.json viene después
        await e.delete();
      }
    }
  }

  /// Saca del disco todo lo de un cuaderno (después de esperar que termine de guardarse).
  Future<void> removeNotebookFiles(String id) async {
    await _queues[id]?.running?.catchError((_) {});
    while (_metaJobs.isNotEmpty) {
      await Future.wait(_metaJobs.toList()); // que no reescriba notebook.json a mitad del borrado
    }
    _disk.remove(id);
    _metaDone.remove(id);
    final d = nbDir(id);
    if (await d.exists()) await d.delete(recursive: true);
  }

  /// Borra el cuaderno (carpeta incluida) y lo saca del índice.
  Future<void> deleteNotebook(NotesIndex idx, Notebook nb) async {
    idx.notebooks.remove(nb);
    await saveIndex(idx);
    await removeNotebookFiles(nb.id);
  }
}
