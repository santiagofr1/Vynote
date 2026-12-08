part of 'page_editor.dart';

extension EyedropperActions on PageEditorState {
  // ---------------- cuentagotas ----------------

  /// Modo cuentagotas: se saca una captura de lo que se ve de las hojas (tinta, PDF, imagen o fondo) y se pone una capa
  /// encima que lee el color de donde se toca. Al soltar se aplica al [target] y se vuelve a abrir el panel.
  Future<void> _startEyedropper(EyeTarget target) async {
    final box = _eyeKey.currentContext?.findRenderObject();
    if (box is! RenderRepaintBoundary) return;
    final cap = await captureBoundary(box, View.of(context).devicePixelRatio);
    if (cap == null) return;
    if (!mounted) {
      cap.image.dispose();
      return;
    }
    _set(() => _eye = (target: target, image: cap.image, pixels: cap.pixels));
  }

  /// Sale del modo cuentagotas sin cambiar nada. Devuelve si estaba activo (lo usa el botón atrás).
  bool cancelEyedropper() {
    final e = _eye;
    if (e == null) return false;
    _set(() => _eye = null);
    e.image.dispose();
    return true;
  }

  void _eyedropperPicked(String hex) {
    final e = _eye;
    if (e == null) return;
    _set(() {
      _eye = null;
      switch (e.target) {
        case EyeTarget.tool:
          ts.setColor(hex);
        case EyeTarget.shapeFill:
          ts.shapeFillColor = hex;
        case EyeTarget.paintShape:
          ts.paintParams = ts.paintParams.copyWith(shapeColor: hex);
      }
    });
    e.image.dispose();
    widget.onPrefsChanged();
    _openPanel(); // se vuelve al panel: se ve el resultado
  }

  /// Modo cuentagotas activo (lo usan los tests).
  @visibleForTesting
  EyeTarget? get eyedropperTarget => _eye?.target;

  /// Colores y grosor: desde texto/seleccionar, vuelve al lápiz.
  void _openPanelForDrawing() {
    if (!ts.colored && ts.tool != Tool.eraser) _setTool(Tool.pen); // la goma abre su propio panel
    _openPanel();
  }

  /// Tocar un favorito de la barra: lo elige (desde texto o seleccionar, vuelve al lápiz).
  void _useFavorite(int slot) {
    if (!ts.colored) _setTool(Tool.pen);
    _set(() => ts.useFavorite(slot));
    widget.onPrefsChanged();
  }
}
