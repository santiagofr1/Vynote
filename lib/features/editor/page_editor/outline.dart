part of 'page_editor.dart';

extension OutlineActions on PageEditorState {
  // ---------------- índice ----------------
  /// El índice del cuaderno armado (lo usa la capa en vivo con la herramienta Título); null = hay que rehacerlo.

  /// Los títulos cambiaron desde afuera (el panel del índice): se rehace la numeración y se repinta.
  void headingsChanged() {
    _outline = null;
    liveTick.value++;
  }

  /// Marca [strokes], [texts] e [items] como un título del índice: pregunta el nombre y el nivel y lo agrega a su hoja.
  Future<void> _markHeading(List<Stroke> strokes, List<TextBlock> texts, List<Item> items) async {
    final tops = [for (final s in strokes) s.bounds.top, for (final t in texts) t.y, for (final i in items) i.y];
    if (tops.isEmpty) return;
    var initial = '';
    Future<String?>? recognizing;
    var downloading = false;
    if (texts.isNotEmpty) {
      final first = (List.of(texts)..sort((a, b) => a.y.compareTo(b.y))).first;
      initial = first.text.split('\n').map((l) => l.trim()).firstWhere((l) => l.isNotEmpty, orElse: () => '');
      if (initial.length > 120) initial = initial.substring(0, 120);
    } else if (strokes.isNotEmpty && HandwritingScope.of(context) != null) {
      final hw = HandwritingScope.of(context)!;
      downloading = !await hw.isModelReady();
      if (!mounted) return;
      recognizing = hw.recognize(strokes);
    }
    await _addHeading(
      tops.reduce(min),
      [for (final s in strokes) s.id, for (final t in texts) t.id, for (final it in items) it.id],
      initial: initial,
      recognizing: recognizing,
      downloading: downloading,
    );
  }

  /// Marca como título el tramo [s, e] (posiciones del texto) del bloque [ed]: los párrafos que toca quedan atados al título y
  /// el nombre sugerido es el texto elegido. Al cerrar el diálogo (con o sin título) vuelve a quedar elegido el tramo.
  Future<void> _markTextRange(BlockEditor ed, int s, int e) async {
    final t = ed.block, body = ed.body;
    final pa = body.locate(s).para;
    var pb = body.locate(e).para;
    if (pb > pa && body.locate(e).offset == 0) pb--; // si el tramo termina justo al empezar un párrafo, ese no cuenta
    final rects = layoutBlock(t, doc.lineAt(t.y)).paras;
    Rect? box;
    for (var i = pa; i <= pb && i < rects.length; i++) {
      box = box == null ? rects[i] : box.expandToInclude(rects[i]);
    }
    if (box == null) return;
    var initial = body.plainText.substring(s, e).replaceAll(RegExp(r'\s*\n\s*'), ' ').trim();
    if (initial.length > 120) initial = initial.substring(0, 120);
    final hadFocus = ed.hasFocus;
    await _addHeading(t.y + box.top, [t.id], initial: initial, box: box);
    final cur = texts.editor(t.id);
    if (cur == null || !mounted || !doc.texts.containsKey(t.id)) return;
    if (hadFocus) {
      cur.restoreSelection(s, e);
    } else {
      texts.selectRange(t.id, s, e);
    }
  }

