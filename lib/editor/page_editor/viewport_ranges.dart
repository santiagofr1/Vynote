part of '../page_editor.dart';

extension ViewportRanges on PageEditorState {
  // ---- lienzo: mallas de las columnas de margen, armadas en los ratos libres ----

  /// Que se vayan armando las mallas de las columnas que están por entrar al rango armado (y después las del rango que
  /// quedaron viejas) antes de que entren: si no, la columna que entra arma las de todos sus trazos en el mismo cuadro. Se
  /// reinicia si cambió el rango, el sentido del scroll o el borde difuminado; si no, no hace nada.
  void _kickWarm() {
    if (!doc.nb.canvas || !mounted) return;
    final key = Object.hash(_colRange, _range, _hDir, meshFeather, doc.sheetCount);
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
    final v = _visibleCols();
    final r = _colRange;
    final order = <int>[
      for (var d = 1; d <= kCanvasColMargin; d++) ...[
        if (_hDir >= 0) r.last + d,
        if (_hDir < 0) r.first - d,
        if (_hDir > 0) r.first - d,
        if (_hDir <= 0) r.last + d,
      ],
      for (var c = r.first; c <= r.last; c++) c,
    ].where((c) => c >= 0 && c < v.n).toList();
    final seen = <Stroke>{};
    final q = <Stroke>[];
    for (final c in order) {
      for (var k = _range.first; k <= _range.last && k < doc.sheetCount; k++) {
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
  ({int first, int last}) get debugColRange => _colRange;

  /// Hojas que se arman: las que se ven más un margen de un alto de visor arriba y abajo.
  ({int first, int last}) _calcRange() {
    final off = scroll.hasClients && scroll.position.hasPixels ? scroll.offset : 0.0;
    // sin scroll todavía (primer cuadro): se mira desde la hoja inicial, que es adonde se va a saltar
    final top = scroll.hasClients && scroll.position.hasPixels
        ? (off - kTopPad) / scale
        : widget.initialSheet * kSheetStep;
    final span = _viewH / scale;
    var first = doc.sheetOfY(top - span), last = doc.sheetOfY(top + 2 * span);
    // al menos una hoja más en el sentido del scroll: hace falta armada para generarle la imagen por adelantado
    if (_scrollDir > 0) {
      last = max(last, min(doc.sheetCount - 1, doc.sheetOfY(top + span) + 1));
    } else if (_scrollDir < 0) {
      first = min(first, max(0, doc.sheetOfY(top) - 1));
    }
    return (first: first, last: last);
  }

  /// La hoja con más área visible en la vista (en un empate, la de arriba): donde entra lo que se importa.
  int get mostVisibleSheet {
    final off = scroll.hasClients && scroll.position.hasPixels
        ? scroll.offset
        : widget.initialSheet * kSheetStep * scale;
    final top = (off - kTopPad) / scale;
    return mostVisibleSheetFor(top, top + _viewH / scale, doc.sheetCount);
  }

  /// Hojas que se ven ahora (índices, de la primera a la última).
  ({int first, int last}) _visibleSheets() {
    final off = scroll.hasClients && scroll.position.hasPixels
        ? scroll.offset
        : widget.initialSheet * kSheetStep * scale;
    final top = (off - kTopPad) / scale;
    return (first: doc.sheetOfY(top), last: doc.sheetOfY(top + _viewH / scale));
  }

  /// Le dice a la caché de imágenes qué hojas se ven y cuáles vienen en la dirección del scroll (la próxima y la
  /// siguiente), para que las vaya generando por adelantado (ver [SheetImageCache.prefetch]). Barato: solo recalcula
  /// si cambió la hoja visible o el sentido.
  void _updatePrefetch() => trace('ON updatePrefetch', _updatePrefetchImpl);

  void _updatePrefetchImpl() {
    if (!scroll.hasClients || !scroll.position.hasPixels) return;
    final off = scroll.offset;
    if ((off - _lastOff).abs() > .5) _scrollDir = off > _lastOff ? 1 : -1;
    _lastOff = off;
    final v = _visibleSheets();
    var key =
        (v.first * 100003 + v.last) * 4 +
        _scrollDir +
        1 +
        doc.sheetCount * 7919 +
        doc.sheets[v.first].id.hashCode +
        doc.sheets[v.last].id.hashCode * 31;
    final cv = doc.nb.canvas;
    final cols = cv ? _visibleCols() : (c0: 0, c1: 0, n: 1);
    if (cv) {
      final hoff = hscroll.hasClients && hscroll.position.hasPixels ? hscroll.offset : 0.0;
      if ((hoff - _lastHOff).abs() > .5) _hDir = hoff > _lastHOff ? 1 : -1;
      _lastHOff = hoff;
      key = Object.hash(key, cols.c0, cols.c1, cols.n, _hDir);
    }
    if (key == _prefKey) return;
    _prefKey = key;
    final plan = SheetImageCache.prefetchPlan(first: v.first, last: v.last, dir: _scrollDir, count: doc.sheetCount);
    final List<String> ids;
    final Set<String> vis;
    final Set<String> protect;
    final behind = _scrollDir == 0 ? -1 : (_scrollDir > 0 ? v.first - 1 : v.last + 1);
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
          if (_hDir >= 0 && cols.c1 + i < cols.n) cols.c1 + i,
          if (_hDir <= 0 && cols.c0 - i >= 0) cols.c0 - i,
        ],
      ];
      final back = _hDir == 0 ? -1 : (_hDir > 0 ? cols.c0 - 1 : cols.c1 + 1);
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
    _imgs.prefetch(ids, dir: _scrollDir);
    _imgs.releaseOutsideWindow(); // las imágenes de las hojas que quedaron lejos se sueltan (ver SheetImageCache)
    // visibles: las que no se habían dibujado (o tenían franjas a medias sin repintar) pasan a mostrarse; sus franjas
    // que están en pantalla se generan primero
    final top = (off - kTopPad) / scale, bottom = top + _viewH / scale;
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

  /// Lienzo: columnas (de ancho [kCanvasTileW]) que se ven según el scroll horizontal, y cuántas hay.
  ({int c0, int c1, int n}) _visibleCols() {
    final n = max(1, (doc.width / kCanvasTileW).ceil());
    final has = hscroll.hasClients && hscroll.position.hasPixels;
    final left = ((has ? hscroll.offset : 0.0) - layout.sheetLeft) / scale;
    final w = hscroll.hasClients ? hscroll.position.viewportDimension : _viewW;
    final c0 = (left / kCanvasTileW).floor().clamp(0, n - 1);
    final c1 = ((left + w / scale) / kCanvasTileW).floor().clamp(c0, n - 1);
    return (c0: c0, c1: c1, n: n);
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
    final v = _visibleSheets();
    final cols = doc.nb.canvas ? _visibleCols() : (c0: 0, c1: 0, n: 1);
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

  /// Zona de la página que se ve (más un margen), para no pintar de más en la capa en vivo.
  Rect _visiblePage() {
    final off = scroll.hasClients && scroll.position.hasPixels ? scroll.offset : 0.0;
    final top = (off - kTopPad) / scale, span = _viewH / scale;
    return Rect.fromLTRB(-1e6, top - span, 1e6, top + 2 * span);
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
    if (_calcColRange() == _colRange) {
      _kickWarm();
      return;
    }
    void rebuild() {
      if (mounted && _calcColRange() != _colRange) _set(() {});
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
    if (_calcRange() == _range) return;
    _scheduleUnload();
    void rebuild() {
      if (!mounted || _calcRange() == _range) return;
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
