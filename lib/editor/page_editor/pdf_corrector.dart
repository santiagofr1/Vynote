part of '../page_editor.dart';

extension PdfCorrector on PageEditorState {
  // ---- corrector: la goma sobre un PDF importado ----

  /// El PDF (el de z más alta) que contiene [p], o null.
  Item? _pdfAt(Offset p) {
    Item? best;
    for (final it in doc.items.values) {
      if (it.type != 'pdf' || it.file == null || !it.rect.contains(p)) continue;
      if (best == null || it.z > best.z) best = it;
    }
    return best;
  }

  void _endCover() {
    _coverItem = null;
    _cover = null;
    _coverColored = false;
  }

  void _startCover(Item pdf, Offset p) {
    final r = ts.eraserRadius;
    final c = _cover = Stroke(newId('s'), kCoverTip, '#ffffff', 2 * r, [], 1);
    _coverItem = pdf;
    _coverColored = false;
    _coverAdd(p);
    final path = widget.store.media(pdf.file!).path;
    unawaited(pdfCoverColor(pdf, p, r, path).then((argb) => _coverColorArrived(c.id, argb), onError: (_) {}));
  }

  /// Suma [p] (recortado al PDF) al corrector en curso.
  void _coverAdd(Offset p) {
    final c = _cover, it = _coverItem;
    if (c == null || it == null) return;
    final q = Offset(p.dx.clamp(it.x, it.x + it.w), p.dy.clamp(it.y, it.y + it.h));
    appendInkPoint(c, q, .5);
  }

  /// Mismo corrector con otro color (el color de un trazo es final).
  Stroke _recolored(Stroke s, String hex) => Stroke(s.id, s.k, hex, s.w, s.pts, s.o, null, s.fill)..z = s.z;

  void _coverColorArrived(String id, int argb) {
    if (!mounted) return;
    final hex = hexOfColor(Color(argb));
    final cur = _cover;
    if (cur != null && cur.id == id) {
      _coverColored = true;
      _cover = _recolored(cur, hex);
      liveTick.value++;
      return;
    }
    final pending = _pendingCovers.remove(id);
    if (pending == null) return;
    final (act, old) = pending;
    final fin = _recolored(old, hex);
    act.mapAdded(id, (local) => _recolored(local, hex)); // deshacer/rehacer usan el trazo final
    if (identical(doc.strokes[id], old)) {
      doc.strokes[id] = fin;
      doc.markDirtyElement(fin);
      _changed();
    }
  }

  /// Suelta el gesto: el corrector pasa a la página junto con la tinta que se llevó, en un solo paso de deshacer.
  void _commitCover(List<Stroke> removed) {
    final s = _cover!;
    final colored = _coverColored;
    _endCover();
    s.z = doc.nextZ(); // arriba de todo
    doc.strokes[s.id] = s;
    final act = EditAction(doc, added: [s], removed: removed);
    if (!colored) _pendingCovers[s.id] = (act, s);
    _pushUndo(act);
    _growIfNeeded(s.bounds.bottom, right: s.bounds.right);
    _changed();
  }

  void _eraseAt(Offset pt) {
    final hits = strokesHit(doc, pt, ts.eraserRadius);
    if (hits.isEmpty) return;
    for (final s in hits) {
      doc.strokes.remove(s.id);
    }
    erased!.addAll(hits); // (cada trazo sacado ya avisó a sus hojas)
    _changed();
  }
}
