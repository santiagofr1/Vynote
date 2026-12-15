part of 'page_editor.dart';

extension PenInput on PageEditorState {
  // ---------------- lápiz: dibujar, borrar, seleccionar ----------------
  void _down(PointerDownEvent e) {
    _linkCand = e.kind == PointerDeviceKind.mouse && e.buttons == kPrimaryMouseButton
        ? (pointer: e.pointer, global: e.position, t: e.timeStamp)
        : _linkCand;
    if (widget.readOnly) return;
    final primary = e.kind == PointerDeviceKind.mouse ? e.buttons == kPrimaryMouseButton : isStylus(e);
    if (_placing != null && (primary || (e.kind == PointerDeviceKind.mouse && e.buttons == kSecondaryMouseButton))) {
      // modo "poner nota" (#68): el clic la pone centrada ahí; el clic derecho cancela
      if (primary) {
        final p = _toPage(e.localPosition);
        if (!_loadedAt(p.dy)) {
          loader.request();
          return;
        }
        _placedPointer = e.pointer;
        _placeAt(p);
      } else {
        cancelPlace();
      }
      return;
    }
    if (pointer != null || sel.moving) return;
    if (primary && !wantsEraser(e) && _startGripOrImageDrag(e)) return;
    final action = penActionFor(e, ts.tool);
    if (action == null) return;
    final p = _toPage(e.localPosition);
    if (!_loadedAt(p.dy)) {
      loader.request(); // la hoja todavía no se leyó de disco: no se escribe encima hasta que cargue
      return;
    }
    pointer = e.pointer;
    if (_shape != null && (action != PenAction.draw || ts.tool != Tool.shape)) _endShape();
    switch (action) {
      case PenAction.erase:
        _startErase(p);
      case PenAction.select:
        _selDown(p);
      case PenAction.laser:
        laser.start(p, _laserTime);
        _laserKick();
        laserTick.value++;
      case PenAction.title:
        _clearSel();
        sel.bandA = sel.bandB = p;
        sel.titleBand = true;
        liveTick.value++;
      case PenAction.draw:
        // dibujar fuera de lo elegido lo suelta (p. ej. una nota elegida con un clic en su borde)
        if (!sel.isEmpty) {
          final r = sel.bounds(doc);
          if (r == null || !r.inflate(4).contains(p)) _clearSel();
        }
        if (ts.tool == Tool.shape) {
          _shapeDown(e, p);
          return;
        }
        final pr = ts.current;
        live = Stroke(
          newId('s'),
          ts.tool == Tool.hl ? 'hl' : pr.tip,
          pr.color,
          pr.width * kMm / unitsPerMm(doc.sizeAt(p.dy)), // mismo grosor en papel: en A3 las unidades son más chicas
          [],
          pr.opacity,
          ts.tool == Tool.paint ? ts.paintParams : null,
        );
        appendInkPoint(live!, p, pressureOf(e));
        _snapFit = _snapBase = _snapGrab = null;
        _shapeHold?.cancel();
        if (_snapOn) {
          _holdAnchor = p;
          _shapeHold = Timer(const Duration(milliseconds: 550), _snapShape);
        }
        liveTick.value++;
    }
  }

  /// La agarradera de arriba de una nota (#69) o, en modo texto, lo ya elegido que son solo imágenes / PDFs: se arrastra con
  /// el mouse o el lápiz sin cambiar de herramienta. true si tomó el puntero.
  bool _startGripOrImageDrag(PointerDownEvent e) {
    final p = _toPage(e.localPosition);
    if (!_loadedAt(p.dy)) return false;
    final grip = _stickyGripAt(p);
    if (grip != null) {
      FocusManager.instance.primaryFocus?.unfocus();
      sel.selectOne(grip);
      _addStickyRiders();
      _gripDrag = true;
    } else {
      final r = sel.bounds(doc);
      final onlyItems = sel.items.isNotEmpty && sel.strokes.isEmpty && sel.texts.isEmpty;
      if (ts.tool != Tool.text || !onlyItems || r == null || !r.inflate(4).contains(p)) return false;
      if (sel.itemsOf(doc).any((it) => it.type == 'sticky')) return false; // las notas se mueven por la agarradera
    }
    pointer = e.pointer;
    sel.startDrag(doc, p);
    _touchStrokes(sel.strokesOf(doc));
    _set(() {});
    liveTick.value++;
    return true;
  }

