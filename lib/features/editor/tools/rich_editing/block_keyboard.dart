part of 'rich_editing.dart';

/// Teclado de hardware del editor de bloques: formatos, listas, alineación, tabulador y flechas entre párrafos.
extension BlockKeyboard on BlockEditor {
  // ---- teclado de hardware ----
  static final _listByDigit = {
    PhysicalKeyboardKey.digit8: ListKind.bullet,
    PhysicalKeyboardKey.digit7: ListKind.numbered,
    PhysicalKeyboardKey.digit9: ListKind.checklist,
  };
  static final _alignByKey = {
    LogicalKeyboardKey.keyL: ParaAlign.left,
    LogicalKeyboardKey.keyE: ParaAlign.center,
    LogicalKeyboardKey.keyR: ParaAlign.right,
    LogicalKeyboardKey.keyJ: ParaAlign.justify,
  };
  static final _fmtByKey = {
    LogicalKeyboardKey.keyB: Fmt.bold,
    LogicalKeyboardKey.keyI: Fmt.italic,
    LogicalKeyboardKey.keyU: Fmt.underline,
  };

  /// Ctrl+B / I / U, Tab / Shift+Tab y flechas entre párrafos. true si se atendió la tecla.
  bool handleKey(int i, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return false;
    final k = e.logicalKey, hw = HardwareKeyboard.instance;
    final ctrl = hw.isControlPressed || hw.isMetaPressed;
    final pk = e.physicalKey;
    // Alt+Shift+5: tachado
    if (hw.isAltPressed && hw.isShiftPressed && !ctrl && pk == PhysicalKeyboardKey.digit5) {
      toggleFmt(Fmt.strike);
      return true;
    }
    if (ctrl) return _ctrlKey(k, pk, hw);
    if (k == LogicalKeyboardKey.tab) {
      indentBy(hw.isShiftPressed ? -1 : 1);
      return true;
    }
    if (across != null && (k == LogicalKeyboardKey.backspace || k == LogicalKeyboardKey.delete)) {
      deleteAcross();
      return true;
    }
    if (across != null && _typeOverAcross(e, hw)) return true;
    if (hw.isShiftPressed && !hw.isAltPressed && _shiftMove(i, k)) return true;
    if (!hw.isShiftPressed && across != null && _collapseAcross(k)) return true;
    return _arrowBetweenParas(i, k);
  }

  static bool _isArrow(LogicalKeyboardKey k) =>
      k == LogicalKeyboardKey.arrowLeft ||
      k == LogicalKeyboardKey.arrowRight ||
      k == LogicalKeyboardKey.arrowUp ||
      k == LogicalKeyboardKey.arrowDown;

  /// Flecha sin Shift con una selección entre párrafos: la deshace y deja el cursor en su principio (izquierda / arriba) o
  /// en su final (derecha / abajo).
  bool _collapseAcross(LogicalKeyboardKey k) {
    final x = across;
    if (x == null || !_isArrow(k)) return false;
    final g = k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowUp ? x.$1 : x.$2;
    restoreSelection(g, g);
    return true;
  }

  /// Escribir (o Enter) con una selección entre párrafos: reemplaza el rango.
  bool _typeOverAcross(KeyEvent e, HardwareKeyboard hw) {
    final x = across;
    if (x == null || hw.isAltPressed) return false;
    final enter = e.logicalKey == LogicalKeyboardKey.enter || e.logicalKey == LogicalKeyboardKey.numpadEnter;
    final ch = e.character;
    final printable = ch != null && ch.isNotEmpty && ch.runes.every((r) => r >= 32 && r != 127);
    if (!enter && !printable) return false;
    final from = body.locate(x.$1).para, before = fields.length;
    across = null;
    var b = body.replaceRange(x.$1, x.$2, enter ? '' : ch!, style: enter ? null : pending);
    var caret = x.$1 + (enter ? 0 : ch!.length);
    if (enter) {
      _setBody(b);
      final r = body.enter(x.$1);
      b = r.body;
      caret = r.caret;
    }
    _setBody(b);
    pending = null;
    _afterStructure(from, before, caret);
    return true;
  }

  /// Shift + flechas / Inicio / Fin: estira la selección entre párrafos o, si el movimiento cruza el párrafo, la arma.
  bool _shiftMove(int i, LogicalKeyboardKey k) {
    final home = k == LogicalKeyboardKey.home, end = k == LogicalKeyboardKey.end;
    if (!_isArrow(k) && !home && !end) return false;
    final x = across;
    if (x != null) {
      final anchor = _acrossAnchor ?? x.$1, ext = _acrossExtent ?? x.$2;
      final int to;
      if (k == LogicalKeyboardKey.arrowLeft) {
        to = ext - 1;
      } else if (k == LogicalKeyboardKey.arrowRight) {
        to = ext + 1;
      } else if (home || end) {
        final l = body.locate(ext);
        to = body.globalOf(l.para, home ? 0 : body.paras[l.para].length);
      } else {
        to = _verticalMove(ext, k == LogicalKeyboardKey.arrowUp ? -1 : 1);
      }
      restoreSelection(anchor, to.clamp(0, body.length));
      return true;
    }
    // sin selección entre párrafos: solo si el movimiento sale del párrafo (si no, lo resuelve el campo)
    if (home || end || i >= fields.length) return false;
    final sel = fields[i].ctl.selection;
    if (!sel.isValid) return false;
    final len = body.paras[i].length, local = (sel.extentOffset - 1).clamp(0, len);
    final ext = body.globalOf(i, local);
    final int? to;
    switch (k) {
      case LogicalKeyboardKey.arrowLeft:
        to = local == 0 && i > 0 ? ext - 1 : null;
      case LogicalKeyboardKey.arrowRight:
        to = local == len && i < fields.length - 1 ? ext + 1 : null;
      case LogicalKeyboardKey.arrowUp:
        to = i > 0 && _onEdgeLine(i, local, -1) ? _verticalMove(ext, -1) : null;
      default:
        to = i < fields.length - 1 && _onEdgeLine(i, local, 1) ? _verticalMove(ext, 1) : null;
    }
    if (to == null) return false;
    final anchor = body.globalOf(i, (sel.baseOffset - 1).clamp(0, len));
    selectAcross(anchor, to);
    // el campo de origen se queda con el cursor (sin su propia selección debajo de la que cruza párrafos)
    final f = fields[i];
    f.ctl.setSilently(f.ctl.value.copyWith(selection: TextSelection.collapsed(offset: local + 1)));
    return true;
  }

