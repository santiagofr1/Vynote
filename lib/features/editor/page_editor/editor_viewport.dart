// ignore_for_file: prefer_initializing_formals
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../../core/domain/domain.dart';
import 'viewport.dart';

/// Dónde está el visor del editor y qué hojas y columnas se ven: los dos scrolls, el layout (escala), el tamaño del
/// visor, los rangos armados y el sentido del scroll. Solo calcula: las cachés, los listeners y los rebuilds quedan en
/// `PageEditorState`.
class EditorViewport {
  /// [doc] y [initialSheet] son funciones porque pueden cambiar con el widget (otro cuaderno en el mismo editor).
  EditorViewport({required NotebookDoc Function() doc, required int Function() initialSheet})
    : _doc = doc,
      _initialSheet = initialSheet;

  final NotebookDoc Function() _doc;
  final int Function() _initialSheet;

  final scroll = ScrollController(), hscroll = ScrollController();
  SheetLayout layout = SheetLayout.initial;
  double viewH = 800; // alto del visor
  double viewW = 800; // ancho del visor
  double dpr = 1; // para el tamaño en píxeles de las imágenes de la tinta

  // hojas armadas: las que se ven más un margen (ver [calcRange]); las demás no tienen widgets
  ({int first, int last}) range = (first: 0, last: 0);
  // lienzo: columnas de tinta armadas (las que se ven más una de margen a cada lado, ver [calcColRange])
  ({int first, int last}) colRange = (first: 0, last: 0);

  double _lastOff = 0; // para la dirección del scroll (prefetch de imágenes)
  double _lastHOff = 0; // ídem en horizontal (solo lienzo: el prefetch va por columnas)

  /// Sentido del scroll vertical (1 abajo, -1 arriba, 0 quieto).
  int scrollDir = 0;

  /// Sentido del scroll horizontal (solo lienzo).
  int hDir = 0;

  /// Píxeles por unidad lógica.
  double get scale => layout.scale;

  /// Actualiza el sentido del scroll (vertical, y horizontal en un lienzo) según lo que se movió desde la última vez.
  void trackDirections() {
    if (!scroll.hasClients || !scroll.position.hasPixels) return;
    final off = scroll.offset;
    if ((off - _lastOff).abs() > .5) scrollDir = off > _lastOff ? 1 : -1;
    _lastOff = off;
    if (_doc().nb.canvas) {
      final hoff = hscroll.hasClients && hscroll.position.hasPixels ? hscroll.offset : 0.0;
      if ((hoff - _lastHOff).abs() > .5) hDir = hoff > _lastHOff ? 1 : -1;
      _lastHOff = hoff;
    }
  }

  /// Hojas que se arman: las que se ven más un margen de un alto de visor arriba y abajo.
  ({int first, int last}) calcRange() {
    final doc = _doc();
    final off = scroll.hasClients && scroll.position.hasPixels ? scroll.offset : 0.0;
    // sin scroll todavía (primer cuadro): se mira desde la hoja inicial, que es adonde se va a saltar
    final top = scroll.hasClients && scroll.position.hasPixels ? (off - kTopPad) / scale : _initialSheet() * kSheetStep;
    final span = viewH / scale;
    var first = doc.sheetOfY(top - span), last = doc.sheetOfY(top + 2 * span);
    // al menos una hoja más en el sentido del scroll: hace falta armada para generarle la imagen por adelantado
    if (scrollDir > 0) {
      last = max(last, min(doc.sheetCount - 1, doc.sheetOfY(top + span) + 1));
    } else if (scrollDir < 0) {
      first = min(first, max(0, doc.sheetOfY(top) - 1));
    }
    return (first: first, last: last);
  }

  /// Lienzo: columnas de tinta que se arman: las que se ven (según el scroll horizontal, el ancho del visor y la escala
  /// de ahora) más una de margen a cada lado. Las demás no tienen widgets (ni se pintan en cada cuadro del pellizco).
  ({int first, int last}) calcColRange() {
    if (!_doc().nb.canvas) return (first: 0, last: 0);
    final v = visibleCols();
    return (first: max(0, v.c0 - kCanvasColMargin), last: min(v.n - 1, v.c1 + kCanvasColMargin));
  }

  /// La hoja con más área visible en la vista (en un empate, la de arriba): donde entra lo que se importa.
  int get mostVisibleSheet {
    final off = scroll.hasClients && scroll.position.hasPixels ? scroll.offset : _initialSheet() * kSheetStep * scale;
    final top = (off - kTopPad) / scale;
    return mostVisibleSheetFor(top, top + viewH / scale, _doc().sheetCount);
  }

  /// Hojas que se ven ahora (índices, de la primera a la última).
  ({int first, int last}) visibleSheets() {
    final off = scroll.hasClients && scroll.position.hasPixels ? scroll.offset : _initialSheet() * kSheetStep * scale;
    final top = (off - kTopPad) / scale;
    final doc = _doc();
    return (first: doc.sheetOfY(top), last: doc.sheetOfY(top + viewH / scale));
  }

  /// Lienzo: columnas (de ancho [kCanvasTileW]) que se ven según el scroll horizontal, y cuántas hay.
  ({int c0, int c1, int n}) visibleCols() {
    final n = max(1, (_doc().width / kCanvasTileW).ceil());
    final has = hscroll.hasClients && hscroll.position.hasPixels;
    final left = ((has ? hscroll.offset : 0.0) - layout.sheetLeft) / scale;
    final w = hscroll.hasClients ? hscroll.position.viewportDimension : viewW;
    final c0 = (left / kCanvasTileW).floor().clamp(0, n - 1);
    final c1 = ((left + w / scale) / kCanvasTileW).floor().clamp(c0, n - 1);
    return (c0: c0, c1: c1, n: n);
  }

  /// Zona de la página que se ve (más un margen), para no pintar de más en la capa en vivo.
  Rect visiblePage() {
    final off = scroll.hasClients && scroll.position.hasPixels ? scroll.offset : 0.0;
    final top = (off - kTopPad) / scale, span = viewH / scale;
    return Rect.fromLTRB(-1e6, top - span, 1e6, top + 2 * span);
  }

  /// Libera los dos controladores de scroll.
  void dispose() {
    scroll.dispose();
    hscroll.dispose();
  }
}
