part of 'page_editor.dart';

extension InkLayers on PageEditorState {
  /// De abajo hacia arriba: papel, y después todo en el orden de dibujo (un solo orden para trazos,
  /// textos y elementos), y arriba la capa en vivo.
  ///
  /// Rendimiento: la tinta no se dibuja trazo por trazo en widgets, y solo se arma lo que se ve.
  /// - Solo hay widgets de las hojas del rango [_range] (las visibles más un margen). Además quedan armados,
  ///   aunque estén lejos, los textos y notas con foco, lo seleccionado, los audios y lo de una hoja de arriba
  ///   que se pasa a las armadas ("extras", al final del orden).
  /// - Cada hoja tiene sus propias tandas ([ZRun]) y cada tanda de tinta es una capa con caché ([RepaintBoundary])
  ///   del tamaño de UNA hoja, recortada a ella. Un trazo que cruza de una hoja a otra está en las tandas de las dos.
  ///   Una hoja normal tiene una sola tanda; cada imagen, nota o texto "en el medio" de su tinta suma una capa.
  /// - Cada hoja repinta con su propia versión ([_verOf]): borrar o dibujar en una no toca las otras.
  /// Los widgets llevan clave para conservar su estado (campos de texto, audio) al reordenarse o pasar de hoja.
  Widget _layers(bool textMode) => trace('ON layers', () => _layersImpl(textMode));