  EditableTextState? _editableOf(int i) => fields[i].focus.context?.findAncestorStateOfType<EditableTextState>();

  /// El cursor (offset local [local]) está en la primera ([dir] < 0) o última ([dir] > 0) línea visual del campo [i].
  bool _onEdgeLine(int i, int local, int dir) {
    final st = _editableOf(i);
    if (st == null) return true;
    final re = st.renderEditable;
    final r = re.getLocalRectForCaret(TextPosition(offset: local + 1));
    return dir < 0 ? r.top < r.height * .5 : r.bottom > re.size.height - r.height * .5;
  }

  /// Posición global una línea visual arriba ([dir] -1) o abajo (1) de [g], en la misma x. En las puntas del bloque, el
  /// principio o el final.
  int _verticalMove(int g, int dir) {
    final l = body.locate(g);
    final st = _editableOf(l.para);
    if (st == null) return dir < 0 ? 0 : body.length;
    final re = st.renderEditable;
    final r = re.getLocalRectForCaret(TextPosition(offset: l.offset + 1));
    final p = re.localToGlobal(Offset(r.left, r.center.dy));
    final target = Offset(p.dx, p.dy + dir * r.height);
    final top = re.localToGlobal(Offset.zero).dy, bottom = top + re.size.height;
    if (target.dy >= top && target.dy < bottom) {
      return body.globalOf(l.para, (re.getPositionForPoint(target).offset - 1).clamp(0, body.paras[l.para].length));
    }
    final n = l.para + dir;
    if (n < 0) return 0;
    if (n >= fields.length) return body.length;
    final nre = _editableOf(n)?.renderEditable;
    if (nre == null) return body.globalOf(n, dir < 0 ? body.paras[n].length : 0);
    final ntop = nre.localToGlobal(Offset.zero).dy;
    final y = dir > 0 ? ntop + 1 : ntop + nre.size.height - 1; // primera línea al bajar, última al subir
    return body.globalOf(n, (nre.getPositionForPoint(Offset(p.dx, y)).offset - 1).clamp(0, body.paras[n].length));
  }

  /// Los atajos con Ctrl (o Cmd): resaltado y listas (con Shift), alineación, negrita / cursiva / subrayado, tamaño de
  /// letra y copiar / cortar entre párrafos. Con Ctrl apretado la tecla se atiende o se deja pasar: no sigue a las demás.
  bool _ctrlKey(LogicalKeyboardKey k, PhysicalKeyboardKey pk, HardwareKeyboard hw) {
    final shift = hw.isShiftPressed, alt = hw.isAltPressed;
    if (shift && !alt) {
      // Ctrl+Shift+H: pone / saca el resaltado; Ctrl+Shift+8 / 7 / 9: viñetas / numerada / tareas
      if (k == LogicalKeyboardKey.keyH) {
        setHighlight(currentHighlight != null ? null : lastHighlight);
        return true;
      }
      final l = _listByDigit[pk];
      if (l != null) {
        setList(l);
        return true;
      }
    }
    if (!alt && !shift) {
      // Ctrl+L / E / R / J: alinear izquierda / centro / derecha / justificar
      final a = _alignByKey[k];
      if (a != null) {
        setAlign(a);
        return true;
      }
    }
    if (!shift && !alt && k == LogicalKeyboardKey.keyA) {
      selectAll(); // Ctrl+A: todo el bloque (#85)
      return true;
    }
    final f = _fmtByKey[k];
    if (f != null) {
      toggleFmt(f);
      return true;
    }
    // Ctrl+] / Ctrl+[ (y Ctrl+Shift+> / <): agrandar y achicar la letra, como Word
    final up = k == LogicalKeyboardKey.bracketRight || (shift && k == LogicalKeyboardKey.period);
    final down = k == LogicalKeyboardKey.bracketLeft || (shift && k == LogicalKeyboardKey.comma);
    if (up || down) {
      stepSize(up ? 1 : -1, autoPt(line));
      return true;
    }
    if (across != null && k == LogicalKeyboardKey.keyC) {
      copyAcross();
      return true;
    }
    if (across != null && k == LogicalKeyboardKey.keyX) {
      cutAcross();
      return true;
    }
    return false;
  }

  /// Flecha al borde de un párrafo: pasa al párrafo de al lado.
  bool _arrowBetweenParas(int i, LogicalKeyboardKey k) {
    final sel = fields[i].ctl.selection, len = fields[i].ctl.text.length;
    if (!sel.isCollapsed) return false;
    if ((k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowUp) && sel.extentOffset <= 1 && i > 0) {
      focusAt(i - 1, body.paras[i - 1].length);
      return true;
    }
    if ((k == LogicalKeyboardKey.arrowRight || k == LogicalKeyboardKey.arrowDown) &&
        sel.extentOffset >= len &&
        i < fields.length - 1) {
      focusAt(i + 1, 0);
      return true;
    }
    return false;
  }
}
