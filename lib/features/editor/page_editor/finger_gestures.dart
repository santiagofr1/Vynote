part of 'page_editor.dart';

extension FingerGestures on PageEditorState {
  // ---------------- hoja nueva tirando ----------------
  void _addSheetFromPull() {
    final oldH = doc.h;
    _set(doc.addSheet);
    _sheetAddedAtEnd();
    _changed();
    // lleva a la hoja nueva
    WidgetsBinding.instance.addPostFrameCallback((_) {
      vp.scroll.animateTo(
        min(vp.scroll.position.maxScrollExtent, (oldH + kGap) * scale),
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutQuart,
      );
    });
  }

  // ---------------- dedos: zoom y menú de la hoja ----------------
  Offset get _scrollOffset => Offset(vp.hscroll.hasClients ? vp.hscroll.offset : 0, vp.scroll.hasClients ? vp.scroll.offset : 0);

  void _flashZoom() {
    _zoomPillTimer?.cancel();
    stillPress.cancel();
    _set(() => _zoomPill = true);
    _zoomPillTimer = Timer(const Duration(milliseconds: 1100), () {
      if (mounted) _set(() => _zoomPill = false);
    });
  }

  /// Cambia el zoom dejando quieto el punto [focal] del visor (el centro si es null).
  void _setZoom(double z, [Offset? focal]) {
    z = z.clamp(.5, 4.0);
    if ((z - ts.zoom).abs() < .001) return;
    final f =
        focal ??
        Offset(
          vp.hscroll.hasClients ? vp.hscroll.position.viewportDimension / 2 : 0,
          vp.scroll.hasClients ? vp.scroll.position.viewportDimension / 2 : 0,
        );
    final anchor = vp.layout.toPage(f, _scrollOffset);
    _set(() => ts.zoom = z);
    _flashZoom();
    // el scroll se corrige en el layout de este mismo cuadro (ver _applyZoomScroll); si no, se pinta un cuadro con el
    // zoom nuevo y el scroll viejo y la hoja tiembla
    _zoomScrollTo = SheetLayout(vp.viewW, z, units: doc.width).scrollFor(anchor, f);
  }

  /// Ctrl + ruedita del mouse = zoom (la ruedita sola scrollea; ver [NoCtrlWheelPhysics]).
  void _wheelSignal(PointerSignalEvent e) {
    if (e is PointerScrollEvent && ctrlHeld()) {
      GestureBinding.instance.pointerSignalResolver.register(
        e,
        (ev) => _wheelZoom((ev as PointerScrollEvent).scrollDelta.dy, ev.position),
      );
    } else if (e is PointerScrollEvent && desktopUi && !doc.nb.canvas) {
      _wheelPastEnd(e.scrollDelta.dy);
    } else if (e is PointerScaleEvent) {
      // algunas plataformas mandan Ctrl+rueda / pellizco del touchpad como escala
      GestureBinding.instance.pointerSignalResolver.register(
        e,
        (ev) => _wheelZoomBy((ev as PointerScaleEvent).scale, ev.position),
      );
    }
  }

  /// En PC, bajar con la rueda en el final de la última hoja agrega una hoja y lleva a ella, como en un procesador de
  /// texto (#57). Sin mantener: eso es para el dedo en la tablet. Una vez por giro (mientras se acomoda el scroll no
  /// se agregan más).
  void _wheelPastEnd(double dy) {
    if (dy <= 0 || !vp.scroll.hasClients || vp.scroll.position.extentAfter > 1) return;
    final now = DateTime.now();
    if (_wheelAddedAt != null && now.difference(_wheelAddedAt!) < const Duration(milliseconds: 700)) return;
    _wheelAddedAt = now;
    _addSheetFromPull();
  }

  void _wheelZoom(double dy, Offset global) {
    if (dy == 0) return; // rueda horizontal
    _wheelZoomBy(wheelZoomFactor(dy), global);
  }

