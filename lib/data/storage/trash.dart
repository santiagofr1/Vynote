part of '../storage.dart';

/// La papelera: `<dir>/trash/<id>/trash.json` y `<dir>/trash/<id>/notebook/` (lo que era `notebooks/<id>/`).
/// No es una ruta sincronizada: para la sync el cuaderno simplemente desaparece, y al restaurarlo vuelve a aparecer.
extension StorageTrash on Storage {
  Directory get _trashRoot => Directory('${dir.path}/trash');

  Directory _trashDir(String id) {
    if (!isSafeId(id)) throw ArgumentError('id de cuaderno no válido: $id');
    return Directory('${_trashRoot.path}/$id');
  }

  File _trashFile(String id) => File('${_trashDir(id).path}/trash.json');

  /// Saca [nb] del índice y lo manda a la papelera (mismo orden que [deleteNotebook]).
  Future<void> trashNotebook(NotesIndex idx, Notebook nb) async {
    idx.notebooks.remove(nb);
    await saveIndex(idx);
    await moveNotebookToTrash(nb);
  }

  /// Mueve los archivos de [nb] a la papelera. No toca el índice.
  Future<void> moveNotebookToTrash(Notebook nb) async {
    final id = nb.id;
    await _queues[id]?.running?.catchError((_) {});
    while (_metaJobs.isNotEmpty) {
      await Future.wait(_metaJobs.toList()); // que no reescriba notebook.json a mitad del movimiento
    }
    _disk.remove(id);
    _metaDone.remove(id);
    if (nb.sheets.isEmpty) {
      try {
        await _readSheetList(nb);
      } catch (e) {
        Log.w('storage', 'no se pudo leer la lista de hojas de $id para la papelera', e);
      }
    }
    final sheets = nb.totalSheets;
    try {
      final td = _trashDir(id);
      if (await td.exists()) await td.delete(recursive: true);
      await td.create(recursive: true);
      final src = nbDir(id);
      if (await src.exists()) await src.rename('${td.path}/notebook');
      await _writeJson(
        _trashFile(id),
        TrashEntry(
          id: id,
          name: nb.name,
          deletedAt: DateTime.now().millisecondsSinceEpoch,
          sheets: sheets,
          entry: nb.toJson(),
        ).toJson(),
      );
    } catch (e) {
      // no dejar el cuaderno a medias en notebooks/ (la sync lo volvería a ver)
      Log.w('storage', 'no se pudo mandar $id a la papelera, se borra del todo', e);
      await removeNotebookFiles(id);
    }
  }

  Future<List<TrashEntry>> listTrash() async {
    final root = _trashRoot;
    if (!await root.exists()) return [];
    final out = <TrashEntry>[];
    await for (final d in root.list()) {
      if (d is! Directory) continue;
      final id = d.uri.pathSegments.where((s) => s.isNotEmpty).last;
      if (!isSafeId(id)) continue;
      final e = await _readTrashEntry(id);
      if (e != null) out.add(e);
    }
    out.sort((a, b) => b.deletedAt.compareTo(a.deletedAt));
    return out;
  }

  Future<TrashEntry?> _readTrashEntry(String id) async {
    try {
      final e = TrashEntry.fromJson(jsonDecode(await _trashFile(id).readAsString()) as Map);
      if (e.id != id) throw const FormatException('id distinto del de la carpeta');
      return e;
    } catch (e) {
      Log.w('storage', 'trash.json ilegible en la papelera ($id)', e);
      return null;
    }
  }

  /// Vuelve [id] al índice y a `notebooks/<id>/`. Si el índice ya tiene un cuaderno con ese id, solo borra la entrada
  /// de la papelera y devuelve null. No toca `updated`.
  Future<Notebook?> restoreFromTrash(NotesIndex idx, String id) async {
    final e = await _readTrashEntry(id);
    if (e == null) return null;
    if (idx.notebooks.any((n) => n.id == id)) {
      await deleteFromTrash(id);
      return null;
    }
    final nb = Notebook.fromJson(e.entry);
    if (nb.folder != null && !idx.folders.any((f) => f.id == nb.folder)) nb.folder = null;
    final dst = nbDir(id);
    if (await dst.exists()) await dst.delete(recursive: true);
    final src = Directory('${_trashDir(id).path}/notebook');
    if (await src.exists()) {
      await dst.parent.create(recursive: true);
      await src.rename(dst.path);
    }
    await _readSheetList(nb);
    idx.notebooks.add(nb);
    await saveIndex(idx);
    await deleteFromTrash(id);
    return nb;
  }

  Future<void> deleteFromTrash(String id) async {
    final d = _trashDir(id);
    if (await d.exists()) await d.delete(recursive: true);
  }

  Future<void> emptyTrash() async {
    final root = _trashRoot;
    if (await root.exists()) await root.delete(recursive: true);
  }

  /// Borra las entradas vencidas y las carpetas sin `trash.json` legible de más de [kTrashDays] días.
  Future<int> purgeTrash({DateTime? now}) async {
    final t = now ?? DateTime.now();
    final root = _trashRoot;
    if (!await root.exists()) return 0;
    var n = 0;
    await for (final d in root.list()) {
      if (d is! Directory) continue;
      final id = d.uri.pathSegments.where((s) => s.isNotEmpty).last;
      if (!isSafeId(id)) continue;
      try {
        final e = await _readTrashEntry(id);
        final vencida = e != null
            ? e.expired(t)
            : t.difference((await d.stat()).modified) > const Duration(days: kTrashDays);
        if (!vencida) continue;
        await d.delete(recursive: true);
        n++;
      } catch (err) {
        Log.w('storage', 'no se pudo purgar la papelera ($id)', err);
      }
    }
    return n;
  }
}
