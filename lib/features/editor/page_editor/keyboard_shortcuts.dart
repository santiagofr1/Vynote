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

  /// Suma a la selección lo que está escrito o dibujado encima de las notas elegidas (#69). Se llama justo después
  /// de elegir algo que puede incluir notas.
  void _addStickyRiders() => sel.addStickyRiders(doc, skipText: _flowSkip);

  /// Los textos que no se eligen como bloque: el flujo de texto de las hojas (null en el lienzo).
  bool Function(TextBlock)? get _flowSkip => doc.nb.canvas ? null : (t) => isFlowBlock(t, doc.sizeAt(t.y));

  /// El id del elemento elegido "a secas": el único de la selección, o la nota si la selección es ella y sus
  /// pasajeros (#69). null si hay otra cosa.
  String? _soleSelected(Set<String> current) {
    if (current.length == 1) return current.first;
    for (final id in current) {
      if (doc.items[id]?.type != 'sticky') continue;
      final group = Selection()
        ..replace(items: [id])
        ..addStickyRiders(doc, skipText: _flowSkip);
      if (group.allIds.length == current.length && group.allIds.containsAll(current)) return id;
    }
    return null;
  }

  /// Deja seleccionado solo [it] (suelta el teclado si lo tenía, p. ej. escribiendo en una nota).
  void _selectItem(Item it) {
    FocusManager.instance.primaryFocus?.unfocus();
    sel.selectOne(it);
    _addStickyRiders();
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

  /// Teclas sobre un tramo de texto elegido con Seleccionar, sin foco en ningún campo: Supr / Retroceso lo borran,
  /// Ctrl+C / X lo copian / cortan y Ctrl+B / I / U le cambian el formato. true si se atendió la tecla.
  bool textRangeKey(LogicalKeyboardKey k, {required bool ctrl}) {
    final b = texts.target;
    if (b == null || b.across == null || b.hasFocus) return false;
    if (ctrl && k == LogicalKeyboardKey.keyC) {
      unawaited(b.copyAcross());
      return true;
    }
    if (widget.readOnly) return false;
    if (!ctrl && (k == LogicalKeyboardKey.delete || k == LogicalKeyboardKey.backspace)) {
      b.deleteAcross();
      return true;
    }
    if (!ctrl) return false;
    if (k == LogicalKeyboardKey.keyX) {
      unawaited(b.cutAcross());
      return true;
    }
    final f = switch (k) {
      LogicalKeyboardKey.keyB => Fmt.bold,
      LogicalKeyboardKey.keyI => Fmt.italic,
      LogicalKeyboardKey.keyU => Fmt.underline,
      _ => null,
    };
    if (f == null) return false;
    b.toggleFmt(f);
    return true;
  }

  /// Título sobre lo que ya está seleccionado: un tramo de texto (con foco o elegido con Seleccionar) o lo elegido con
  /// Seleccionar (trazos, ítems, textos). false si no hay nada seleccionado: ahí Título es la herramienta de siempre.
  bool _titleOnSelection() {
    final b = texts.target;
    if (b != null) {
      final (s, e) = b.globalSel;
      if (s < e) {
        unawaited(_markTextRange(b, s, e));
        return true;
      }
    }
    if (!sel.isEmpty) {
      unawaited(_markHeading(sel.strokesOf(doc), sel.textsOf(doc), sel.itemsOf(doc)));
      return true;
    }
    return false;
  }

  void _toolTap(Tool t) {
    if (t == Tool.title && _titleOnSelection()) return;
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
