part of 'page_editor.dart';

extension Links on PageEditorState {
  // ---------------- links ----------------
  /// El link elegido si lo único elegido es un link.
  Item? get _singleLink {
    if (sel.strokes.isNotEmpty || sel.texts.isNotEmpty || sel.items.length != 1) return null;
    final it = doc.items[sel.items.first];
    return it != null && it.type == 'link' ? it : null;
  }

  List<({String id, String label})> get _sheetChoices => [
    for (var k = 0; k < doc.sheetCount; k++)
      (
        id: doc.sheets[k].id,
        label: doc.sheets[k].title.isEmpty
            ? context.l10n.sheetLabel(k + 1)
            : context.l10n.sheetLabelTitled(k + 1, doc.sheets[k].title),
      ),
  ];

  Future<String?> _askLink([String initial = '']) => showLinkDialog(
    context,
    initial: initial,
    sheets: _sheetChoices,
    notebooks: [for (final n in widget.linkNotebooks) (id: n.id, label: n.name)],
  );

  /// "Link" del menú de la selección: una zona de link sobre lo elegido (arriba de todo, con deshacer).
  Future<void> _linkSel() async {
    final r0 = sel.contentRect(doc);
    if (r0 == null) return;
    final dest = await _askLink();
    final r = sel.contentRect(doc) ?? r0;
    if (dest == null || !mounted) return;
    final pad = _loadedAt(r.top - 4) && _loadedAt(r.bottom + 4) ? 4.0 : 0.0;
    final it = Item(newId('i'), 'link', r.left - pad, r.top - pad, r.width + 2 * pad, r.height + 2 * pad, text: dest)
      ..z = doc.nextZ();
    doc.items[it.id] = it;
    _pushUndo(EditAction(doc, itemBefore: absent([it.id]), itemAfter: {it.id: it.copy()}));
    _changed();
    liveTick.value++;
  }

  /// "Editar link": cambia a dónde lleva el link elegido (con deshacer).
  Future<void> _editLinkSel() async {
    final it = _singleLink;
    if (it == null) return;
    final before = it.copy();
    final dest = await _askLink(it.text);
    if (dest == null || !mounted || dest == before.text || !doc.items.containsKey(it.id)) return;
    it.text = dest;
    doc.markDirtyElement(it);
    _pushUndo(EditAction(doc, itemBefore: {it.id: before}, itemAfter: {it.id: it.copy()}));
    _changed();
    liveTick.value++;
  }

  /// El Item (link o PDF) de z más alta bajo [p] si es un link; null si no hay o lo de arriba es otra cosa.
  Item? _topItemAt(Offset p) {
    Item? best;
    for (final it in doc.items.values) {
      if (it.rect.contains(p) && (best == null || it.z > best.z)) best = it;
    }
    return best;
  }

  Item? _linkItemAt(Offset p) {
    final it = _topItemAt(p);
    return it != null && it.type == 'link' && parseLink(it.text) != null ? it : null;
  }

  /// Toque corto del dedo en [global]: abre el link que haya ahí. true si lo tomó (el toque no elige nada).
  /// [fallback]: qué hacer si era un PDF y no había link en ese punto (se sabe recién al leer sus links).
  bool _linkTapGlobal(Offset global, {VoidCallback? fallback}) {
    if (!mounted) return false;
    final box = _sheetKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return false;
    final local = box.globalToLocal(global);
    if (!(Offset.zero & box.size).contains(local)) return false;
    return _linkTapAt(_toPage(local), fallback: fallback);
  }

  bool _linkTapAt(Offset p, {VoidCallback? fallback}) {
    if (ts.tool == Tool.select || (ts.tool == Tool.text && texts.anyFocused) || !_loadedAt(p.dy)) return false;
    final it = _topItemAt(p);
    if (it == null) return false;
    if (it.type == 'link') {
      final t = parseLink(it.text);
      if (t == null) return false;
      widget.onOpenLink?.call(t);
      return true;
    }
    if (it.type == 'pdf' && it.file != null && widget.onOpenLink != null) {
      unawaited(_pdfLinkTap(it, p, fallback));
      return true;
    }
    return false;
  }

