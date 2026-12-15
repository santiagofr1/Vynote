part of 'page_editor.dart';

extension ViewportRanges on PageEditorState {
  // ---- lienzo: mallas de las columnas de margen, armadas en los ratos libres ----

  /// Que se vayan armando las mallas de las columnas que están por entrar al rango armado (y después las del rango que
  /// quedaron viejas) antes de que entren: si no, la columna que entra arma las de todos sus trazos en el mismo cuadro. Se
  /// reinicia si cambió el rango, el sentido del scroll o el borde difuminado; si no, no hace nada.
  void _kickWarm() {
    if (!doc.nb.canvas || !mounted) return;
    final key = Object.hash(vp.colRange, vp.range, vp.hDir, meshFeather, doc.sheetCount);
    if (key != _warmKey) {
      _warmKey = key;
      _warmQueue = null;
      _warmAt = 0;
    } else if (_warmQueue != null && _warmAt >= _warmQueue!.length) {
      return; // ya está todo
    }
    _warmTimer ??= Timer(kFrame, _warmStep);
  }

  /// Cola de trazos a calentar: primero las columnas justo afuera del rango armado (la que entra se pinta entera en el
  /// cuadro en que se arma, y ahí arma todas sus mallas), las del lado al que se scrollea primero; después las del rango.
  List<Stroke> _buildWarmQueue() {
    final v = vp.visibleCols();
    final r = vp.colRange;
    final order = <int>[
      for (var d = 1; d <= kCanvasColMargin; d++) ...[
        if (vp.hDir >= 0) r.last + d,
        if (vp.hDir < 0) r.first - d,
        if (vp.hDir > 0) r.first - d,
        if (vp.hDir <= 0) r.last + d,
      ],
      for (var c = r.first; c <= r.last; c++) c,
    ].where((c) => c >= 0 && c < v.n).toList();
    final seen = <Stroke>{};
    final q = <Stroke>[];
    for (final c in order) {
      for (var k = vp.range.first; k <= vp.range.last && k < doc.sheetCount; k++) {
        for (final runs in (_sheetTiles[doc.sheets[k].id] ?? const <int, Map<int, List<Stroke>>>{}).values) {
          for (final s in runs[c] ?? const <Stroke>[]) {
            if (seen.add(s)) q.add(s);
          }
        }
      }
    }
    return q;
  }

  void _warmStep() {
    _warmTimer = null;
    if (!mounted || !doc.nb.canvas) return;
    if (_imgs.busy?.call() ?? false) {
      _warmTimer = Timer(const Duration(milliseconds: 200), _warmStep); // con el lápiz o el pellizco no se arma nada
      return;
    }
    final q = _warmQueue ??= _buildWarmQueue();
    final sw = Stopwatch()..start();
    while (_warmAt < q.length && sw.elapsedMicroseconds < kWarmBudgetUs) {
      final s = q[_warmAt++];
      if (identical(doc.strokes[s.id], s) && (s.mesh == null || s.mesh!.feather != meshFeather)) s.ensureMesh();
    }
    if (_warmAt < q.length) _warmTimer = Timer(kFrame, _warmStep);
  }

  /// Para los tests: cuántos trazos de la cola de calentamiento faltan.
  @visibleForTesting
  int get debugWarmPending => _warmQueue == null ? -1 : _warmQueue!.length - _warmAt;

  /// Para los tests: columnas armadas del lienzo.
  @visibleForTesting
  ({int first, int last}) get debugColRange => vp.colRange;

  /// Le dice a la caché de imágenes qué hojas se ven y cuáles vienen en la dirección del scroll (la próxima y la
  /// siguiente), para que las vaya generando por adelantado (ver [SheetImageCache.prefetch]). Barato: solo recalcula
  /// si cambió la hoja visible o el sentido.
  void _updatePrefetch() => trace('ON updatePrefetch', _updatePrefetchImpl);

