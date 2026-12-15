part of 'page_editor.dart';

extension HandleDrag on PageEditorState {
  // ---- manijas (escalar con las esquinas, rotar con la de arriba) ----
  Offset _pageOfGlobal(Offset g) =>
      _toPage((_sheetKey.currentContext!.findRenderObject() as RenderBox).globalToLocal(g));

  /// La inversa de [_pageOfGlobal]: el punto [p] de la hoja en coordenadas de pantalla.
  Offset _globalOfPage(Offset p) =>
      (_sheetKey.currentContext!.findRenderObject() as RenderBox).localToGlobal(p * scale);

  void _handleStart(Handle h, Offset global) {
    if (sel.isEmpty || sel.moving) return;
    sel.startHandle(doc, h, _pageOfGlobal(global));
    _touchStrokes(sel.strokesOf(doc)); // oculta los seleccionados de la capa fija
    _set(() {});
  }

  void _handleUpdate(Offset global) {
    if (sel.moving) _selDrag(_pageOfGlobal(global));
  }

  void _handleEnd() {
    if (sel.moving) _selDrop();
  }

  void _selDrop() {
    final grip = _gripDrag;
    _gripDrag = false;
    _edgeStop();
    final drag = sel.drag!, xf = drag.xf;
    final move = drag.handle == Handle.move;
    if (move ? xf.shift.distance < .5 : xf.isIdentity) {
      // nada cambió (un toque, o la manija quedó en el lugar): vuelve todo a donde estaba
      drag.xf = const Xform();
      sel.applyToBlocks(doc);
      sel.drag = null;
      _touchStrokes(sel.strokesOf(doc));
      if (move && !grip) {
        _tapSelect(
          drag.from,
          sel.allIds,
          keepIfEmpty: true,
        ); // fue un toque: elige (o alterna) lo que haya bajo el lápiz
      } else {
        _set(() {});
        liveTick.value++;
      }
      return;
    }
    // si algo va a caer en una hoja sin cargar, se deshace el cambio (y se pide cargarla): nada se pierde
    final olds = sel.strokesOf(doc), news = [for (final s in olds) s.transformed(xf)];
    var lands = true;
    for (final s in news) {
      lands &= _loadedAt(s.bounds.top) && (move || _loadedAt(s.bounds.bottom));
    }
    for (final id in drag.textOrig.keys) {
      final t = doc.texts[id];
      if (t != null) lands &= _loadedAt(t.y);
    }
    for (final id in drag.itemOrig.keys) {
      final it = doc.items[id];
      if (it != null) lands &= _loadedAt(it.y);
    }
    if (!lands) {
      drag.xf = const Xform();
      sel.applyToBlocks(doc);
      sel.drag = null;
      _touchStrokes(olds);
      loader.request();
      _set(() {});
      liveTick.value++;
      return;
    }
    sel.drag = null;
    final removed = <Stroke>[], added = <Stroke>[];
    for (var i = 0; i < olds.length; i++) {
      doc.strokes.remove(olds[i].id);
      removed.add(olds[i]);
      added.add(news[i]);
      doc.strokes[news[i].id] = news[i];
    }
    final textBefore = <String, TextBlock?>{}, textAfter = <String, TextBlock?>{};
    drag.textOrig.forEach((id, o) {
      final t = doc.texts[id];
      if (t == null) return;
      doc.markDirtyElement(t);
      if (t.transformed) {
        t.y = max(0.0, t.y); // con escala o giro queda libre donde se lo dejó
      } else {
        t.y = max(0.0, doc.snapTextY(t.y)); // que caiga sobre el renglón de su hoja
        t.x = t.x.clamp(0.0, doc.width - 60);
      }
      doc.markDirtyElement(t);
      final st = drag.textState[id] ?? (t.scale, t.angle, t.w);
      textBefore[id] = t.copy(d: o.topLeft - Offset(t.x, t.y))
        ..scale = st.$1
        ..angle = st.$2
        ..w = st.$3;
      textAfter[id] = t.copy();
    });
    final itemBefore = <String, Item?>{}, itemAfter = <String, Item?>{};
    drag.itemOrig.forEach((id, o) {
      final it = doc.items[id];
      if (it == null) return;
      itemBefore[id] = it.copy(d: o.topLeft - Offset(it.x, it.y))
        ..w = o.width
        ..h = o.height;
      itemAfter[id] = it.copy();
    });
    _pushUndo(
      EditAction(
        doc,
        removed: removed,
        added: added,
        textBefore: textBefore,
        textAfter: textAfter,
        itemBefore: itemBefore,
        itemAfter: itemAfter,
      ),
    );
    final r = sel.bounds(doc);
    if (r != null) _growIfNeeded(r.bottom, right: r.right);
    _changed();
    _set(() {});
  }

  void _copySel() {
    final c = ts.clipboard;
    c.strokes = sel.strokesOf(doc);
    c.texts = [for (final t in sel.textsOf(doc)) t.copy()];
    c.items = [for (final it in sel.itemsOf(doc)) it.copy()];
    // lo último que se copió gana: el portapapeles del sistema pasa a tener el texto copiado (y ya no una imagen vieja)
    unawaited(Clipboard.setData(ClipboardData(text: c.texts.map((t) => t.text).join('\n'))).catchError((_) {}));
    _set(() {});
  }

  /// "Enderezar": los textos elegidos vuelven a escala 1 y giro 0 y se acomodan al renglón (desde su esquina de arriba).
  /// Un solo paso de deshacer.
  void _straightenSel() {
    final before = <String, TextBlock?>{}, after = <String, TextBlock?>{};
    for (final t in sel.textsOf(doc)) {
      if (!t.transformed) continue;
      before[t.id] = t.copy();
      doc.markDirtyElement(t);
      t.scale = 1;
      t.angle = 0;
      t.y = max(0.0, doc.snapTextY(t.y));
      t.x = t.x.clamp(0.0, doc.width - 60);
      doc.markDirtyElement(t);
      after[t.id] = t.copy();
    }
    if (before.isEmpty) return;
    _pushUndo(EditAction(doc, textBefore: before, textAfter: after));
    _changed();
    _set(() {});
    liveTick.value++;
  }

  void _deleteSel() {
    final removed = sel.strokesOf(doc);
    final textBefore = {for (final t in sel.textsOf(doc)) t.id: t.copy()};
    final itemBefore = {for (final it in sel.itemsOf(doc)) it.id: it.copy()};
    for (final s in removed) {
      doc.strokes.remove(s.id);
    }
    for (final id in textBefore.keys) {
      texts.put(id, null);
    }
    for (final id in itemBefore.keys) {
      doc.items.remove(id);
    }
    _pushUndo(
      EditAction(
        doc,
        removed: removed,
        textBefore: textBefore,
        textAfter: absent(textBefore.keys),
        itemBefore: itemBefore,
        itemAfter: absent(itemBefore.keys),
      ),
    );
    _clearSel();
    _changed();
  }
}
