part of 'page_editor.dart';

extension ScreenApi on PageEditorState {
  // ---------------- lo que usa la pantalla del cuaderno ----------------
  /// Centro de lo que se está viendo, en coordenadas de la página.
  Offset get viewCenter {
    final vw = vp.hscroll.hasClients ? vp.hscroll.position.viewportDimension : kW * scale;
    final vh = vp.scroll.hasClients ? vp.scroll.position.viewportDimension : 600.0;
    final c = vp.layout.toPage(Offset(vw / 2, vh / 2), _scrollOffset);
    return Offset(c.dx.clamp(0, doc.width), c.dy.clamp(0, doc.h));
  }

  /// Lo que se está viendo, en coordenadas de la página.
  Rect get _viewRect {
    final vw = vp.hscroll.hasClients ? vp.hscroll.position.viewportDimension : kW * scale;
    final vh = vp.scroll.hasClients ? vp.scroll.position.viewportDimension : 600.0;
    return Rect.fromPoints(vp.layout.toPage(Offset.zero, _scrollOffset), vp.layout.toPage(Offset(vw, vh), _scrollOffset));
  }

  /// Hoja que se está viendo (0, 1, 2...).
  int get visibleSheet => doc.sheetOfY(viewCenter.dy);

  /// El scroll puede avisar en pleno armado de pantalla: se mira recién después del cuadro.
  void _scheduleVisibleSheet() {
    if (_sheetCheckPending) return;
    _sheetCheckPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _sheetCheckPending = false;
      if (mounted) _updateVisibleSheet();
    });
  }

  /// Avisa a la pantalla qué hoja se ve ahora (y refresca la barra, que muestra el fondo de esa hoja).
  void _updateVisibleSheet() {
    final k = visibleSheet, n = widget.sheetNotifier;
    if (n != null && n.value != k) {
      n.value = k;
      if (mounted) _set(() {});
    }
  }

  /// Lleva la vista al principio de la hoja [k].
  void scrollToSheet(int k, {bool animate = true}) {
    if (!mounted) return;
    if (!vp.scroll.hasClients || !vp.scroll.position.hasContentDimensions) {
      WidgetsBinding.instance.addPostFrameCallback((_) => scrollToSheet(k, animate: animate));
      return;
    }
    final y = (k.clamp(0, doc.sheetCount - 1) * kSheetStep * scale).clamp(0.0, vp.scroll.position.maxScrollExtent);
    if (animate) {
      _animateToTarget((docY: k.clamp(0, doc.sheetCount - 1) * kSheetStep, px: -kTopPad), kScrollToAnim);
    } else {
      vp.scroll.jumpTo(y);
    }
  }

  /// Después de agregar, duplicar, mover o borrar hojas desde afuera: lo que dependía del orden anterior
  /// (selección, campos de texto) ya no sirve. Con [action] la operación queda en el historial y se puede deshacer;
  /// sin ella (algo que no se sabe deshacer) el historial se vacía.
  void sheetsChanged([EditAction? action]) {
    if (action != null) {
      history.push(action);
    } else {
      history.clear();
    }
    _afterSheetOps();
  }

  void _afterSheetOps() {
    texts.attach(doc);
    _convertAll();
    _edgeStop();
    sel.clear();
    pointer = null;
    live = null;
    _endCover();
    erased = null;
    eraserAt = null;
    _changed();
    _set(() {});
    _touchAll();
    liveTick.value++;
    _updateVisibleSheet();
    loader.invalidate();
    loader.request();
    loader.scheduleUnload();
  }

  /// Hoja agregada al final (tirar o menú): se puede deshacer.
  void _sheetAddedAtEnd() {
    _pushUndo(EditAction(doc, sheetOps: [SheetPresenceOp.added(doc, doc.sheets.last)]));
    widget.onSheetsChanged?.call(null);
  }

  /// Agrega un elemento centrado en lo que se está viendo y lo deja seleccionado. [onInserted] avisa cuando ya está en la hoja
  /// (puede tardar si hay que cargar la hoja de destino).
  void insertItem(Item it, {VoidCallback? onInserted}) => _insertAt(it, viewCenter, onInserted: onInserted);

  /// Lo mismo, centrado en [c] (coordenadas de la página).
  void _insertAt(Item it, Offset c, {VoidCallback? onInserted}) {
    final y = max(0.0, c.dy - it.h / 2);
    if (!_loadedAt(y)) {
      loader.whenLoaded([doc.sheets[doc.sheetOfY(y)].id], () => _insertAt(it, c, onInserted: onInserted));
      return;
    }
    it.x = (c.dx - it.w / 2).clamp(10.0, max(10.0, doc.width - it.w - 10));
    it.y = y;
    it.z = doc.nextZ();
    doc.items[it.id] = it;
    _pushUndo(EditAction(doc, itemBefore: {it.id: null}, itemAfter: {it.id: it.copy()}));
    if (it.type == 'sticky') {
      // en PC la nota sale lista para escribir con el teclado (#63); en la tablet queda la herramienta que estaba, así se
      // escribe encima con el lápiz sin cambiar de herramienta (#69). Se mueve por su agarradera con cualquiera.
      if (desktopUi) _editSticky(it);
    } else {
      _setTool(Tool.select);
      sel.replace(items: [it.id]);
    }
    _growIfNeeded(it.y + it.h, right: it.x + it.w);
    onInserted?.call();
    _changed();
    _set(() {});
    liveTick.value++;
  }

  /// Modo "poner": [it] (una nota) queda pegada al mouse hasta el próximo clic o toque en la hoja, que la pone ahí (#68).
  void beginPlaceItem(Item it) {
    if (widget.readOnly) return;
    FocusManager.instance.primaryFocus?.unfocus();
    _clearSel();
    _placeHover = null;
    _set(() => _placing = it);
  }

  bool get placing => _placing != null;

  /// Sale del modo "poner" sin insertar nada. false si no estaba.
  bool cancelPlace() {
    if (_placing == null) return false;
    _placeHover = null;
    _set(() => _placing = null);
    ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar(); // el aviso de "tocá donde va" (#77)
    return true;
  }

  void _placeAt(Offset p) {
    final it = _placing!;
    _placing = null;
    _placeHover = null;
    _placedAt = DateTime.now();
    ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar(); // el aviso de "tocá donde va" (#77)
    _insertAt(it, p);
  }

  /// Termina la grabación del audio [id]: le pone la duración [ms] (también en las copias del historial, así deshacer y
  /// rehacer lo devuelven con su duración) y marca la hoja para guardar. false si el elemento ya no está.
  bool setAudioDuration(String id, int ms) {
    final it = doc.items[id];
    if (it == null) return false;
    doc.markDirtyElement(it);
    it.dur = ms;
    doc.markDirtyElement(it);
    history.patchItem(id, (c) => c.dur = ms);
    _set(() {});
    _changed();
    return true;
  }

  /// Cancela una grabación: saca el audio [id] de la hoja SIN dejar entrada en el historial y lo borra también de las
  /// entradas que ya lo mencionaban (la inserción, un movimiento): así deshacer nunca lo resucita sin archivo.
  void removeItemForgetting(String id) {
    final it = doc.items[id];
    if (it == null) return;
    doc.items.remove(id);
    history.forgetItem(id);
    sel.items.remove(id);
    _changed();
    _set(() {});
    liveTick.value++;
  }

  /// Le cambia el nombre al audio [id] (deshacible). Vacío o igual al de ahora: no hace nada.
  void renameItem(String id, String name) {
    final it = doc.items[id];
    name = name.trim();
    if (it == null || it.type != 'audio' || name == it.text) return;
    final before = it.copy();
    it.text = name;
    doc.markDirtyElement(it);
    _pushUndo(EditAction(doc, itemBefore: {id: before}, itemAfter: {id: it.copy()}));
    _changed();
    _set(() {});
  }

  /// Pinta de [color] las notas adhesivas [ids] (una sola acción para deshacer); las que ya tienen ese color no cuentan.
  void setStickyColor(Iterable<String> ids, String color) {
    final before = <String, Item>{}, after = <String, Item>{};
    for (final id in ids) {
      final it = doc.items[id];
      if (it == null || it.type != 'sticky' || it.color == color) continue;
      before[id] = it.copy();
      doc.markDirtyElement(it);
      it.color = color;
      doc.markDirtyElement(it);
      after[id] = it.copy();
    }
    if (before.isEmpty) return;
    _pushUndo(EditAction(doc, itemBefore: before, itemAfter: after));
    _changed();
    _set(() {});
  }

  void _setStickyColorSel(String c) => setStickyColor(sel.items.toList(), c);

  /// Pide el nombre del audio elegido (barrita de la selección).
  Future<void> _renameSel() async {
    final it = sel.itemsOf(doc).singleOrNull;
    if (it == null || it.type != 'audio') return;
    // askText: el diálogo de siempre (no libera el controlador mientras se anima al cerrarse)
    final name = await askText(
      context,
      context.l10n.editorRenameAudio,
      initial: it.text,
      hint: context.l10n.audioPrefix,
      ok: context.l10n.commonSave,
    );
    if (!mounted) return;
    if (name != null) renameItem(it.id, name);
  }

  /// Lleva la vista al elemento [id] sin elegirlo ni cambiar de herramienta (el indicador de grabación).
  void scrollToItem(String id) {
    final it = doc.items[id];
    if (it == null || !vp.scroll.hasClients) return;
    _animateToTarget((docY: it.y, px: -_kScrollTargetLead), kScrollToAnim);
  }

  /// Lleva la vista a la altura [yLocal] (local a la hoja) de la hoja [k], dejándola a ~120 px de arriba (el índice).
  void scrollToSheetY(int k, double yLocal) {
    if (!mounted) return;
    if (!vp.scroll.hasClients || !vp.scroll.position.hasContentDimensions) {
      WidgetsBinding.instance.addPostFrameCallback((_) => scrollToSheetY(k, yLocal));
      return;
    }
    k = k.clamp(0, doc.sheetCount - 1);
    widget.sheetNotifier?.value = k;
    _animateToTarget((docY: k * kSheetStep + yLocal, px: -_kScrollTargetLead), kScrollToAnim);
  }
}
