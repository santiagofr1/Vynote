part of 'page_editor.dart';

extension SheetLoading on PageEditorState {
  // ---------------- carga perezosa de hojas ----------------
  /// Poda del historial (ver [History.trim]): las hojas lejanas fijadas solo por el historial no pasan de
  /// [kHistoryMaxFarSheets]. No se muestra nada al usuario.
  void _trimHistory(List<String> far) {
    final v = vp.visibleSheets();
    final visible = {for (var k = v.first; k <= v.last; k++) doc.sheets[k].id};
    final exempt = _pinnedSheets(withHistory: false);
    if (history.trim(doc, far: far.toSet(), exempt: exempt, visible: visible) && mounted) _set(() {});
  }

  /// Las hojas que no se pueden soltar ahora (selección, foco, trazo en curso, audio, historial...). Lo usa la sincronización
  /// en vivo para saber si puede reemplazar una hoja.
  Set<String> pinnedSheets() => _pinnedSheets();

  /// Algo se está haciendo a mano (trazo, borrador, forma, selección o campo de texto con foco): no es momento de mover hojas
  /// de lugar desde afuera (la sincronización en vivo lo deja para después).
  bool get busyEditing =>
      pointer != null ||
      live != null ||
      _draft != null ||
      _shape != null ||
      _shapeDrag != null ||
      _shapeEdit != null ||
      _cover != null ||
      erased != null ||
      touch.pinching ||
      !sel.isEmpty ||
      sel.moving ||
      texts.focused != null ||
      _stickyFocus.isNotEmpty ||
      loader.selectingAll;

  /// Vacía deshacer / rehacer (las acciones guardan índices de hoja: si las hojas cambiaron de lugar ya no valen).
  void clearHistory() {
    history.clear();
    if (mounted) _set(() {});
  }

  /// Las hojas cambiaron de cantidad u orden desde afuera sin que sea una edición del usuario (la sincronización en vivo
  /// aplicó lo de otro dispositivo): se rearma todo, pero NO se marca nada para guardar (ya está en disco).
  void liveStructureChanged() {
    texts.attach(doc);
    _convertAll();
    _set(() {});
    _touchAll();
    liveTick.value++;
    _updateVisibleSheet();
    loader.invalidate();
    loader.request();
    loader.scheduleUnload();
  }

  /// Hojas que NO se pueden descargar: con selección (o arrastre), texto o nota con foco, trazo o borrador en curso,
  /// audios, elementos caídos en una hoja sin cargar, y las que tocan las acciones del historial (deshacer / rehacer
  /// las necesitan en memoria). Las hojas con cambios sin guardar las protege la `Storage`.
  Set<String> _pinnedSheets({bool withHistory = true}) {
    final out = <String>{...doc.misplacedSheets};
    void byId(String id) {
      final s = doc.sheetIdOfElementId(id);
      if (s != null) out.add(s);
    }

    sel.allIds.forEach(byId);
    final f = texts.focused;
    if (f != null) byId(f.block.id);
    _stickyFocus.forEach(byId);
    for (final s in [?live, ?_cover, ...?erased]) {
      out.addAll(doc.sheetIdsOfRect(s.bounds));
    }
    for (final it in doc.items.values) {
      if (it.type == 'audio') byId(it.id);
    }
    if (withHistory) out.addAll(history.sheetIds(doc));
    if (loader.selectingAll) out.addAll(doc.loadedSheets);
    return out;
  }

  bool _loadedAt(double y) => doc.isLoadedAt(doc.sheetOfY(y));

  void _changed() {
    if (syncHeadings(doc)) {
      _outline = null;
      widget.onHeadingsChanged?.call();
    }
    widget.onChanged();
  }

  void _saveSoon(String id, Duration delay) {
    _saveTimers[id]?.cancel();
    _saveTimers[id] = Timer(delay, _changed);
  }

  Offset _toPage(Offset local) => local / scale;

  /// Agrega hojas si [y] quedó cerca del final del cuaderno.
  /// En un lienzo, [right] (borde derecho de lo nuevo) también hace crecer el ancho (ver [grownCanvasW]); se guarda
  /// con el índice, que `_changed` ya manda a guardar.
  void _growIfNeeded(double y, {double? right}) {
    final nb = doc.nb;
    final w = right != null && nb.canvas ? grownCanvasW(nb.canvasW, right) : nb.canvasW;
    if (y > doc.h - 250 || w != nb.canvasW) {
      _set(() {
        doc.growFor(y);
        nb.canvasW = w;
      });
    }
  }
}
