part of 'page_editor.dart';

extension KeyboardShortcuts on PageEditorState {
  // ---- atajos de teclado de la pantalla del cuaderno (fuera de los textos) ----
  /// Algún campo de texto del editor tiene el foco.
  bool get textFocused => texts.anyFocused;

  void undo() => _undoRedo(undo: true);
  void redo() => _undoRedo(undo: false);

  /// Elegir una herramienta con una tecla suelta (P, H, F, T, S, L). Texto abre un bloque, como el botón.
  void pickTool(Tool t) {
    if (widget.readOnly) return;
    if (t != Tool.text && ts.tool == t) return;
    _toolTap(t);
  }

  void _toolTap(Tool t) {
    if (t == Tool.text) {
      if (ts.tool == Tool.text) {
        _reopenKeyboard();
      } else {
        _setTool(t);
        _newTextAtVisible();
        widget.onPrefsChanged();
      }
      return;
    }
    if (ts.tool == t && (ts.colored || t == Tool.eraser)) {
      _openPanel(); // tocar de nuevo la herramienta elegida abre sus opciones
      return;
    }
    _setTool(t);
    widget.onPrefsChanged();
  }

  Future<void> _openPanel() async {
    // con la cinta de escritorio no hay dock: el panel sale arriba, debajo de ella
    final align = widget.externalToolbar
        ? Alignment.topCenter
        : switch (ts.dock) {
            'left' => Alignment.centerLeft,
            'right' => Alignment.centerRight,
            _ => Alignment.topCenter,
          };
    final eye = await showPenPanel(context, ts, () {
      if (!mounted) return; // el panel se cierra (dispose) después del editor: ya no hay a quién avisar
      _set(() {});
      widget.onPrefsChanged();
    }, align: align);
    if (mounted) _set(() {});
    if (eye != null && mounted) await _startEyedropper(eye);
  }
}
