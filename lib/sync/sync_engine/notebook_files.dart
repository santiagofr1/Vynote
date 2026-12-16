part of '../sync_engine.dart';

/// Sincronización de notebook.json / index.json y de los borrados pendientes.
extension NotebookFilesSync on SyncEngine {
  // ---------- notebook.json e index.json ----------
  Future<void> _json(
    String p,
    String Function(String base, String local, String remote) merge,
    bool Function(Map) valid,
  ) async {
    final isIndex = p == 'index.json';
    final nb = notebookIdOf(p);
    final l = await _stat(p), L = l?.md5, R = _st.remote[p], B = _st.base[p]?.md5;
    Future<(Uint8List, String)> remoteText() async {
      final b = await _download(p);
      final t = utf8.decode(b);
      Map? j;
      try {
        j = jsonDecode(t) as Map;
      } catch (_) {
        // se valida justo abajo: si no es un mapa, falla con RemoteException
      }
      if (j == null || !valid(j)) throw const RemoteException('archivo de la nube inválido');
      return (b, t);
    }

    Future<void> up() async {
      final (t, h, st) = await _readStableText(p);
      await _upload(p, Uint8List.fromList(utf8.encode(t)));
      await _markBase(p, h, text: t, stat: st);
    }

    Future<void> down(String? expect) async {
      final (b, t) = await remoteText();
      final st = await _writeLocal(p, b, expect);
      await _markBase(p, _md5(b), text: t, stat: st);
    }

    if (_upOnly && !_upOnlyOk(L, R, B)) {
      final lv = !isIndex && nb != null ? live?.call(nb) : null;
      if (lv != null && L != null && R != null && B != null) {
        if (L == B) {
          // cambió solo la nube: se aplica en vivo si el editor lo acepta
          final (b, t) = await remoteText();
          if (await lv.applyNotebookJson(t, L)) {
            await _markBase(p, _md5(b), text: t);
            _active.add(nb!);
            _rep.liveApplied++;
            _rep.localChanged = true;
            return;
          }
        } else if (R != B) {
          // cambiaron los dos lados: la fusión de siempre, aplicada en vivo y subida
          final (_, rt) = await remoteText();
          final (lt, lh, _) = await _readStableText(p);
          final merged = merge(_st.baseText[p] ?? '{}', lt, rt);
          final mb = Uint8List.fromList(utf8.encode(merged)), mh = _md5(mb);
          if (await lv.applyNotebookJson(merged, lh)) {
            if (mh != R) await _upload(p, mb);
            await _markBase(p, mh, text: merged);
            _active.add(nb!);
            _rep.liveApplied++;
            _rep.localChanged = true;
            return;
          }
        }
      }
      _rep.skipped++;
      if (isIndex) return;
      return _wait(p);
    }
    if (L == null && R == null) return _unBase(p);
    if (L == R) {
      final (t, h, st) = await _readStableText(p);
      if (h != L) throw const _Skip(); // cambió entre medio: queda para la próxima pasada
      return _markBase(p, h, text: t, stat: st);
    }
    if (L != null && R == null) {
      if (B == null || isIndex || L != B || _active.contains(nb)) {
        if (nb != null && B != null) _kept.add(nb);
        return up(); // nuevo, o editado mientras se borraba en la nube: se vuelve a subir
      }
      _deferred.add((p, true));
      return;
    }
    if (L == null && R != null) {
      if (B == null || R != B || isIndex || _active.contains(nb)) {
        if (nb != null && B != null) _kept.add(nb);
        return down(null);
      }
      _deferred.add((p, false));
      return;
    }
    if (B == null || (L != B && R != B)) {
      final (rb, rt) = await remoteText();
      final (lt, lh, lst) = await _readStableText(p);
      final merged = merge(_st.baseText[p] ?? '{}', lt, rt);
      final mb = Uint8List.fromList(utf8.encode(merged));
      final mh = _md5(mb);
      var st = lst;
      if (mh != lh) st = await _writeLocal(p, mb, lh);
      if (mh != R) {
        await _upload(p, mb);
      }
      return _markBase(p, mh, text: merged, stat: st);
    }
    if (L == B) return down(L);
    return up();
  }

