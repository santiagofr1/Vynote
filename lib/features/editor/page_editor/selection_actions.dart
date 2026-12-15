part of 'page_editor.dart';

extension SelectionActions on PageEditorState {
  // ---------------- deshacer ----------------
  void _pushUndo(EditAction a) {
    history.push(a);
    _set(() {});
  }

  void _undoRedo({required bool undo}) {
    final peek = history.peek(undo: undo);
    if (peek == null) return;
    // las hojas del historial están fijadas en memoria; si por algún motivo falta alguna, se carga antes
    final ids = peek.sheetIds(doc);
    if (!ids.every(doc.isLoaded)) {
      loader.whenLoaded(ids, () => _undoRedo(undo: undo));
      return;
    }
    final a = undo ? history.undo() : history.redo();
    if (a == null) return;
    a.apply(doc, undo: undo, putText: texts.put);
    _shape = null; // deshacer / rehacer: la forma ya no es "la recién hecha"
    liveTick.value++;
    if (a.sheetOps.isNotEmpty) {
      _afterSheetOps();
      widget.onSheetsChanged?.call(a.sheetFocus(doc, undo: undo));
      return;
    }
    _clearSel();
    _touchAll();
    _changed();
    _set(() {});
  }

  // ---------------- selección ----------------
  void _clearSel() {
    texts.clearRanges(); // los tramos de texto elegidos con Seleccionar también se sueltan
    if (sel.isEmpty && sel.bandA == null) return;
    _edgeStop();
    sel.clear();
    if (mounted) _set(() {});
    liveTick.value++;
  }

  /// Toque con "seleccionar" en [p]: elige UN elemento, el de más arriba que se ve bajo el lápiz. Si ya era lo único
  /// seleccionado ([current]) y el toque cae en el mismo lugar (~12 px), pasa al siguiente hacia abajo (cíclico).
  /// Sin nada bajo el lápiz queda deseleccionado (salvo con [keepIfEmpty]). No entra al historial.
  void _tapSelect(Offset p, Set<String> current, {bool keepIfEmpty = false}) {
    final stack = sel.hitStack(doc, p, 6 / scale);
    if (stack.isEmpty && keepIfEmpty) return; // toque en un hueco del recuadro de la selección: no pasa nada
    var pick = stack.isEmpty ? null : stack.first;
    // en PC, clic dentro de la nota que ya estaba elegida: a escribir en ella (#63)
    if (desktopUi && pick is Item && pick.type == 'sticky' && _soleSelected(current) == pick.id) {
      return _editSticky(pick);
    }
    final at = _tapAt;
    final sole = _soleSelected(current);
    if (stack.length > 1 && sole != null && at != null && (p - at).distance * scale <= 12) {
      final i = stack.indexWhere((e) => e.id == sole);
      if (i >= 0) pick = stack[(i + 1) % stack.length];
    }
    _tapAt = pick == null ? null : p;
    if (pick == null) {
      sel.clear();
    } else {
      sel.selectOne(pick);
      _addStickyRiders();
    }
    _set(() {});
    liveTick.value++;
  }

  /// Lápiz abajo con "seleccionar": dentro de la selección la mueve; afuera estira un rectángulo nuevo
  /// (y si queda en un toque, deselecciona: con algo seleccionado no elige nada, un segundo toque elige).
  void _selDown(Offset p) {
    _selBefore = sel.allIds;
    final r = sel.bounds(doc);
    if (r != null && r.inflate(12).contains(p)) {
      sel.startDrag(doc, p);
      _touchStrokes(sel.strokesOf(doc)); // oculta los seleccionados de la capa fija
      _set(() {});
      return;
    }
    _clearSel();
    sel.bandA = sel.bandB = p;
    liveTick.value++;
  }

  void _selDrag(Offset p) {
    sel.dragTo(p);
    _set(() => sel.applyToBlocks(doc));
    liveTick.value++;
  }

  // ---- scroll solo al arrastrar lo seleccionado hasta el borde ----
  void _edgeMoved(Offset g) {
    _edgeGlobal = g;
    _edgeY.moved(g);
    _edgeX.moved(g);
  }

  /// La hoja se corrió bajo el puntero quieto: lo seleccionado sigue al puntero.
  void _edgeScrolled() {
    final g = _edgeGlobal;
    if (g != null && sel.moving && sel.drag?.handle == Handle.move) _selDrag(_pageOfGlobal(g));
  }

  void _edgeStop() {
    _edgeGlobal = null;
    _edgeY.stop();
    _edgeX.stop();
  }
}