  /// Toque sobre una página de PDF importada: abre el link del PDF que haya en ese punto (si no, [fallback]).
  Future<void> _pdfLinkTap(Item it, Offset p, VoidCallback? fallback) async {
    final f = widget.store.media(it.file!);
    LinkTarget? target;
    var missing = false;
    try {
      final sizes = await pdfPages.pageSizes(f);
      if (it.page < sizes.length) {
        final pt = pdfPointFor(it, p, sizes[it.page]);
        final links = pt == null ? const <PdfLink>[] : await pdfPages.links(f, it.page);
        PdfLink? hit;
        for (final l in links) {
          if (l.rects.any((r) => r.containsXy(pt!.dx, pt.dy, margin: 4))) {
            hit = l;
            break;
          }
        }
        final dest = hit?.dest, url = hit?.url;
        if (url != null && (url.scheme == 'http' || url.scheme == 'https' || url.scheme == 'mailto')) {
          target = LinkWeb(url);
        } else if (dest != null) {
          final id = await _sheetOfPdfPage(it.file!, dest.pageNumber - 1);
          if (id == null) {
            missing = true;
          } else {
            target = LinkSheet(id);
          }
        }
      }
    } catch (e) {
      Log.w('editor', 'no se pudo leer el link del PDF', e);
    }
    if (!mounted) return;
    if (target != null) {
      widget.onOpenLink?.call(target);
    } else if (missing) {
      snack(context, context.l10n.editorLinkMissingPage);
    } else {
      fallback?.call();
    }
  }

  /// El id de la hoja de la sección abierta que muestra la página [page] (desde 0) del PDF [file]; null si no está.
  /// Mira las hojas cargadas; si no, prueba la que le toca según otra página del mismo PDF; si no, lee las demás de disco.
  Future<String?> _sheetOfPdfPage(String file, int page) async {
    bool match(Item i) => i.type == 'pdf' && i.file == file && i.page == page;
    Item? anchor;
    for (final it in doc.items.values) {
      if (match(it)) return doc.sheets[doc.sheetOfElement(it)].id;
      if (anchor == null && it.type == 'pdf' && it.file == file) anchor = it;
    }
    Future<bool> has(SheetMeta m) async =>
        !doc.isLoaded(m.id) && (await widget.store.readSheetContent(doc.nb, m)).items.any(match);
    final tried = <String>{};
    if (anchor != null) {
      final k = doc.sheetOfElement(anchor) + page - anchor.page;
      if (k >= 0 && k < doc.sheetCount) {
        tried.add(doc.sheets[k].id);
        if (await has(doc.sheets[k])) return doc.sheets[k].id;
      }
    }
    for (final m in doc.sheets) {
      if (!tried.contains(m.id) && await has(m)) return m.id;
    }
    return null;
  }

  /// Pega copias (con ids nuevos) corridas [d] y las deja seleccionadas.
  void _insert(List<Stroke> strokes, List<TextBlock> textBlocks, Offset d, List<Item> items) {
    // el destino tiene que estar cargado: si no, se carga y se vuelve a intentar
    final target = {
      for (final s in strokes) doc.sheetOfY(s.bounds.top + d.dy),
      for (final t in textBlocks) doc.sheetOfY(max(0.0, t.y + d.dy)),
      for (final it in items) doc.sheetOfY(it.y + d.dy),
    };
    if (target.any((k) => !doc.isLoadedAt(k))) {
      loader.whenLoaded([for (final k in target) doc.sheets[k].id], () => _insert(strokes, textBlocks, d, items));
      return;
    }
    final newStrokes = [for (final s in strokes) s.moved(d, id: newId('s'))];
    final newItems = [for (final it in items) it.copy(id: newId('i'), d: d)];
    final newTexts = [
      for (final t in textBlocks)
        t.copy(id: newId('t'), d: Offset((t.x + d.dx).clamp(0.0, doc.width - 60) - t.x, max(0.0, t.y + d.dy) - t.y)),
    ];
    // las copias quedan arriba de todo, en el mismo orden que tenían entre sí
    doc.stackOnTop([...newStrokes, ...newTexts, ...newItems]);
    for (final it in newItems) {
      doc.items[it.id] = it;
    }
    for (final s in newStrokes) {
      doc.strokes[s.id] = s;
    }
    for (final t in newTexts) {
      texts.put(t.id, t);
    }
    _pushUndo(
      EditAction(
        doc,
        added: newStrokes,
        textBefore: absent(newTexts.map((t) => t.id)),
        textAfter: {for (final t in newTexts) t.id: t.copy()},
        itemBefore: absent(newItems.map((it) => it.id)),
        itemAfter: {for (final it in newItems) it.id: it.copy()},
      ),
    );
    if (ts.tool != Tool.select) _setTool(Tool.select);
    sel.replace(
      strokes: newStrokes.map((s) => s.id),
      texts: newTexts.map((t) => t.id),
      items: newItems.map((it) => it.id),
    );
    final r = sel.bounds(doc);
    if (r != null) _growIfNeeded(r.bottom, right: r.right);
    _changed();
    _set(() {});
  }