  /// La nota de más arriba bajo [p] si [p] cae en su agarradera (la franja de arriba), si no null.
  Item? _stickyGripAt(Offset p) {
    final top = sel.hitStack(doc, p, 2 / scale).firstOrNull;
    return top is Item && top.type == 'sticky' && p.dy - top.y <= kStickyGrip ? top : null;
  }

  /// El lápiz quedó quieto: si el trazo parece una figura, se reemplaza por la figura limpia.
  void _snapShape() {
    final s = live;
    if (s == null || pointer == null || !mounted) return;
    final fit = recognizeShape(s.pts);
    if (fit == null) return;
    var sum = 0.0;
    for (var i = 2; i < s.pts.length; i += 3) {
      sum += s.pts[i];
    }
    _snapPressure = (sum / s.n).clamp(.3, 1.0);
    s.pts
      ..clear()
      ..addAll(fit.toPoints(_snapPressure));
    s.invalidate();
    _snapBase = _snapFit = fit;
    _snapGrab = _holdAnchor;
    HapticFeedback.selectionClick();
    liveTick.value++;
  }

  /// Con la figura ya hecha y el lápiz apoyado: arrastrar la agranda/achica (la recta mueve su extremo).
  void _dragSnap(Stroke s, Offset p) {
    final base = _snapBase!;
    final ShapeFit fit;
    if (base.kind == ShapeKind.line) {
      fit = base.withLineEnd(p);
    } else {
      final d0 = (_snapGrab! - base.center).distance;
      final k = d0 < 1e-6 ? 1.0 : ((p - base.center).distance / d0).clamp(.15, 8.0);
      fit = base.scaled(k);
    }
    _snapFit = fit;
    s.pts
      ..clear()
      ..addAll(fit.toPoints(_snapPressure));
    s.invalidate();
  }

  void _move(PointerMoveEvent e) {
    final lc = _linkCand;
    if (lc != null && lc.pointer == e.pointer && (e.position - lc.global).distance > kTouchSlop) _linkCand = null;
    if (e.pointer != pointer) return;
    if (laser.drawing) {
      // el láser no toca la hoja: solo suma puntos a la estela en memoria
      laser.add(_toPage(e.localPosition), _laserTime);
      laserTick.value++;
      return;
    }
    if (_shapeDrag != null) {
      _shapeDragMove(_toPage(e.localPosition));
      return;
    }
    if (_draft != null) {
      _shapeMove(_toPage(e.localPosition));
      return;
    }
    if (sel.moving) {
      // desde la posición global: el localPosition usa el scroll de cuando se apoyó el lápiz, y con el desplazamiento
      // al borde la hoja ya se corrió (cada temblor del lápiz devolvía lo seleccionado a la pantalla de arriba)
      _selDrag(_pageOfGlobal(e.position));
      if (sel.drag?.handle == Handle.move) _edgeMoved(e.position);
      return;
    }
    final p = _toPage(e.localPosition);
    if (sel.bandA != null) {
      sel.bandB = p;
      liveTick.value++;
      return;
    }
    final s = live;
    if (s != null && wantsEraser(e)) {
      // apretó el botón a mitad del trazo: lo que venía queda, y sigue borrando
      live = null;
      final snapped = _snapFit != null;
      _endShapeHold();
      _commitStroke(s, smooth: !snapped);
      _startErase(p);
      return;
    }
    if (erased != null) {
      _eraseAt(p);
      _coverAdd(p);
      eraserAt = p;
    } else if (s != null) {
      if (_snapFit != null) {
        _dragSnap(s, p);
      } else {
        appendInkPoint(s, p, pressureOf(e));
        final a = _holdAnchor;
        if (a != null && (p - a).distance * scale > 6) {
          _holdAnchor = p; // se movió: la quietud empieza de nuevo
          _shapeHold?.cancel();
          _shapeHold = Timer(const Duration(milliseconds: 550), _snapShape);
        }
      }
    }
    liveTick.value++;
  }

