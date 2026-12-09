part of 'page_editor.dart';

extension KeyboardShortcuts on PageEditorState {
  // ---- atajos de teclado de la pantalla del cuaderno (fuera de los textos) ----
  /// Algún campo de texto del editor tiene el foco.
  bool get textFocused => texts.anyFocused;

  /// Supr / Retroceso fuera de los textos: borra lo seleccionado (#62). false si no había nada.
  bool deleteSelected() {
    if (widget.readOnly || sel.isEmpty || sel.moving) return false;
    _deleteSel();
    _set(() {});
    liveTick.value++;
    return true;
  }

  /// En PC, escribir en la nota [it] ya: herramienta Texto (si no, el campo no recibe el mouse) y el cursor adentro.
  void _editSticky(Item it) {
    if (ts.tool != Tool.text) _setTool(Tool.text);
    _clearSel();
    _stickyToFocus = it.id;
    _set(() {});
    liveTick.value++;
  }

  /// Deja seleccionado solo [it] (suelta el teclado si lo tenía, p. ej. escribiendo en una nota).
  void _selectItem(Item it) {
    FocusManager.instance.primaryFocus?.unfocus();
    sel.selectOne(it);
    _set(() {});
    liveTick.value++;
  }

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
