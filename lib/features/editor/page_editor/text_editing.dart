part of 'page_editor.dart';

extension TextEditing on PageEditorState {
  // ---------------- texto ----------------
  void _removeText(String id) {
    if (!mounted) return;
    _set(() => texts.put(id, null));
    _changed();
  }

  void _tapPage(TapUpDetails d) {
    if (ts.tool != Tool.text) return;
    if (texts.anyFocused) {
      FocusScope.of(context).unfocus(); // primer toque afuera: solo cierra el texto
      return;
    }
    if (d.kind != PointerDeviceKind.stylus && _linkItemAt(_toPage(d.localPosition)) != null) {
      return; // eso abrió el link
    }
    // en PC un clic en una imagen, un PDF o el borde de una nota la selecciona (se borra con Supr), como en Word (#62)
    if (desktopUi) {
      final p = _toPage(d.localPosition);
      final hit = sel.hitStack(doc, p, 2 / scale).whereType<Item>().where((it) => it.type != 'link').firstOrNull;
      if (hit != null) return _selectItem(hit);
      if (!sel.isEmpty) {
        _clearSel(); // clic afuera de lo seleccionado: solo lo suelta
        _set(() {});
        liveTick.value++;
        return;
      }
    }
    _createTextAt(_toPage(d.localPosition));
  }

  /// Un toque en modo texto en el punto [p] de la hoja (para los tests).
  @visibleForTesting
  void tapTextAt(Offset p) => _createTextAt(p);

  void _createTextAt(Offset p) {
    if (!_loadedAt(p.dy)) {
      _requestSync();
      return;
    }
    final x = p.dx.clamp(4.0, doc.width - 40);
    var y = doc.snapTextY(p.dy, floor: true); // el renglón de esa hoja (puede ser uno virtual, arriba del primero)
    // pasa a la hoja siguiente solo si el renglón no entra en esta (o cae en el espacio entre hojas)
    if (!doc.nb.canvas && y % kSheetStep + doc.lineAt(y) > kSheetH && y ~/ kSheetStep < doc.sheetCount - 1) {
      y = doc.snapTextY((y ~/ kSheetStep + 1) * kSheetStep, floor: true);
    }
    if (_followBlockAbove(p)) return;
    _placeText(x.toDouble(), y);
  }

  /// Tocar debajo del último renglón de un bloque (a lo sumo 3 renglones) y en su ancho sigue ese bloque:
  /// agrega los párrafos que faltan y deja el cursor en el último. false si no hay bloque así.
  bool _followBlockAbove(Offset p) {
    final k = p.dy ~/ kSheetStep;
    TextBlock? best;
    var bestRows = 0, bestGap = double.infinity;
    for (final t in doc.texts.values) {
      if (t.y ~/ kSheetStep != k || t.transformed) continue;
      final line = doc.lineAt(t.y), r = textRect(t, line), gap = p.dy - r.bottom;
      if (gap < 0 || p.dx < t.x - 2 * line || p.dx > t.x + t.w) continue;
      final rows = (gap / line).floor() + 1;
      if (rows > 3 || gap >= bestGap) continue;
      best = t;
      bestRows = rows;
      bestGap = gap;
    }
    final ed = best == null ? null : texts.editor(best.id);
    if (best == null || ed == null) return false;
    ed.appendParagraphs(bestRows);
    showKeyboard();
    _textEdited(best);
    _changed();
    return true;
  }

  /// Un bloque nuevo y vacío en ([x], [y]) (y ya sobre el renglón), con el foco y el teclado.
  void _placeText(double x, double y) {
    final t = TextBlock(
      newId('t'),
      x.roundToDouble(),
      y,
      (doc.nb.canvas ? min(doc.width - x - 30, kW - 60) : kW - x - 30).roundToDouble(),
      '',
    )..z = doc.nextZ();
    _set(() => texts.put(t.id, t));
    texts.editor(t.id)?.focusAt(0, 0);
    showKeyboard();
    _growIfNeeded(y + doc.lineAt(y), right: x + t.w);
    _changed();
  }

  /// El tecladito de la barra: renglón nuevo debajo de lo último que se ve en la hoja visible
  /// (o en el primer renglón de la parte visible si no hay nada).
  void _newTextAtVisible() {
    final k = visibleSheet, sheetTop = k * kSheetStep, line = doc.lineAt(sheetTop + 1);
    if (!doc.isLoadedAt(k)) {
      _requestSync(); // la hoja que se ve todavía se está leyendo
      return;
    }
    final vh = scroll.hasClients ? scroll.position.viewportDimension / scale : 600 / scale;
    final top = scroll.hasClients ? max(0.0, (scroll.offset - kTopPad) / scale) : sheetTop;
    final region = Rect.fromLTRB(
      0,
      max(top, sheetTop),
      doc.width,
      min(top + vh, sheetTop + (doc.nb.canvas ? kSheetStep : kSheetH)),
    );
    double? bottom;
    void see(Rect r) {
      if (r.overlaps(region)) bottom = max(bottom ?? r.bottom, r.bottom);
    }

    for (final s in doc.strokes.values) {
      see(s.bounds);
    }
    for (final t in doc.texts.values) {
      see(textRect(t, doc.lineAt(t.y)));
    }
    for (final it in doc.items.values) {
      see(it.rect);
    }
    // el renglón de abajo de lo último (se sube un renglón menos un pelo: queda en el más cercano hacia abajo)
    var y = bottom != null
        ? doc.snapTextY(bottom! + line - 0.01, floor: true)
        : doc.snapTextY(
            max(region.top + line * .5, sheetTop + topMarginUnits(doc.sheets[k].size) - line) + line - 0.01,
            floor: true,
          );
    if (!doc.nb.canvas && y - sheetTop > kSheetH - line && k < doc.sheetCount - 1) {
      y = doc.snapTextY((k + 1) * kSheetStep + 1, floor: false); // no entra: a la hoja siguiente
    }
    _placeText(marginUnits(doc.sheets[k].size) + 10, y);
    if (scroll.hasClients && y + line > region.bottom) {
      final to = (y * scale + kTopPad - scroll.position.viewportDimension * .4).clamp(
        0.0,
        scroll.position.maxScrollExtent,
      );
      scroll.animateTo(to, duration: const Duration(milliseconds: 300), curve: Curves.easeOutQuart);
    }
  }

  /// Tocar el tecladito estando en modo texto: vuelve a abrir el teclado en el último bloque escrito.
  void _reopenKeyboard() {
    final id = texts.lastEdited;
    if (id != null && doc.texts.containsKey(id)) {
      texts.focusEnd(id);
    } else {
      _newTextAtVisible();
    }
  }

  void _textEdited(TextBlock t) {
    // estimación de renglones (70 letras por renglón) para agregar hojas a tiempo
    var lines = 0;
    for (final p in t.body.paras) {
      lines += 1 + p.length ~/ 70;
    }
    _growIfNeeded(t.y + lines * doc.lineAt(t.y), right: t.x + t.w);
    _saveSoon(t.id, const Duration(milliseconds: 300));
  }

  // ---------------- herramientas ----------------
  void _setTool(Tool t) {
    if (t != Tool.select) _clearSel();
    if (t != Tool.shape) _shape = null;
    if (t != Tool.laser) {
      laser.clear(); // al cambiar de herramienta desaparece toda la estela
      laserTick.value++;
    }
    _set(() => ts.tool = t);
    if (t != Tool.text) FocusScope.of(context).unfocus();
    // por si al abrir la app no había internet: reintenta la bajada del modelo de la letra, en silencio
    if (t == Tool.title) unawaited(handwriting?.ensureModel());
  }
}
