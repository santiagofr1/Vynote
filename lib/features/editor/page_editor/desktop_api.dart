part of 'page_editor.dart';

/// Lo que la cinta y el menú de escritorio (afuera del editor) necesitan del editor.
extension DesktopApi on PageEditorState {
  ToolState get tools => ts;

  /// Los campos de los bloques de texto: la cinta pregunta cuál tiene el foco y se redibuja con su `tick`.
  TextFields get textFields => texts;
  bool get canUndo => history.canUndo;
  bool get canRedo => history.canRedo;

  /// Elegir una herramienta desde la cinta (en modo lectura no hace nada).
  void tapTool(Tool t) {
    if (widget.readOnly) return;
    _toolTap(t);
    _set(() {});
  }

  /// Tocar un color favorito de la cinta.
  void useFavorite(int slot) => _useFavorite(slot);

  /// "Más colores" y grosor: abre el panel de la herramienta.
  void openToolPanel() {
    _openPanelForDrawing();
    _set(() {});
  }

  void toggleZoomLock() => _toggleZoomLock();
}