  Widget _layersImpl(bool textMode) {
    final first = vp.range.first, last = vp.range.last;
    final rangeTop = first * kSheetStep;
    final fixed = <String>{...sel.texts, ...sel.items, ..._stickyFocus};
    final focusedText = texts.focused?.block.id;
    if (focusedText != null) fixed.add(focusedText);
    trace('ON fillRuns', () => _fillRuns(first, last));
    _updatePrefetch();
    // lo que está armado fuera de las hojas del rango (textos / notas con foco, lo seleccionado, audios, desbordes de arriba)
    final extras = <Layered>[];
    for (final it in doc.items.values) {
      final k = doc.sheetOfY(it.y);
      if (k >= first && k <= last) continue;
      if (fixed.contains(it.id) || it.type == 'audio' || (k < first && it.y + it.h > rangeTop)) extras.add(it);
    }
    for (final t in doc.texts.values) {
      final k = doc.sheetOfY(t.y);
      if (k >= first && k <= last) continue;
      if (fixed.contains(t.id) || (k < first && t.y + _textExtent(t) > rangeTop)) extras.add(t);
    }
    return MouseRegion(
      // con la goma el círculo de la goma hace de cursor
      cursor: ts.tool == Tool.eraser ? SystemMouseCursors.none : MouseCursor.defer,
      onExit: (_) {
        if (_placeHover != null) _set(() => _placeHover = null);
        if (_eraserHover != null) {
          _eraserHover = null;
          liveTick.value++;
        }
      },
      child: Listener(
      onPointerHover: (e) {
        _hover = _toPage(e.localPosition);
        if (_placing != null && e.kind == PointerDeviceKind.mouse) _set(() => _placeHover = _hover);
        if (ts.tool == Tool.eraser && e.kind == PointerDeviceKind.mouse) {
          _eraserHover = _hover;
          liveTick.value++;
        }
        if (ts.tool == Tool.laser && (isStylus(e) || e.kind == PointerDeviceKind.mouse)) {
          final moved = laser.dot == null || (laser.dot! - _hover!).distance > .5; // evita repintar por ruido
          laser.hover(_hover!, _laserTime);
          _laserKick();
          if (moved) laserTick.value++;
        }
      },
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: _up,
      onPointerCancel: _up,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: textMode ? _tapPage : null,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              // en PC el papel va alineado a los píxeles: si no, las rayas a medio píxel se pierden (#66)
              child: PixelSnap(
                enabled: desktopUi,
                repaint: desktopUi ? Listenable.merge([vp.scroll, vp.hscroll]) : null,
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: doc.nb.canvas
                        ? CanvasPainter(doc.sheets.isEmpty ? '#fffefb' : doc.sheets.first.paper, doc.h, doc.width, scale)
                        : SheetPainter(
                            doc.sheets,
                            scale,
                            first,
                            last,
                            dpr: vp.dpr,
                            ruleColor: desktopUi ? kDeskRuleColor : null,
                          ),
                  ),
                ),
              ),
            ),
            // fondos de imagen: la imagen que no está todavía (sin sincronizar) no muestra nada
            for (var k = first; k <= last; k++)
              if (!doc.nb.canvas && doc.sheets[k].bg == 'image' && doc.sheets[k].image != null)
                Positioned(
                  key: ValueKey('bgImage-${doc.sheets[k].id}'),
                  left: 0,
                  top: k * kSheetStep * scale,
                  width: kW * scale,
                  height: kSheetH * scale,
                  child: IgnorePointer(
                    child: Image.file(
                      widget.store.media(doc.sheets[k].image!),
                      fit: BoxFit.contain,
                      cacheWidth: 1600,
                      gaplessPlayback: true,
                      filterQuality: FilterQuality.medium,
                      errorBuilder: (_, _, _) => const SizedBox(),
                    ),
                  ),
                ),
            for (var k = first; k <= last; k++) ...[
              if (!doc.isLoadedAt(k)) _loadingMark(k),
              for (final (i, run) in _sheetRuns[doc.sheets[k].id]!.indexed) ..._runWidgets(run, i, textMode, k),
            ],
            for (final (i, run) in splitHighlighters(zRuns(sortByZ(extras))).indexed) _run(run, i, textMode, -1),
            if (_placing case final it? when _placeHover != null) _placeGhost(it, _placeHover!),
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    // método y no closure: tiene que leer el trazo en curso al pintar, no al armar
                    painter: LivePainter(_paintLive, scale, liveTick),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: LaserPainter(laser, () => _laserTime, scale, parseColor(ts.laser.color), laserTick),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }

  /// La nota que se está poniendo (#68), a medio ver y centrada en el mouse [at].
  Widget _placeGhost(Item it, Offset at) => Positioned(
    key: const ValueKey('sticky-ghost'),
    left: (at.dx - it.w / 2) * scale,
    top: (at.dy - it.h / 2) * scale,
    width: it.w * scale,
    height: it.h * scale,
    child: IgnorePointer(
      child: Opacity(
        opacity: .55,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: parseColor(it.color),
            borderRadius: BorderRadius.circular(10 * scale),
            boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 8, offset: Offset(0, 3))],
          ),
        ),
      ),
    ),
  );

  /// Rehace las tandas ([ZRun]) de las hojas [first]..[last] que no están en [_sheetRuns] (cambiaron o recién se arman).
  /// Una sola pasada por los trazos para todas las que faltan, sin ordenar todo el cuaderno: solo se ordena lo de cada hoja.
  /// Las hojas que siguen igual no cuestan nada (la lista y sus tandas se reusan, y con eso el painter no repinta).
  void _fillRuns(int first, int last) {
    if (_runsCount != doc.sheetCount) {
      _sheetRuns.clear(); // se agregaron o sacaron hojas
      _sheetTiles.clear();
      _runsCount = doc.sheetCount;
    }
    final missing = [
      for (var k = first; k <= last; k++)
        if (!_sheetRuns.containsKey(doc.sheets[k].id)) k,
    ];
    if (missing.isEmpty) return;
    final lo = missing.first, hi = missing.last;
    final buckets = {for (final k in missing) k: <Layered>[]};
    for (final s in doc.strokes.values) {
      final b = s.bounds;
      for (var k = max(lo, doc.sheetOfY(b.top)); k <= min(hi, doc.sheetOfY(b.bottom)); k++) {
        if (b.overlaps(doc.bandRect(k))) buckets[k]?.add(s);
      }
    }
    for (final it in doc.items.values) {
      buckets[doc.sheetOfY(it.y)]?.add(it);
    }
    for (final t in doc.texts.values) {
      buckets[doc.sheetOfY(t.y)]?.add(t);
    }
    buckets.forEach((k, els) => _sheetRuns[doc.sheets[k].id] = splitHighlighters(zRuns(sortByZ(els))));
  }

  /// Aviso (sin animación) en una hoja visible que todavía no se leyó de disco: se ve el papel y nada más.
  Widget _loadingMark(int k) => Positioned(
    key: ValueKey('loading-${doc.sheets[k].id}'),
    left: 0,
    top: k * kSheetStep * scale,
    width: doc.width * scale,
    height: 120 * scale,
    child: IgnorePointer(
      child: Center(
        child: Text(
          context.l10n.editorLoadingSheet(k + 1),
          style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: .55), fontSize: 14),
        ),
      ),
    ),
  );

  /// Alto de más para un texto (unidades), sin medirlo: sirve para saber si un texto de una hoja de arriba
  /// llega hasta las hojas armadas. Pasarse solo arma un texto de más.
  double _textExtent(TextBlock t) {
    var lines = 0.0;
    for (final p in t.body.paras) {
      lines += max(1, (p.length * 26 / max(1.0, t.w)).ceil());
    }
    return (lines + 1) * doc.lineAt(t.y) * 1.8;
  }

  /// Los widgets de una tanda: uno solo, salvo la tinta de un lienzo, que va partida en columnas (ver [_inkTile]).
  List<Widget> _runWidgets(ZRun run, int i, bool textMode, int sheet) {
    final strokes = run.strokes;
    if (strokes == null || !doc.nb.canvas) return [_run(run, i, textMode, sheet)];
    final id = doc.sheets[sheet].id;
    final tiles = _sheetTiles.putIfAbsent(id, () => {}).putIfAbsent(i, () {
      final m = <int, List<Stroke>>{};
      for (final s in strokes) {
        final b = s.bounds;
        for (var j = max(0, (b.left / kCanvasTileW).floor()); j <= max(0, (b.right / kCanvasTileW).floor()); j++) {
          (m[j] ??= []).add(s);
        }
      }
      return m;
    });
    final r = doc.bandRect(sheet);
    return [
      for (final j in (tiles.keys.toList()..sort()))
        if (j >= vp.colRange.first && j <= vp.colRange.last) // solo las columnas cerca del visor (ver [EditorViewport.calcColRange])
          _inkTile(
            run,
            i,
            id,
            Rect.fromLTRB(
              j * kCanvasTileW,
              r.top,
              j * kCanvasTileW + kCanvasTileW > r.right && j * kCanvasTileW < r.right
                  ? r.right
                  : j * kCanvasTileW + kCanvasTileW,
              r.bottom,
            ),
            tiles[j]!,
            tileId(id, j),
            'ink-$id-$i-c$j',
          ),
    ];
  }

  Widget _inkTile(ZRun run, int i, String id, Rect r, List<Stroke> strokes, String sheetId, String key) {
    return Positioned(
      key: ValueKey(key),
      left: r.left * scale,
      top: r.top * scale,
      width: r.width * scale,
      height: r.height * scale,
      child: IgnorePointer(
        child: RepaintBoundary(
          child: CustomPaint(
            painter: InkPainter(
              doc,
              strokes,
              r,
              scale,
              _verOf(id),
              () => sel.moving ? sel.strokes : (_shapeEdit != null ? {_shapeEdit!.id} : const {}),
              cache: _imgs,
              cacheKey: key,
              sheetId: sheetId,
              dpr: vp.dpr,
              maxPx: 2 * vp.viewW * vp.dpr,
              multiply: run.multiply,
            ),
            // la tanda multiplicada no se rasteriza aparte: perdería la mezcla con el PDF de abajo
            isComplex: !run.multiply,
            willChange: run.multiply,
          ),
        ),
      ),
    );
  }

  /// [sheet]: índice de la hoja de la tanda de tinta (-1 en los extras, que nunca llevan tinta).
  Widget _run(ZRun run, int i, bool textMode, int sheet) {
    final strokes = run.strokes;
    if (strokes != null) {
      final id = doc.sheets[sheet].id;
      return _inkTile(run, i, id, doc.bandRect(sheet), strokes, id, 'ink-$id-$i');
    }
    final e = run.single;
    if (e is Item) {
      return ItemView(
        key: ValueKey('item-${e.id}'),
        item: e,
        file: widget.store.media(e.file ?? ''),
        scale: scale,
        textMode: textMode,
        selected: sel.items.contains(e.id),
        onStickyChanged: (v) {
          e.text = v;
          doc.markDirtyElement(e);
          _saveSoon(e.id, const Duration(milliseconds: 350));
        },
        onStickyFocus: (f) {
          if (f) {
            _stickyFocus.add(e.id);
            if (_stickyToFocus == e.id) _stickyToFocus = null; // ya lo tomó
          } else {
            _stickyFocus.remove(e.id);
          }
        },
        onStickyEscape: () => _selectItem(e),
        stickyAutofocus: _stickyToFocus == e.id,
        recorder: widget.recorder,
        onStopRecording: widget.onStopRecording,
      );
    }
    return _textBlock(e as TextBlock, textMode);
  }

  void _paintLive(Canvas c) => paintLiveLayer(
    c,
    doc: doc,
    scale: scale,
    sel: sel,
    live: _cover ?? live ?? _shapeEdit,
    eraserAt: eraserAt ?? (ts.tool == Tool.eraser ? _eraserHover : null),
    eraserRadius: ts.eraserRadius,
    visible: vp.visiblePage(),
    outline: _outline ??= buildOutline(doc.nb),
  );

  Widget _textBlock(TextBlock t, bool textMode) {
    final ed = texts.editor(t.id);
    if (ed == null) return const SizedBox.shrink();
    return TextBlockView(
      key: ValueKey('text-${t.id}'),
      block: t,
      editor: ed,
      scale: scale,
      line: doc.lineAt(t.y),
      textMode: textMode,
      selected: sel.texts.contains(t.id),
      free: doc.nb.canvas,
      onHandleDrag: (delta) => _set(() {
        doc.markDirtyElement(t);
        t.x = (t.x + delta.dx / scale).clamp(0.0, doc.width - 60);
        t.y = max(0.0, t.y + delta.dy / scale);
        if (!t.transformed) t.w = min(t.w, doc.width - t.x - 10).clamp(120.0, doc.width);
        doc.markDirtyElement(t);
      }),
      onHandleDragEnd: () => _set(() {
        doc.markDirtyElement(t);
        if (!t.transformed) t.y = doc.snapTextY(t.y);
        doc.markDirtyElement(t);
        _growIfNeeded(t.y, right: t.x + t.w);
        _changed();
      }),
    );
  }
}
