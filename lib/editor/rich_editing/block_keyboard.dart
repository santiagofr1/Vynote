part of '../rich_editing.dart';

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
    return _arrowBetweenParas(i, k);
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
