part of 'page_editor.dart';

/// Lo que el panel de herramientas y el resto del escritorio (afuera del editor) necesitan del editor.
extension DesktopApi on PageEditorState {
  ToolState get tools => ts;

  /// Los campos de los bloques de texto: el panel pregunta cuál tiene el foco y se redibuja con su `tick`.
  TextFields get textFields => texts;
  bool get canUndo => history.canUndo;
  bool get canRedo => history.canRedo;

  /// Elegir una herramienta desde el panel (en modo lectura no hace nada).
  void tapTool(Tool t) {
    if (widget.readOnly) return;
    _toolTap(t);
    _set(() {});
  }

  /// Tocar un color favorito del panel.
  void useFavorite(int slot) => _useFavorite(slot);

  /// "Más colores" y grosor: abre el panel de la herramienta.
  void openToolPanel() {
    _openPanelForDrawing();
    _set(() {});
  }

  void toggleZoomLock() => _toggleZoomLock();

  /// Un paso de 10 % con los botones de zoom ([dir] -1 o 1).
  void zoomStep(int dir) {
    if (ts.zoomLocked) {
      _flashZoom(); // la píldora muestra el candado
      return;
    }
    _setZoom(((ts.zoom * 10).round() + dir) / 10);
    widget.onPrefsChanged();
  }

  /// Cambió grosor, goma o favoritos desde el panel: se redibuja y se guarda.
  void toolsChanged() {
    _set(() {});
    widget.onPrefsChanged();
  }

  /// Avisa cada vez que se mueve la hoja.
  Listenable get scrollChanges => vp.scroll;

  /// Altura (unidades del documento) de la línea de lectura: donde queda un título al ir a él desde el índice.
  double? get readingY => vp.scroll.hasClients ? (vp.scroll.offset - kTopPad + _kScrollTargetLead + 24) / scale : null;
}