  /// Menú "Orden": mueve la selección en el orden de dibujo (con deshacer).
  void _reorderSel(ZMove m) {
    final ch = doc.reorder(sel.allIds, m, _rectOf);
    if (ch == null) return;
    _pushUndo(EditAction(doc, zBefore: ch.before, zAfter: ch.after)); // el cambio de z ya avisó a sus hojas
    liveTick.value++;
    _changed();
  }

  Rect _rectOf(Layered e) => switch (e) {
    Stroke s => s.bounds,
    Item it => it.rect,
    TextBlock t => textRect(t, doc.lineAt(t.y)),
    _ => Rect.zero,
  };

  void _duplicateSel() => _insert(sel.strokesOf(doc), sel.textsOf(doc), const Offset(30, 30), sel.itemsOf(doc));

  /// Pegar desde el menú de la hoja: la esquina de lo copiado va a [p].
  void _pasteAt(Offset p) {
    final c = ts.clipboard;
    final r = clipboardBounds(c);
    if (r == null) return;
    _insert(c.strokes, c.texts, p - r.topLeft, c.items);
  }

  /// Pega la imagen del portapapeles del sistema en [p] (con [center], el centro de la imagen va a [p]; si no, su esquina).
  Future<void> _pasteImageAt(Offset p, {bool center = false}) async {
    var bytes = await SystemClipboard.readImage();
    if (bytes == null || !mounted) return;
    ui.Image img;
    try {
      img = await decodeImage(bytes);
    } catch (_) {
      // imagen ilegible: no se pega nada
      return;
    }
    var ext = imageExt(bytes);
    if (img.width > 2400 || ext == null) {
      // muy ancha u otro formato: se recodifica a PNG (con tope de 2400 de ancho)
      final big = img.width > 2400;
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: big ? 2400 : null);
      final f = (await codec.getNextFrame()).image;
      codec.dispose();
      final data = await f.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      img = f;
      if (data == null) {
        img.dispose();
        return;
      }
      bytes = data.buffer.asUint8List();
      ext = 'png';
    }
    final w = min(560.0, doc.width - 40), h = w * img.height / img.width;
    img.dispose();
    final name = await widget.store.addMedia(bytes, ext);
    if (!mounted) return;
    final x = max(0.0, min(center ? p.dx - w / 2 : p.dx, doc.width - w));
    final y = max(0.0, center ? p.dy - h / 2 : p.dy);
    _insert([], [], Offset(x, y), [Item(newId('i'), 'image', 0, 0, w, h, file: name)]);
  }

  /// Ctrl+V: la imagen del sistema si hay; si no, lo copiado en la app. Va al puntero (si está sobre la hoja) o al centro de lo visible.
  Future<void> pasteFromKeyboard() async {
    if (widget.readOnly) return;
    final img = await SystemClipboard.hasImage();
    if (!mounted) return;
    final h = _hover;
    final p = h != null && _viewRect.contains(h) ? h : viewCenter; // mouse que quedó fuera de lo visible: al centro
    if (img) return _pasteImageAt(p, center: true);
    if (!ts.clipboard.isEmpty) _pasteAt(p);
  }
}