  /// Marca como título los párrafos de un texto escrito que toca [band] (un toque o un recuadro sobre un renglón): el
  /// título queda atado a esos párrafos dentro del bloque, aunque el bloque sea largo (#64). false si no hay ninguno.
  bool _markTextParas(Rect band) {
    final tap = band.longestSide * scale < 6;
    TextBlock? best;
    Rect? bestBox;
    var bestText = '', bestScore = 0.0;
    for (final t in doc.texts.values) {
      if (t.transformed || t.text.trim().isEmpty) continue;
      final rects = layoutBlock(t, doc.lineAt(t.y)).paras;
      Rect? box;
      final words = <String>[];
      var score = 0.0;
      for (var i = 0; i < rects.length && i < t.body.paras.length; i++) {
        final r = rects[i], g = r.shift(Offset(t.x, t.y));
        final text = t.body.paras[i].text.trim();
        if (text.isEmpty) continue;
        final double hit;
        if (tap) {
          hit = g.contains(band.center) ? 1 : 0;
        } else {
          final c = g.intersect(band);
          // el recuadro tiene que tapar al menos la mitad del alto del renglón (no rozarlo)
          hit = c.width > 0 && c.height >= min(g.height, band.height) * .5 ? c.width * c.height : 0;
        }
        if (hit <= 0) continue;
        box = box == null ? r : box.expandToInclude(r);
        words.add(text);
        score += hit;
      }
      if (box != null && score > bestScore) {
        best = t;
        bestBox = box;
        bestText = words.join(' ');
        bestScore = score;
      }
    }
    if (best == null || bestBox == null) return false;
    final initial = bestText.length > 120 ? bestText.substring(0, 120) : bestText;
    unawaited(_addHeading(best.y + bestBox.top, [best.id], initial: initial, box: bestBox));
    return true;
  }

  /// Marca un renglón impreso de la página de PDF [it] (el recuadro [band]): el título sugerido es el texto del PDF ahí.
  Future<void> _markPdfHeading(Item it, Rect band) async {
    final zone = band.intersect(it.rect);
    if (zone.right <= zone.left || zone.bottom <= zone.top) return;
    if (it.file == null) return;
    var initial = '';
    final f = widget.store.media(it.file!);
    final sizes = await pdfPages.pageSizes(f);
    if (!mounted) return;
    if (it.page >= 0 && it.page < sizes.length) {
      final r = pdfRectFor(it, zone, sizes[it.page]);
      if (r != null) {
        initial = await pdfPages.textIn(f, it.page, r.left, r.top, r.right, r.bottom);
        if (!mounted) return;
        if (initial.length > 120) initial = initial.substring(0, 120);
      }
    }
    await _addHeading(zone.top, [it.id], initial: initial, box: zone.shift(-it.rect.topLeft));
  }

  /// Pregunta nombre y nivel de un título cuyo borde de arriba está en [top] (global) y lo agrega a su hoja.
  Future<void> _addHeading(
    double top,
    List<String> ids, {
    String initial = '',
    Future<String?>? recognizing,
    bool downloading = false,
    Rect? box,
  }) async {
    final k = doc.sheetOfY(top);
    if (!doc.isLoadedAt(k)) return;
    final sheetId = doc.sheets[k].id, local = top - k * kSheetStep;
    // nivel del título anterior (en la misma sección)
    var level = 1;
    for (final e in buildOutline(doc.nb)) {
      if (e.sectionId != doc.nb.activeSection.id) continue;
      if (e.sheet < k || (e.sheet == k && e.y < local)) level = e.level;
    }
    final r = await showHeadingDialog(
      context,
      initialTitle: initial,
      initialLevel: level,
      recognizing: recognizing,
      downloading: downloading,
    );
    if (r == null || !mounted) return;
    final i = doc.indexOfSheet(sheetId); // pudo moverse mientras se escribía
    if (i < 0) return;
    final m = doc.sheets[i];
    m.heads.add(Heading(newId('h'), level: r.level, title: r.title, y: local, ids: ids, box: box));
    m.updated = DateTime.now().millisecondsSinceEpoch;
    syncHeadings(doc);
    _outline = null;
    liveTick.value++;
    widget.onHeadingsChanged?.call();
    _changed();
  }

  /// Lleva la vista a un texto o elemento y lo deja seleccionado (búsqueda).
  void reveal(String id) {
    final t = doc.texts[id], it = doc.items[id];
    final y = t?.y ?? it?.y;
    if (y == null) return;
    _setTool(Tool.select);
    _set(() => sel.replace(texts: [if (t != null) id], items: [if (it != null) id]));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (vp.scroll.hasClients) {
        _animateToTarget((docY: y, px: -_kScrollTargetLead), kScrollToAnim);
      }
    });
    liveTick.value++;
  }

  /// Después de cambiar fondo/papel desde afuera.
  void refresh() {
    _set(() {});
    _touchAll();
  }
}
