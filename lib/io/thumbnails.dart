import 'dart:ui' as ui;

import '../core/domain/domain.dart';
import '../core/domain/ports.dart';
import 'export.dart';

/// Lo que necesitan las miniaturas de hojas y cuadernos: leer una sola hoja sin abrir el cuaderno y cargar sus
/// imágenes y páginas de PDF al tamaño de la miniatura. Así los widgets no conocen [Storage].
class Thumbnails {
  Thumbnails(this._store);
  final NotebookStore _store;

  /// Una sola hoja de [nb] (índice 0 en el documento que vuelve), sin tocar el resto del cuaderno.
  Future<NotebookDoc?> sheetDoc(Notebook nb, int index) => _store.loadSheetDoc(nb, index);

  /// Las imágenes de la hoja [sheet] de [doc] para una miniatura de [pxWidth] px; quien las pide las libera.
  Future<Map<String, ui.Image>> images(NotebookDoc doc, int sheet, double pxWidth) =>
      loadThumbImages(_store, doc, sheet, pxWidth);
}