  void _wheelZoomBy(double factor, Offset global) {
    if (ts.zoomLocked) {
      _flashZoom(); // la píldora muestra el candado
      return;
    }
    final box = _viewportKey.currentContext!.findRenderObject() as RenderBox;
    _setZoom(ts.zoom * factor, box.globalToLocal(global));
    _wheelSave?.cancel();
    _wheelSave = Timer(const Duration(milliseconds: 500), () {
      if (mounted) widget.onPrefsChanged();
    });
  }

  /// Aplica el scroll pendiente del zoom antes de que el visor arme su layout (mismo cuadro, sin notificar).
  void _applyZoomScroll() {
    final to = _zoomScrollTo;
    if (to == null) return;
    _zoomScrollTo = null;
    _zoomApplied = true;
    if (vp.hscroll.hasClients && vp.hscroll.position.hasPixels) vp.hscroll.position.correctPixels(max(0.0, to.dx));
    if (vp.scroll.hasClients && vp.scroll.position.hasPixels) vp.scroll.position.correctPixels(max(0.0, to.dy));
    _clampScrollSoon();
  }

  /// El máximo real recién se conoce después del layout: si el scroll quedó afuera, se recorta.
  void _clampScrollSoon() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (vp.hscroll.hasClients && vp.hscroll.offset > vp.hscroll.position.maxScrollExtent) {
        vp.hscroll.jumpTo(vp.hscroll.position.maxScrollExtent);
      }
      if (vp.scroll.hasClients && vp.scroll.offset > vp.scroll.position.maxScrollExtent) {
        vp.scroll.jumpTo(vp.scroll.position.maxScrollExtent);
      }
    });
  }

  /// Si cambió la escala por el ancho del visor (se abrió o cerró un panel, giró la pantalla), deja la vista en el mismo
  /// lugar del cuaderno; con un scroll animado en curso, le recalcula el destino con la escala nueva.
  void _keepPlaceOnResize() {
    final oldScale = _lastLayoutScale, oldLayout = _lastLayout;
    _lastLayoutScale = vp.layout.scale;
    _lastLayout = vp.layout;
    final byZoom = _zoomApplied;
    _zoomApplied = false;
    if (oldScale == null || oldLayout == null || byZoom || (vp.layout.scale - oldScale).abs() < 1e-6) return;
    final newScale = vp.layout.scale;
    final target = _scrollTarget;
    if (vp.scroll.hasClients && vp.scroll.position.hasPixels) {
      if (target == null) {
        final docTop = (vp.scroll.offset - kTopPad) / oldScale;
        vp.scroll.position.correctPixels(max(0.0, docTop * newScale + kTopPad));
      } else if (!_retargetQueued) {
        _retargetQueued = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _retargetQueued = false;
          final t = _scrollTarget;
          if (!mounted || t == null || !vp.scroll.hasClients) return;
          _animateToTarget(t, const Duration(milliseconds: 200));
        });
      }
    }
    if (vp.hscroll.hasClients && vp.hscroll.position.hasPixels) {
      final docLeft = (vp.hscroll.offset - oldLayout.sheetLeft) / oldScale;
      vp.hscroll.position.correctPixels(max(0.0, docLeft * newScale + vp.layout.sheetLeft));
    }
    _clampScrollSoon();
    // correctPixels no avisa: lo que depende del scroll (hoja visible, rango armado) se pone al día después
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _onScroll();
    });
  }

  /// Anima el scroll vertical a [t] (docY * escala + kTopPad + px) y lo recuerda hasta que termine, para poder
  /// recalcularlo si cambia la escala mientras tanto.
  Future<void> _animateToTarget(({double docY, double px}) t, Duration d) {
    _scrollTarget = t;
    final turn = ++_scrollTargetTurn;
    final pos = (t.docY * scale + kTopPad + t.px).clamp(0.0, vp.scroll.position.maxScrollExtent);
    // al relanzar con el mismo destino, la animación vieja termina igual (cortada): solo la última lo borra
    return vp.scroll.animateTo(pos, duration: d, curve: Curves.easeOutQuart).whenComplete(() {
      if (turn == _scrollTargetTurn) _scrollTarget = null;
    });
  }

  void _touchDown(PointerDownEvent e) {
    if (e.kind != PointerDeviceKind.touch) return;
    _scrollTarget = null; // el dedo toma el control: ya no hay destino que sostener
    touch.down(e.pointer, e.position);
    if (touch.length == 2) _cancelTouchShape();
    final onSelUi = _selUiPointers.remove(e.pointer);
    _linkCand = touch.length == 1 && pointer == null && !onSelUi
        ? (pointer: e.pointer, global: e.position, t: e.timeStamp)
        : null;
    if (touch.length == 1 && pointer == null) {
      stillPress.start(e.position);
      _pressScrollY = vp.scroll.hasClients ? vp.scroll.offset : 0;
      _tapCand = widget.readOnly || onSelUi ? null : (pointer: e.pointer, global: e.position, scrollY: _pressScrollY);
    } else {
      stillPress.cancel(); // segundo dedo: es zoom, no menú
      _tapCand = null;
    }
    // dos dedos = pellizco (salvo que el zoom esté fijado o se esté escribiendo con el lápiz)
    if (touch.length == 2 && !ts.zoomLocked && pointer == null) {
      touch.startPinch(ts.zoom);
      pull.cancel();
      _set(() {});
    }
    // con el zoom fijado, dos dedos arrastran la hoja (con inercia al soltar)
    if (touch.length == 2 && ts.zoomLocked && pointer == null) {
      final mid = touch.midpoint!;
      touch.startPan();
      pull.cancel();
      _panMid0 = mid;
      _panY0 = vp.scroll.hasClients ? vp.scroll.offset : 0;
      _panX0 = vp.hscroll.hasClients ? vp.hscroll.offset : 0;
      _panVel = VelocityTracker.withKind(PointerDeviceKind.touch)..addPosition(e.timeStamp, mid);
    }
  }

  void _touchMove(PointerMoveEvent e) {
    if (!touch.tracks(e.pointer)) return;
    touch.move(e.pointer, e.position);
    stillPress.moved(e.position);
    final c = _tapCand;
    if (c != null && c.pointer == e.pointer && (e.position - c.global).distance > 10) {
      _tapCand = null; // arrastra: no es un toque
    }
    final lc = _linkCand;
    if (lc != null && lc.pointer == e.pointer && (e.position - lc.global).distance > kTouchSlop) _linkCand = null;
    if (touch.panning) {
      final mid = touch.midpoint;
      if (mid == null) return;
      final d = mid - _panMid0;
      if (vp.scroll.hasClients) {
        final want = _panY0 - d.dy, end = vp.scroll.position.maxScrollExtent;
        if (end > 0) vp.scroll.jumpTo(want.clamp(0.0, end));
        pull.pulledPastEnd(want - end); // tirar más allá del final: hoja nueva (como con un dedo sin el zoom fijado)
      }
      if (vp.hscroll.hasClients && vp.hscroll.position.maxScrollExtent > 0) {
        vp.hscroll.jumpTo((_panX0 - d.dx).clamp(0.0, vp.hscroll.position.maxScrollExtent));
      }
      _panVel?.addPosition(e.timeStamp, mid);
      return;
    }
    final p = touch.pinch();
    if (p == null) return;
    final box = _viewportKey.currentContext!.findRenderObject() as RenderBox;
    _setZoom(p.zoom, box.globalToLocal(p.focal));
  }

  void _touchUp(PointerEvent e) {
    if (e.kind != PointerDeviceKind.touch) return;
    final cand = _tapCand, lcand = _linkCand;
    _tapCand = null;
    _linkCand = null;
    final wasAlone = touch.length == 1 && touch.tracks(e.pointer) && !touch.pinching;
    touch.up(e.pointer);
    stillPress.cancel();
    // un toque corto y quieto sobre un link lo abre; si no, es el toque de siempre (elegir un elemento)
    var opened = false;
    if (lcand != null &&
        lcand.pointer == e.pointer &&
        e is PointerUpEvent &&
        wasAlone &&
        e.timeStamp - lcand.t < PageEditorState.kLinkTapMax &&
        (!vp.scroll.hasClients || (vp.scroll.offset - _pressScrollY).abs() < 1)) {
      opened = _linkTapGlobal(lcand.global, fallback: cand == null ? null : () => _fingerTap(cand.global));
    }
    if (!opened &&
        cand != null &&
        cand.pointer == e.pointer &&
        e is PointerUpEvent &&
        wasAlone &&
        (!vp.scroll.hasClients || (vp.scroll.offset - cand.scrollY).abs() < 1)) {
      _fingerTap(cand.global);
    }
    if (touch.pinching && touch.length < 2) {
      _set(() => touch.pinching = false);
      widget.onPrefsChanged();
    }
    if (touch.panning && touch.length < 2) {
      touch.endPan();
      _panInertia();
    } else if (touch.panning && touch.midpoint != null) {
      // se levantó uno de los dedos y quedan otros dos: el arrastre sigue desde acá, sin salto
      _panMid0 = touch.midpoint!;
      _panY0 = vp.scroll.hasClients ? vp.scroll.offset : 0;
      _panX0 = vp.hscroll.hasClients ? vp.hscroll.offset : 0;
    }
    if (touch.count == 0) pull.cancel(); // soltó antes de completar: vuelve
  }

  /// Inercia al soltar el arrastre de dos dedos: sigue con la velocidad que llevaba.
  void _panInertia() {
    final v = _panVel?.getVelocity().pixelsPerSecond;
    _panVel = null;
    if (v == null) return;
    void go(ScrollController c, double vel) {
      if (!c.hasClients || vel.abs() <= 50) return;
      final pos = c.position;
      if (pos is ScrollPositionWithSingleContext) pos.goBallistic(-vel);
    }

    go(vp.scroll, v.dy);
    go(vp.hscroll, v.dx);
  }

  void _toggleZoomLock() {
    _set(() => ts.zoomLocked = !ts.zoomLocked);
    HapticFeedback.selectionClick();
    _flashZoom();
    widget.onPrefsChanged();
  }

  /// Un dedo quieto sobre la hoja: menú contextual (si no se está scrolleando ni escribiendo).
  void _onStillPress(Offset g) {
    _tapCand = null; // mantener quieto abre el menú: al levantar no es un toque que elige
    _linkCand = null;
    if (!mounted || touch.pinching || touch.length != 1 || pointer != null) return;
    // Ojo: `isScrollingNotifier` no sirve acá: con un solo scroll posible (zoom 1, sin scroll horizontal) el dedo
    // gana la arena apenas toca y el scroll figura "en curso" aunque no se mueva. Se mira si la hoja se movió.
    if (vp.scroll.hasClients && (vp.scroll.offset - _pressScrollY).abs() > 1) return;
    // sobre un texto en modo texto, mantener apretado es de la selección del texto (y de arrastrarla entre párrafos)
    if (ts.tool == Tool.text && texts.textAt(g)) return;
    final box = _sheetKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final local = box.globalToLocal(g);
    if (!(Offset.zero & box.size).contains(local)) return;
    touch.clear(); // el menú se abre con el dedo apoyado: si el "levantó" no llega, no queda un dedo fantasma
    _sheetMenu(g, _toPage(local));
  }

  /// Toque con el dedo en [global] (en cualquier herramienta menos texto, donde tocar es para escribir): sobre una imagen,
  /// un audio o una nota adhesiva la elige (la misma barrita y manijas que con el lápiz, sin cambiar de herramienta);
  /// afuera, si había algo elegido, lo deselecciona. No entra al historial.
  void _fingerTap(Offset global) {
    if (!mounted || widget.readOnly || (ts.tool == Tool.text && _placing == null)) return;
    final box = _sheetKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final local = box.globalToLocal(global);
    if (!(Offset.zero & box.size).contains(local)) return;
    final p = _toPage(local);
    if (_placing != null) {
      if (_loadedAt(p.dy)) {
        _placeAt(p); // modo "poner nota" (#68)
      } else {
        loader.request();
      }
      return;
    }
    if (!_loadedAt(p.dy)) return;
    Item? hit;
    for (final e in sel.hitStack(doc, p, 4 / scale)) {
      if (e is Item) {
        hit = e;
        break;
      }
    }
    if (hit == null) {
      final r = sel.bounds(doc);
      if (!sel.isEmpty && !(r != null && r.inflate(12).contains(p))) _clearSel();
      return;
    }
    if (hit.type == 'audio') {
      final dx = p.dx - hit.x;
      // el botón de reproducir (a la izquierda) o el de parar de la grabación (a la derecha) tienen su propio toque
      if (widget.recorder?.isRecording(hit.id) ?? false) {
        if (dx > hit.w - RecordingChip.stopZone) return;
      } else if (dx < PageEditorState.kAudioPlayZone) {
        return;
      }
    }
    if (_soleSelected(sel.allIds) == hit.id) return;
    _set(() {
      sel.selectOne(hit!);
      _addStickyRiders();
    });
    liveTick.value++;
  }

  void _selUiDown(PointerDownEvent e) {
    if (e.kind == PointerDeviceKind.touch) _selUiPointers.add(e.pointer);
  }

  // ---- mover con el dedo lo ya seleccionado ----
  void _fingerMoveStart(Offset global) {
    if (sel.moving) return;
    final p = _pageOfGlobal(global);
    if (sel.isEmpty) {
      final grip = _stickyGripAt(p); // desde la agarradera de una nota se la mueve aunque no esté elegida (#69)
      if (grip == null) return;
      sel.selectOne(grip);
      _addStickyRiders();
      _gripDrag = true;
    }
    stillPress.cancel();
    _tapCand = null;
    sel.startDrag(doc, p);
    _touchStrokes(sel.strokesOf(doc)); // oculta los seleccionados de la capa fija
    _set(() {});
  }

  void _fingerMoveUpdate(Offset global) {
    if (!sel.moving) return;
    _selDrag(_pageOfGlobal(global));
    if (sel.drag?.handle == Handle.move) _edgeMoved(global);
  }

  void _fingerMoveEnd() {
    _edgeStop();
    if (sel.moving) _selDrop();
  }

  Future<void> _sheetMenu(Offset global, Offset p) async {
    final img = await SystemClipboard.hasImage();
    if (!mounted) return;
    if (ts.clipboard.isEmpty && !img) return; // sin nada copiado no hay menú (ni vibra)
    unawaited(HapticFeedback.mediumImpact());
    final v = await showSheetMenu(context, global);
    if (!mounted) return;
    if (v == SheetMenuAction.paste) img ? unawaited(_pasteImageAt(p)) : _pasteAt(p);
  }

  /// Carga las hojas que faltan (de a [kSelectAllBatch], mirando [cancel] entre tandas) y selecciona todo el cuaderno.
  /// Mientras carga ninguna hoja se suelta; después las protege la propia selección. Devuelve false si se canceló
  /// o falló una lectura (la selección queda como estaba; lo cargado se suelta solo más tarde).
  Future<bool> selectAllNotebook({CancelFlag? cancel, ValueNotifier<double>? progress}) async {
    if (loader.selectingAll) return false;
    loader.selectingAll = true;
    try {
      final missing = [
        for (final m in doc.sheets)
          if (!doc.isLoaded(m.id)) m.id,
      ];
      for (var i = 0; i < missing.length; i += PageEditorState.kSelectAllBatch) {
        if (cancel?.cancelled ?? false) return false;
        await widget.store.loadSheets(
          doc,
          missing.sublist(i, min(i + PageEditorState.kSelectAllBatch, missing.length)),
        );
        if (!mounted) return false;
        progress?.value = min(i + PageEditorState.kSelectAllBatch, missing.length) / missing.length;
      }
      if (cancel?.cancelled ?? false) return false;
      _setTool(Tool.select);
      _set(() => sel.selectAll(doc));
      liveTick.value++;
      return true;
    } catch (e) {
      Log.w('editor', 'no se pudo cargar el cuaderno para seleccionar todo', e);
      return false;
    } finally {
      loader.selectingAll = false;
      if (mounted) loader.scheduleUnload();
    }
  }
}