  void _updatePrefetchImpl() {
    if (!vp.scroll.hasClients || !vp.scroll.position.hasPixels) return;
    vp.trackDirections();
    final off = vp.scroll.offset;
    final v = vp.visibleSheets();
    var key =
        (v.first * 100003 + v.last) * 4 +
        vp.scrollDir +
        1 +
        doc.sheetCount * 7919 +
        doc.sheets[v.first].id.hashCode +
        doc.sheets[v.last].id.hashCode * 31;
    final cv = doc.nb.canvas;
    final cols = cv ? vp.visibleCols() : (c0: 0, c1: 0, n: 1);
    if (cv) {
      key = Object.hash(key, cols.c0, cols.c1, cols.n, vp.hDir);
    }
    if (key == _prefKey) return;
    _prefKey = key;
    final plan = SheetImageCache.prefetchPlan(first: v.first, last: v.last, dir: vp.scrollDir, count: doc.sheetCount);
    final List<String> ids;
    final Set<String> vis;
    final Set<String> protect;
    final behind = vp.scrollDir == 0 ? -1 : (vp.scrollDir > 0 ? v.first - 1 : v.last + 1);
    if (!cv) {
      ids = [for (final k in plan) doc.sheets[k].id];
      vis = {for (var k = v.first; k <= v.last; k++) doc.sheets[k].id};
      // protegidas: el plan y una hoja detrás (la que se acaba de pasar: si se vuelve, está lista)
      protect = {...ids, if (behind >= 0 && behind < doc.sheetCount) doc.sheets[behind].id};
    } else {
      // lienzo: la unidad es la columna de una hoja. Visibles: columnas en pantalla de las hojas visibles. Por
      // adelantado: esas columnas en las hojas del plan vertical y las 2 siguientes en el sentido horizontal
      // (ambos lados si está quieto) en las hojas visibles. Protegida además una columna detrás.
      final cs = [for (var c = cols.c0; c <= cols.c1; c++) c];
      final ahead = <int>[
        for (var i = 1; i <= 2; i++) ...[
          if (vp.hDir >= 0 && cols.c1 + i < cols.n) cols.c1 + i,
          if (vp.hDir <= 0 && cols.c0 - i >= 0) cols.c0 - i,
        ],
      ];
      final back = vp.hDir == 0 ? -1 : (vp.hDir > 0 ? cols.c0 - 1 : cols.c1 + 1);
      vis = {
        for (var k = v.first; k <= v.last; k++)
          for (final c in cs) tileId(doc.sheets[k].id, c),
      };
      ids = [
        for (final k in plan)
          for (final c in cs) tileId(doc.sheets[k].id, c),
        for (var k = v.first; k <= v.last; k++)
          for (final c in ahead) tileId(doc.sheets[k].id, c),
      ];
      protect = {
        ...ids,
        if (back >= 0 && back < cols.n)
          for (var k = v.first; k <= v.last; k++) tileId(doc.sheets[k].id, back),
        if (behind >= 0 && behind < doc.sheetCount)
          for (final c in cs) tileId(doc.sheets[behind].id, c),
      };
    }
    _imgs.protectedSheets = protect;
    _imgs.prefetch(ids, dir: vp.scrollDir);
    _imgs.releaseOutsideWindow(); // las imágenes de las hojas que quedaron lejos se sueltan (ver SheetImageCache)
    // visibles: las que no se habían dibujado (o tenían franjas a medias sin repintar) pasan a mostrarse; sus franjas
    // que están en pantalla se generan primero
    final top = (off - kTopPad) / scale, bottom = top + vp.viewH / scale;
    final fr = <String, (double, double)>{};
    for (var k = v.first; k <= v.last; k++) {
      final f = (
        ((top - k * kSheetStep) / kSheetH).clamp(0.0, 1.0),
        ((bottom - k * kSheetStep) / kSheetH).clamp(0.0, 1.0),
      );
      if (!cv) {
        fr[doc.sheets[k].id] = f;
      } else {
        for (var c = cols.c0; c <= cols.c1; c++) {
          fr[tileId(doc.sheets[k].id, c)] = f;
        }
      }
    }
    _imgs.setVisible(vis, fractions: fr);
  }

  /// Un rato sin scroll: lo que falte de las hojas visibles se genera ya (sin presupuesto por cuadro).
  void _markStill() {
    _stillTimer = null;
    _imgs.still = true;
    _imgs.kick();
  }

  /// Para el benchmark: cómo se están dibujando las hojas que se ven ahora (hay alguna con trazos vectoriales de una
  /// tanda que valía una imagen) y el contador de actividad de generación de imágenes.
  @visibleForTesting
  ({bool vector, int activity, int jobs}) get imageFrameState {
    final v = vp.visibleSheets();
    final cols = doc.nb.canvas ? vp.visibleCols() : (c0: 0, c1: 0, n: 1);
    var vec = false;
    for (var k = v.first; k <= v.last; k++) {
      final ids = doc.nb.canvas
          ? [for (var c = cols.c0; c <= cols.c1; c++) tileId(doc.sheets[k].id, c)]
          : [doc.sheets[k].id];
      for (final id in ids) {
        for (final e in _imgs.entriesOf(id)) {
          if (!e.cacheable) continue;
          if (e.mode == InkPaintMode.vector) vec = true;
        }
      }
    }
    return (vector: vec, activity: _imgs.activity, jobs: _imgs.jobsStarted);
  }

  /// Al scrollear solo se rearma el cuaderno si cambió el rango de hojas armadas.
  void _onScroll() => trace('ON onScroll', _onScrollImpl);

  /// Lienzo: al scrollear en horizontal cambian las columnas visibles (y las que se generan por adelantado).
  void _onHScroll() {
    if (!doc.nb.canvas) return;
    _imgs.still = false;
    _stillTimer?.cancel();
    _stillTimer = Timer(kScrollIdle, _markStill);
    _updatePrefetch();
    if (vp.calcColRange() == vp.colRange) {
      _kickWarm();
      return;
    }
    void rebuild() {
      if (mounted && vp.calcColRange() != vp.colRange) _set(() {});
    }

    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) => rebuild()); // en pleno armado no se puede
    } else {
      rebuild();
    }
  }

  void _onScrollImpl() {
    _imgs.still = false;
    _stillTimer?.cancel();
    _stillTimer = Timer(kScrollIdle, _markStill);
    _scheduleVisibleSheet();
    _updatePrefetch();
    if (vp.calcRange() == vp.range) return;
    loader.scheduleUnload();
    void rebuild() {
      if (!mounted || vp.calcRange() == vp.range) return;
      trace('ON rebuild-por-rango', () {
        _set(() {});
        if (sel.moving) liveTick.value++; // la capa en vivo dibuja solo lo visible
      });
    }

    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) => rebuild()); // en pleno armado no se puede
    } else {
      rebuild();
    }
  }

  void _rebuild() {
    if (mounted) _set(() {});
  }
}
