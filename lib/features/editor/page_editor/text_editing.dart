part of 'page_editor.dart';

extension TextEditing on PageEditorState {
  // ---------------- texto ----------------
  void _removeText(String id) {
    if (!mounted) return;
    _set(() => texts.put(id, null));
    _changed();
  }

  /// Los textos de las hojas cargadas pasan al modelo de flujo (ver [_convertFlow]).
  void _convertAll() {
    for (var k = 0; k < doc.sheets.length; k++) {
      _convertFlow(k);
    }
  }

  /// Pasa al modelo de flujo los textos de la hoja [k]: un solo bloque de margen a margen (ver [mergeSheetFlow]). No entra
  /// al historial de deshacer. Se llama al cargar, así que el aviso de que cambió algo se da recién después del cuadro.
  void _convertFlow(int k) {
    if (doc.nb.canvas || widget.readOnly || k < 0 || k >= doc.sheets.length || !doc.isLoadedAt(k)) return;
    final m = doc.sheets[k];
    final r = mergeSheetFlow(
      [
        for (final t in doc.texts.values)
          if (!t.transformed && doc.sheetOfY(t.y) == k) t,
      ],
      line: doc.lineAt(k * kSheetStep + 1),
      size: m.size,
      heads: m.heads,
      sheetTop: k * kSheetStep,
    );
    if (r == null) {
      // ya era un solo flujo, pero puede pasarse del final de la hoja (cuadernos viejos): lo que sobra sigue en la siguiente (#53)
      for (final t in doc.texts.values.toList()) {
        if (!t.transformed && doc.sheetOfY(t.y) == k) _flowSoon(t.id);
      }
      return;
    }
    for (final id in r.removed) {
      final old = doc.texts[id];
      if (old != null) doc.markDirtyElement(old);
      texts.put(id, null);
    }
    final merged = r.merged;
    if (merged != null) {
      final old = doc.texts[merged.id];
      if (old != null) doc.markDirtyElement(old);
      doc.markDirtyElement(merged);
      texts.put(merged.id, merged);
    }
    m.updated = DateTime.now().millisecondsSinceEpoch;
    syncHeadings(doc);
    _outline = null;
    void notify() {
      if (!mounted) return;
      widget.onHeadingsChanged?.call();
      _changed();
      _set(() {});
      liveTick.value++;
    }

    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.idle) {
      notify();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => notify());
    }
    if (merged != null) _flowSoon(merged.id);
  }

  void _tapPage(TapUpDetails d) {
    if (ts.tool != Tool.text) return;
    // el mismo clic que puso una nota (#68), o el que eligió una nota por su agarradera (#69): ya está resuelto
    final placed = _placedAt;
    if (placed != null && DateTime.now().difference(placed) < const Duration(milliseconds: 500)) return;
    if (_stickyGripAt(_toPage(d.localPosition)) != null) return;
    // en el lienzo, el primer toque afuera solo cierra el texto; en las hojas el texto es un flujo y el toque sigue
    if (doc.nb.canvas && texts.anyFocused) {
      FocusScope.of(context).unfocus();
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
      loader.request();
      return;
    }
    final x = p.dx.clamp(4.0, doc.width - 40);
    var y = doc.snapTextY(p.dy, floor: true); // el renglón de esa hoja (puede ser uno virtual, arriba del primero)
    // pasa a la hoja siguiente solo si el renglón no entra en esta (o cae en el espacio entre hojas)
    if (!doc.nb.canvas && y % kSheetStep + doc.lineAt(y) > kSheetH && y ~/ kSheetStep < doc.sheetCount - 1) {
      y = doc.snapTextY((y ~/ kSheetStep + 1) * kSheetStep, floor: true);
    }
    if (!doc.nb.canvas) return _flowTap(p, y);
    if (_followBlockAbove(p)) return;
    _placeText(x.toDouble(), y);
  }

  /// El bloque de flujo de la hoja [k] más cercano a la altura [py]: el de más abajo que empieza arriba de [py], o si
  /// ninguno, el primero de abajo. null si la hoja no tiene.
  TextBlock? _flowBlockOf(int k, double py) {
    final size = doc.sheets[k].size;
    TextBlock? above, below;
    for (final t in doc.texts.values) {
      if (doc.sheetOfY(t.y) != k || !isFlowBlock(t, size)) continue;
      if (t.y <= py) {
        if (above == null || t.y > above.y) above = t;
      } else if (below == null || t.y < below.y) {
        below = t;
      }
    }
    return above ?? below;
  }

  /// Un toque en modo texto de una hoja, como en Word: debajo del texto agrega renglones vacíos hasta ahí ("hacer clic y
  /// escribir"), arriba de todo agrega renglones arriba y en el margen del texto pone el cursor ahí. [y] es el renglón
  /// tocado (ya en la hoja que corresponde).
  void _flowTap(Offset p, double y) {
    final k = doc.sheetOfY(y);
    if (!doc.isLoadedAt(k)) {
      loader.request();
      return;
    }
    final size = doc.sheets[k].size;
    final flow = _flowBlockOf(k, p.dy);
    final ed = flow == null ? null : texts.editor(flow.id);
    if (flow == null || ed == null) {
      _placeText(flowLeft(size), y);
      return;
    }
    final line = doc.lineAt(flow.y), r = textRect(flow, line);
    if (p.dy >= r.bottom) {
      ed.appendParagraphs(((p.dy - r.bottom) / line).floor() + 1);
      showKeyboard();
      _textEdited(flow);
      _changed();
      return;
    }
    if (p.dy < flow.y) {
      final n = ((flow.y - y) / line).round();
      if (n > 0) {
        ed.prependParagraphs(n);
        _set(() {
          doc.markDirtyElement(flow);
          flow.y = y;
          doc.markDirtyElement(flow);
          texts.put(flow.id, flow);
          // las zonas de los títulos son relativas a la esquina del bloque, que subió n renglones
          for (final h in doc.sheets[k].heads) {
            final b = h.box;
            if (b != null && h.ids.contains(flow.id)) h.box = b.shift(Offset(0, n * line));
          }
        });
        showKeyboard();
        _textEdited(flow);
        _changed();
        return;
      }
    }
    ed.focusAtGlobal(_globalOfPage(p));
    showKeyboard();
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
    // en las hojas el texto es un flujo de margen a margen; en el lienzo, de donde se hizo clic
    final size = doc.sizeAt(y);
    final left = flowLeft(size);
    final t = TextBlock(
      newId('t'),
      doc.nb.canvas ? x.roundToDouble() : left,
      y,
      doc.nb.canvas ? min(doc.width - x - 30, kW - 60).roundToDouble() : flowWidth(size),
      '',
    )..z = doc.nextZ();
    _set(() => texts.put(t.id, t));
    texts.editor(t.id)?.focusAt(0, 0);
    showKeyboard();
    _growIfNeeded(y + doc.lineAt(y), right: t.x + t.w);
    _changed();
  }

  /// El tecladito de la barra: renglón nuevo debajo de lo último que se ve en la hoja visible
  /// (o en el primer renglón de la parte visible si no hay nada).
  void _newTextAtVisible() {
    final k = visibleSheet, sheetTop = k * kSheetStep, line = doc.lineAt(sheetTop + 1);
    if (!doc.isLoadedAt(k)) {
      loader.request(); // la hoja que se ve todavía se está leyendo
      return;
    }
    final vh = vp.scroll.hasClients ? vp.scroll.position.viewportDimension / scale : 600 / scale;
    final top = vp.scroll.hasClients ? max(0.0, (vp.scroll.offset - kTopPad) / scale) : sheetTop;
    final region = Rect.fromLTRB(
      0,
      max(top, sheetTop),
      doc.width,
      min(top + vh, sheetTop + (doc.nb.canvas ? kSheetStep : kSheetH)),
    );
    if (!doc.nb.canvas) {
      // la hoja ya tiene su texto: el cursor va al final, como en Word
      final flow = _flowBlockOf(k, sheetTop + kSheetH);
      if (flow != null && texts.editor(flow.id) != null) {
        texts.focusEnd(flow.id);
        if (vp.scroll.hasClients) {
          final end = textRect(flow, doc.lineAt(flow.y)).bottom * scale + kTopPad, vh = vp.scroll.position.viewportDimension;
          if (end > vp.scroll.offset + vh || end < vp.scroll.offset) {
            vp.scroll.animateTo(
              (end - vh * .6).clamp(0.0, vp.scroll.position.maxScrollExtent),
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOutQuart,
            );
          }
        }
        return;
      }
    }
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
    _placeText(flowLeft(doc.sheets[k].size), y);
    if (vp.scroll.hasClients && y + line > region.bottom) {
      final to = (y * scale + kTopPad - vp.scroll.position.viewportDimension * .4).clamp(
        0.0,
        vp.scroll.position.maxScrollExtent,
      );
      vp.scroll.animateTo(to, duration: const Duration(milliseconds: 300), curve: Curves.easeOutQuart);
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
    _flowSoon(t.id);
  }

  /// El texto sigue en la hoja siguiente al llegar al final de la hoja, como en un procesador de texto (#53, #57). Se mira después del cuadro: el modelo no se cambia en medio de una edición del campo.
  void _flowSoon(String id) {
    if (doc.nb.canvas || !_flowPending.add(id)) return;
    // después del cuadro y de la microtarea en la que el campo toma el foco (Enter o pegar varios párrafos lo mueven)
    WidgetsBinding.instance.addPostFrameCallback((_) => scheduleMicrotask(() => _flowNow(id)));
  }

  void _flowNow(String id) {
    _flowPending.remove(id);
    if (!mounted) return;
    final ed = texts.editor(id);
    final caret = ed != null && ed.hasFocus ? ed.globalSel.$2 : null;
    final to = _flowText(id, caret);
    if (to == null) return;
    _changed();
    _set(() {});
    liveTick.value++;
    if (caret == null || to.$2 < 0) return;
    // el cursor va a donde quedó lo que se estaba escribiendo (los campos nuevos se arman en el próximo cuadro;
    // focusAt pone el cursor después de ese cuadro)
    final e = texts.editor(to.$1);
    if (e == null) return;
    final l = e.body.locate(to.$2);
    e.focusAt(l.para, l.offset);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scrollToText(to.$1);
    });
  }

  /// Pasa a la hoja siguiente lo que no entra del bloque [id]: a un bloque al principio de esa hoja (el que ya está
  /// ahí, o uno nuevo con el mismo ancho); si no hay hoja se agrega. Sigue con ese bloque si a él tampoco le entra.
  /// [caret]: posición global del cursor en [id]. Devuelve (bloque, posición) donde queda el cursor (-1 sin cursor),
  /// o null si no cambió nada.
  (String, int)? _flowText(String id, int? caret) {
    final t = doc.texts[id];
    if (t == null || t.transformed) return null;
    final k = doc.sheetOfY(t.y), line = doc.lineAt(t.y);
    final limit = k * kSheetStep + kSheetH - bottomMarginUnits(doc.sheets[k].size);
    final cut = overflowCut(t, line, limit - t.y);
    if (cut == null) return null;
    if (k + 1 >= doc.sheetCount) {
      _set(doc.addSheet); // no hay hoja siguiente: se agrega
      _sheetAddedAtEnd();
    }
    final next = doc.sheets[k + 1], nextTop = (k + 1) * kSheetStep;
    if (!doc.isLoadedAt(k + 1)) {
      loader.whenLoaded([next.id], () => _flowSoon(id)); // hay que ver qué tiene esa hoja antes
      return null;
    }
    final startY = doc.snapTextY(nextTop + topMarginUnits(next.size) - 0.01, floor: true);
    // el flujo que ya tiene la hoja siguiente: el de más arriba. En los cuadernos viejos puede empezar más abajo del
    // margen de arriba; entonces lo que sigue se le antepone y el bloque sube al principio de la hoja (#53)
    TextBlock? cont;
    for (final o in doc.texts.values) {
      if (o.id == id || o.transformed || (o.x - t.x).abs() >= 1 || doc.sheetOfY(o.y) != k + 1) continue;
      if (o.y < startY - 1) continue;
      if (cont == null || o.y < cont.y) cont = o;
    }
    final cutG = t.body.globalOf(cut.$1, cut.$2);
    final (head, tail) = t.body.splitAt(cut.$1, cut.$2);
    final String nextId; // el bloque de la hoja siguiente, que puede seguir pasándose
    int? nextCaret; // el cursor, si quedó en él
    if (cutG == 0 && cont == null) {
      // no entra ni el primer renglón: el bloque entero pasa a la hoja siguiente
      doc.markDirtyElement(t);
      final moved = t.copy(d: Offset(0, startY - t.y));
      doc.markDirtyElement(moved);
      texts.put(id, moved);
      _moveHeads(t, null, null, moved, 0, t.body.paras.length, k);
      nextId = id;
      nextCaret = caret;
    } else {
      final c = cont != null
          ? (cont.copy(d: Offset(0, startY - cont.y))..body = tail.followedBy(cont.body))
          : (TextBlock(newId('t'), t.x, startY, t.w, '', body: tail)..z = doc.nextZ());
      if (cont != null) doc.markDirtyElement(cont);
      doc.markDirtyElement(c);
      texts.put(c.id, c);
      doc.markDirtyElement(t);
      final headBlock = cutG == 0 ? null : (t.copy()..body = head); // sin nada antes del corte, el bloque se va
      texts.put(id, headBlock);
      _moveHeads(t, headBlock, cont, c, cut.$1, tail.paras.length, k);
      nextId = c.id;
      if (caret != null && caret >= cutG) nextCaret = caret - cutG;
    }
    final more = _flowText(nextId, nextCaret);
    if (nextCaret != null) return more ?? (nextId, nextCaret);
    return (id, caret ?? -1); // el cursor (si había) quedó en lo que entra de [id]
  }

  /// Acomoda los títulos del índice después de pasar [next] (lo que no entra de [before]) a la hoja siguiente a [k] (#53).
  void _moveHeads(TextBlock before, TextBlock? head, TextBlock? cont, TextBlock next, int cutPara, int tailParas, int k) {
    final from = doc.sheets[k], to = doc.sheets[k + 1];
    if (from.heads.isEmpty && to.heads.isEmpty) return;
    remapHeadsAfterOverflow(
      fromHeads: from.heads,
      toHeads: to.heads,
      before: before,
      head: head,
      contBefore: cont,
      next: next,
      cutPara: cutPara,
      tailParas: tailParas,
      line: doc.lineAt(before.y),
      toLine: doc.lineAt(next.y),
      fromSheetTop: k * kSheetStep,
      toSheetTop: (k + 1) * kSheetStep,
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    from.updated = to.updated = now;
    _outline = null;
    widget.onHeadingsChanged?.call();
  }

  /// Lleva el scroll para que se vea el principio del bloque [id] si quedó fuera de la vista.
  void _scrollToText(String id) {
    final t = doc.texts[id];
    if (t == null || !vp.scroll.hasClients) return;
    final top = t.y * scale + kTopPad, vh = vp.scroll.position.viewportDimension;
    if (top >= vp.scroll.offset && top + doc.lineAt(t.y) * scale <= vp.scroll.offset + vh) return;
    final to = (top - vh * .2).clamp(0.0, vp.scroll.position.maxScrollExtent);
    vp.scroll.animateTo(to, duration: const Duration(milliseconds: 300), curve: Curves.easeOutQuart);
  }

  /// Con Seleccionar, una banda sobre el texto de una hoja elige el tramo que cubre: del carácter de su esquina de arriba a
  /// la izquierda al de abajo a la derecha (sin foco ni teclado). Se toma el bloque que más se superpone con la banda.
  void _selectTextRange(Rect band) {
    TextBlock? best;
    Rect? bestRect;
    var bestArea = 0.0;
    for (final t in doc.texts.values) {
      if (!isFlowBlock(t, doc.sizeAt(t.y)) || texts.editor(t.id) == null) continue;
      final r = textRect(t, doc.lineAt(t.y)), c = r.intersect(band);
      final area = c.width > 0 && c.height > 0 ? c.width * c.height : 0.0;
      if (area > bestArea) {
        best = t;
        bestRect = r;
        bestArea = area;
      }
    }
    final t = best, r = bestRect, ed = t == null ? null : texts.editor(t.id);
    if (t == null || r == null || ed == null) return;
    final a = band.top <= r.top ? 0 : ed.positionAtGlobal(_globalOfPage(band.topLeft));
    final b = band.bottom >= r.bottom ? ed.body.length : ed.positionAtGlobal(_globalOfPage(band.bottomRight));
    if (a < b) texts.selectRange(t.id, a, b);
  }

  // ---------------- herramientas ----------------
  void _setTool(Tool t) {
    if (_placing != null) cancelPlace();
    if (t != Tool.select) _clearSel();
    if (t != Tool.shape) _shape = null;
    if (t != Tool.laser) {
      laser.clear(); // al cambiar de herramienta desaparece toda la estela
      laserTick.value++;
    }
    _set(() => ts.tool = t);
    if (t != Tool.text) FocusScope.of(context).unfocus();
    // por si al abrir la app no había internet: reintenta la bajada del modelo de la letra, en silencio
    if (t == Tool.title) unawaited(HandwritingScope.of(context)?.ensureModel());
  }
}
