part of 'page_editor.dart';

extension SheetLoading on PageEditorState {
  // ---------------- carga perezosa de hojas ----------------
  /// Pide cargar las hojas del rango armado más [kLoadMargin] de cada lado (en el próximo cuadro).
  void _requestSync() {
    if (_syncPending || !mounted) return;
    if (_syncedRange == vp.range && _syncedCount == doc.sheetCount && !doc.hasMisplaced) return;
    _syncPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncPending = false;
      if (mounted) _syncLoaded();
    });
  }

  void _syncLoaded() => trace('ON syncLoaded', _syncLoadedImpl);

  void _syncLoadedImpl() {
    _syncedRange = vp.range;
    _syncedCount = doc.sheetCount;
    final n = doc.sheetCount;
    final from = max(0, vp.range.first - kLoadMargin), to = min(n - 1, vp.range.last + kLoadMargin);
    // las del rango se piden de a una (la visible no espera a las del margen); las del margen, juntas
    final inRange = <String>[], margin = <String>[...doc.misplacedSheets];
    for (var k = from; k <= to; k++) {
      if (doc.isLoadedAt(k)) continue;
      (k >= vp.range.first && k <= vp.range.last ? inRange : margin).add(doc.sheets[k].id);
    }
    for (final batch in [
      for (final id in inRange) [id],
      margin,
    ]) {
      final ids = [
        for (final id in batch)
          if (!_loading.contains(id) && !doc.isLoaded(id)) id,
      ];
      if (ids.isEmpty) continue;
      _loading.addAll(ids);
      widget.store
          .loadSheets(doc, ids)
          .then(
            (_) {},
            onError: (Object e) {
              Log.w('editor', 'no se pudieron cargar las hojas $ids', e);
              _retryTimer ??= Timer(const Duration(seconds: 2), () {
                _retryTimer = null;
                _syncedRange = null;
                _requestSync();
              });
            },
          )
          .whenComplete(() {
            _loading.removeAll(ids);
            if (mounted) _scheduleUnload();
          });
    }
    _scheduleUnload();
  }

  /// Hojas cargadas lejos del rango armado (más de [kKeepMargin] hojas).
  List<String> _farLoaded() => [
    for (var k = 0; k < doc.sheetCount; k++)
      if (doc.isLoadedAt(k) && (k < vp.range.first - kKeepMargin || k > vp.range.last + kKeepMargin)) doc.sheets[k].id,
  ];

  /// Un rato después de scrollear (y de que se guarde), suelta las hojas lejanas. Se reintenta unas veces si no se pudo.
  void _scheduleUnload({int tries = 0}) {
    _unloadTimer?.cancel();
    if (!mounted || tries > 20 || _farLoaded().isEmpty) return;
    _unloadTimer = Timer(Duration(milliseconds: tries == 0 ? 1200 : 2500), () => _unloadFar(tries));
  }

  Future<void> _unloadFar(int tries) async {
    if (!mounted) return;
    if (_selectingAll) return _scheduleUnload(tries: tries + 1);
    final far = trace('ON farLoaded', _farLoaded);
    if (far.isEmpty) return;
    _trimHistory(far);
    final r = await widget.store.unloadSheets(doc, far, canUnload: (id) => mounted && !_pinnedSheets().contains(id));
    if (!mounted) return;
    if (r.healed.isNotEmpty) _changed(); // lo que no coincidía con el disco: que se guarde
    if (r.unloaded.length < far.length) _scheduleUnload(tries: tries + 1); // algo no se pudo (sucia, guardando...)
  }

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
      _selectingAll;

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
    _syncedRange = null;
    _requestSync();
    _scheduleUnload();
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
    if (_selectingAll) out.addAll(doc.loadedSheets);
    return out;
  }

  /// Corre [then] cuando las hojas [ids] estén cargadas (las pide si hace falta).
  void _whenLoaded(Iterable<String> ids, VoidCallback then) {
    final need = [
      for (final id in ids.toSet())
        if (!doc.isLoaded(id)) id,
    ];
    if (need.isEmpty) {
      then();
      return;
    }
    widget.store.loadSheets(doc, need).then((_) {
      if (mounted && need.every(doc.isLoaded)) then();
    }, onError: (Object e) => Log.w('editor', 'no se pudieron cargar $need', e));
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