  void _up(PointerEvent e) {
    final lc = _linkCand;
    if (lc != null && lc.pointer == e.pointer) {
      _linkCand = null;
      // clic corto del mouse sobre un link: lo abre (el lápiz y el dedo no pasan por acá)
      if (e is PointerUpEvent && e.timeStamp - lc.t < PageEditorState.kLinkTapMax) _linkTapAt(_toPage(e.localPosition));
    }
    if (e.pointer == _placedPointer) {
      _placedPointer = null; // el mismo clic que puso la nota (#68)
      return;
    }
    if (e.pointer != pointer) return;
    pointer = null;
    if (laser.drawing) {
      laser.end(_laserTime);
      _laserKick();
      return;
    }
    if (_shapeDrag != null) {
      _shapeDragEnd();
      return;
    }
    if (_draft != null) {
      _shapeEnd(cancel: e is PointerCancelEvent);
      return;
    }
    if (sel.moving) {
      _selDrop();
      return;
    }
    final band = sel.band;
    if (band != null && sel.titleBand) {
      sel.bandA = sel.bandB = null;
      sel.titleBand = false;
      liveTick.value++;
      // un toque: marca el párrafo escrito que está debajo (si hay)
      if (band.longestSide * scale < 6) {
        _markTextParas(band);
        return;
      }
      // en modo ventana (no captura): solo lo que está adentro del recuadro, para no arrastrar renglones ni letras vecinas
      final hit = Selection()..selectIn(doc, band, capture: false);
      if (!hit.isEmpty) {
        unawaited(_markHeading(hit.strokesOf(doc), hit.textsOf(doc), hit.itemsOf(doc)));
        return;
      }
      // un renglón de un texto escrito más largo que el recuadro (en PC todo va en un solo bloque, #64)
      if (_markTextParas(band)) return;
      // sin nada entero adentro: un renglón impreso de una página de PDF (la más superpuesta con el recuadro)
      Item? pdf;
      var best = 0.0;
      for (final it in doc.items.values) {
        if (it.type != 'pdf') continue;
        final c = band.intersect(it.rect);
        final a = c.width > 0 && c.height > 0 ? c.width * c.height : 0.0;
        if (a > best) {
          best = a;
          pdf = it;
        }
      }
      if (pdf != null) unawaited(_markPdfHeading(pdf, band));
      return;
    }
    if (band != null) {
      if (band.longestSide * scale < 6) {
        // un toque, no un recuadro: elige el elemento de más arriba bajo el lápiz (o nada)
        sel.bandA = sel.bandB = null;
        if (_selBefore.isNotEmpty) {
          // había selección y el toque cayó afuera: solo la cancela (ya se soltó en _selDown); no elige nada
          _tapAt = null;
          _set(() {});
          liveTick.value++;
          return;
        }
        _tapSelect(band.topLeft, _selBefore);
        return;
      }
      final sheets = !doc.nb.canvas;
      // en las hojas el texto es un flujo: la banda elige un tramo (no el bloque entero)
      sel.selectIn(
        doc,
        band,
        capture: sel.capture,
        skipText: sheets ? (t) => isFlowBlock(t, doc.sizeAt(t.y)) : null,
      );
      _addStickyRiders();
      if (sheets) _selectTextRange(band);
      sel.bandA = sel.bandB = null;
      _set(() {});
      liveTick.value++;
      return;
    }
    if (erased != null) {
      if (_cover != null) {
        _commitCover(erased!);
      } else if (erased!.isNotEmpty) {
        _pushUndo(EditAction(doc, removed: erased!));
      }
      erased = null;
      eraserAt = null;
      liveTick.value++;
      return;
    }
    final s = live;
    live = null;
    final snapped = _snapFit != null;
    _endShapeHold();
    liveTick.value++;
    // cancelado por el sistema (ej. lo tomó como palma) apenas empezó: se descarta
    if (s == null || (e is PointerCancelEvent && s.n < 3)) return;
    _commitStroke(s, smooth: !snapped);
  }
}