  // ---------- borrados ----------
  /// [p] es el archivo de una hoja que el notebook.json local nombra (en cualquier sección).
  Future<bool> _stillListed(String p) async {
    if (syncKind(p) != SyncKind.sheet) return false;
    final nb = notebookIdOf(p)!, sid = sheetIdOf(p);
    try {
      final f = store.syncFile(notebookJsonPath(nb));
      if (!await f.exists()) return false;
      final sheets = (jsonDecode(await f.readAsString()) as Map)['sheets'];
      return sheets is List && sheets.any((e) => e is Map && e['id'] == sid);
    } catch (e) {
      Log.w('sync', 'no se pudo leer el notebook.json de $nb', e);
      return true; // en la duda no se borra nada
    }
  }

  Future<void> _runDeferred() async {
    final touched = <String>{};
    for (final (p, local) in _deferred) {
      try {
        final openNb = notebookIdOf(p) != null && openNotebooks().contains(notebookIdOf(p));
        // (con el cuaderno abierto, lo que borró la nube lo resuelve el editor más abajo: ahí no se mira)
        // un cuaderno entero que se borra (su notebook.json se va en esta misma pasada) no es una pérdida
        final wholeNb = notebookIdOf(p) != null && _deferred.contains((notebookJsonPath(notebookIdOf(p)!), local));
        if (!(local && openNb) && !wholeNb && await _stillListed(p)) {
          // Falta de un lado una hoja que el notebook.json de acá (ya fusionado con el de la nube en esta pasada) sigue
          // nombrando: no es un borrado, es un archivo que se perdió. Borrarlo del otro lado dejaba la hoja en blanco en
          // todos los dispositivos (12/12 y 16/12). Se vuelve a copiar desde el lado que la tiene.
          Log.w('sync', 'falta $p pero el cuaderno la sigue teniendo: se recupera en vez de borrarla');
          if (local) {
            await _uploadFile(p); // la nube la perdió: se vuelve a subir
          } else if (openNb) {
            _wait(p); // se baja al cerrarlo
          } else {
            try {
              await _takeRemote(p, null); // se perdió acá: se vuelve a bajar
            } on _Skip {
              _rep.skipped++; // se abrió o apareció mientras tanto: queda para la próxima pasada
            }
          }
          await _st.save(store);
          continue;
        }
        if (local) {
          final nb = notebookIdOf(p);
          if (nb != null && openNotebooks().contains(nb)) {
            // Cuaderno abierto: solo el archivo de una hoja que el cuaderno ya no tiene, y a través del editor
            final lv = syncKind(p) == SyncKind.sheet ? live?.call(nb) : null;
            final sid = sheetIdOf(p), base = _st.base[p]?.md5;
            if (lv != null && base != null && !lv.sheetIds.contains(sid) && await lv.deleteSheetFile(sid, base)) {
              _rep.deletedLocal++;
              _rep.localChanged = true;
              _unBase(p);
              await _st.save(store);
            } else {
              _wait(p); // la sigue usando el cuaderno (o se abrió mientras tanto)
            }
            continue;
          }
          if ((await _stat(p))?.md5 != _st.base[p]?.md5) continue; // lo tocaron mientras tanto
          await store.deleteSyncFile(p);
          _rep.deletedLocal++;
          _rep.localChanged = true;
          if (nb != null) touched.add(nb);
        } else {
          await remote.delete(p);
          _st.remote.remove(p);
          _rep.deletedRemote++;
        }
        _unBase(p);
        await _st.save(store);
      } on RemoteOfflineException {
        rethrow;
      } on RemoteAuthException {
        rethrow;
      } catch (e) {
        _rep.errors.add('$p: $e');
        if (e is RemoteConflictException) {
          _st.token = null; // lo que sabemos de la nube está desfasado: la próxima pasada lista todo
          await _st.save(store);
        }
      }
    }
    for (final nb in touched) {
      await store.pruneEmptyNotebookDir(nb);
    }
  }
}
