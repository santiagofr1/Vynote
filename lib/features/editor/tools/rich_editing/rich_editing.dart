import 'dart:async';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../../../core/domain/domain.dart';
import '../../../../rendering/text_layout.dart';
import '../../spell/spell_service.dart';

part 'block_keyboard.dart';
part 'rich_controller.dart';

/// Carácter invisible al principio del texto de cada campo. Si el usuario lo borra (retroceso al
/// principio del párrafo) lo notamos aunque el teclado del celular no mande ninguna tecla.
const kGuide = '​';

/// Último color de resaltado elegido (Ctrl+Shift+H lo vuelve a poner). Lo actualiza también la barra de formato.
int lastHighlight = 0xFFF7D22C;

/// Tamaños (pt) de la lista de la barra de formato.
const kSizes = <double>[8, 9, 10, 11, 12, 14, 16, 18, 20, 24, 28, 32, 36, 48];

/// Edición de un bloque de texto: un campo por párrafo (así cada uno tiene su alineación, sangría y
/// marcador) y el modelo ([TextBlock.body]) como única fuente de verdad. Los formatos se aplican con
/// las operaciones puras de [RichBody].
class BlockEditor {
  BlockEditor(this.block, {required this.onStructure, required this.onEdited, required this.onFocus}) {
    _rebuildFields();
  }

  TextBlock block;
  final VoidCallback onStructure; // cambió la cantidad de párrafos / listas: hay que rearmar la vista
  final VoidCallback onEdited; // cambió el contenido: guardar
  final VoidCallback onFocus; // cambió el foco o la selección: refrescar la barra de formato

  final fields = <ParaField>[];
  double line = kLine, scale = 1;

  /// Formato con el que sale lo próximo que se escribe en el cursor (negrita sin selección).
  RunStyle? pending;
  int _last = 0; // último párrafo con foco
  List<int>? _numbers;

  RichBody get body => block.body;

  void _setBody(RichBody b) {
    block.body = b;
    _numbers = null;
  }

  ParaLayout layoutFor(int i) {
    _numbers ??= body.numbering();
    final p = body.paras[min(i, body.paras.length - 1)];
    return paraLayout(p, _numbers![min(i, _numbers!.length - 1)], line, scale: scale);
  }

  // ---- campos ----
  ParaField _newField(int i) {
    final f = ParaField(RichController(this, i, body.paras[i].text), FocusNode());
    f.focus.addListener(() {
      if (f.focus.hasFocus) {
        _last = f.ctl.index;
        if (!_spellActive) {
          // recién se entra a editar el bloque: se chequean todos sus párrafos
          _spellActive = true;
          for (final o in fields) {
            o.spell?.schedule(o.ctl.content);
          }
        }
      }
      onFocus();
    });
    // corrector: se chequea el contenido del párrafo (sin el carácter guía) cuando cambia el texto
    final sp = SpellChecker(
      engine: spellEngine,
      lang: () => spellLang,
      enabled: () => spellOn && _spellActive,
      ignore: () => spellIgnore,
    );
    f.spell = sp;
    var last = f.ctl.content;
    f.ctl.addListener(() {
      final c = f.ctl.content;
      if (c == last) return;
      last = c;
      sp.schedule(c);
    });
    sp.addListener(() => f.ctl.spell = sp.issues);
    if (_spellActive) sp.schedule(f.ctl.content);
    return f;
  }

  /// Idioma, ajuste y lista personal del corrector; los pone la vista (tiene el contexto) en cada armado.
  String spellLang = 'es';
  bool spellOn = true;
  Set<String> spellIgnore = const {};
  bool _spellActive = false;

  void _disposeLater(Iterable<ParaField> fs) {
    final l = fs.toList();
    SchedulerBinding.instance.addPostFrameCallback((_) {
      for (final f in l) {
        f.spell?.dispose();
        f.ctl.dispose();
        f.focus.dispose();
      }
    });
  }

  void _rebuildFields() {
    _disposeLater(fields);
    fields.clear();
    _numbers = null;
    for (var i = 0; i < body.paras.length; i++) {
      fields.add(_newField(i));
    }
  }

  /// El modelo cambió desde afuera (deshacer, otro bloque): se alinea todo.
  void replaceModel(TextBlock t) {
    block = t;
    _numbers = null;
    pending = null;
    across = null;
    if (fields.length != body.paras.length) {
      _rebuildFields();
      onStructure();
    } else {
      _syncAll();
    }
  }

  void _syncAll() {
    for (var i = 0; i < fields.length; i++) {
      fields[i].ctl.index = i;
      fields[i].ctl.syncFromModel();
    }
  }

  bool get hasFocus => fields.any((f) => f.focus.hasFocus);

  /// Párrafo con foco (o el último que lo tuvo).
  int get active {
    final i = fields.indexWhere((f) => f.focus.hasFocus);
    return min(i >= 0 ? i : _last, fields.length - 1);
  }

  void dispose() {
    _holdTimer?.cancel();
    for (final f in fields) {
      f.spell?.dispose();
      f.ctl.dispose();
      f.focus.dispose();
    }
  }

  void focusAt(int para, int off) {
    para = para.clamp(0, fields.length - 1);
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (para >= fields.length) return;
      final f = fields[para];
      final o = off.clamp(0, body.paras[para].length) + 1;
      f.ctl.setSilently(f.ctl.value.copyWith(selection: TextSelection.collapsed(offset: o)));
      f.focus.requestFocus();
    });
  }

  void focusEnd() => focusAt(fields.length - 1, body.paras.last.length);

  /// Agrega [n] párrafos normales y vacíos al final (como apretar Enter [n] veces al final del bloque)
  /// y pone el cursor en el último.
  void appendParagraphs(int n) {
    if (n <= 0) return;
    final before = fields.length, end = body.globalOf(body.paras.length - 1, body.paras.last.length);
    var b = body.replaceRange(end, end, '\n' * n);
    b = b.mapParas(
      end + 1,
      end + n,
      (q) => q.copyWith(style: ParaStyle.normal, list: ListKind.none, indent: 0, checked: false),
    );
    _setBody(b);
    pending = null;
    _afterStructure(before - 1, before, end + n);
  }

  /// Agrega [n] párrafos normales y vacíos al principio (el bloque sube [n] renglones: el que lo llama lo mueve) y
  /// pone el cursor en el primero.
  void prependParagraphs(int n) {
    if (n <= 0) return;
    final before = fields.length;
    var b = body.replaceRange(0, 0, '\n' * n);
    b = b.mapParas(0, n - 1, (q) => q.copyWith(style: ParaStyle.normal, list: ListKind.none, indent: 0, checked: false));
    _setBody(b);
    pending = null;
    _afterStructure(-1, before, 0);
  }

  /// Pone el cursor donde cae el punto [global] (pantalla): el párrafo de esa altura y el carácter más cercano, con la x
  /// recortada al campo (sirve para un toque en el margen del bloque).
  void focusAtGlobal(Offset global) {
    if (fields.isEmpty) return;
    final i = _paraAt(global);
    final box = fields[i].focus.context?.findRenderObject();
    var p = global;
    if (box is RenderBox && box.attached) {
      final r = box.localToGlobal(Offset.zero) & box.size;
      p = Offset(global.dx.clamp(r.left, r.right), global.dy.clamp(r.top, max(r.top, r.bottom - 1)));
    }
    final l = body.locate(_globalAt(i, p));
    focusAt(l.para, l.offset);
    SchedulerBinding.instance.ensureVisualUpdate(); // el foco se pide después del cuadro: que haya uno
  }

  // ---- selección ----
  /// Rango local [inicio, fin] del párrafo [i] y su posición global.
  (int, int) _localSel(int i) {
    final s = fields[i].ctl.selection;
    final len = body.paras[i].length;
    if (!s.isValid) return (len, len);
    return ((s.start - 1).clamp(0, len), (s.end - 1).clamp(0, len));
  }

  (int, int) get globalSel {
    final x = across;
    if (x != null) return x;
    final i = active;
    final (a, b) = _localSel(i);
    return (body.globalOf(i, a), body.globalOf(i, b));
  }

  void selectionChanged() {
    pending = null;
    if (across != null && _pointer == null) {
      across = null; // tocó / movió el cursor: se termina la selección entre párrafos
      _syncAll();
    }
    onFocus();
  }

  // ---- selección entre párrafos ----
  // Cada párrafo es un TextField con su propia selección, así que la que cruza párrafos es un rango
  // global propio ([across]) que se arma mirando el dedo / mouse (mantener apretado y arrastrar, o
  // arrastrar con el mouse) y se pinta como fondo en los tramos. Mientras existe, formato, copiar,
  // cortar y borrar trabajan sobre ella (el modelo ya acepta rangos entre párrafos).

  /// Rango global ordenado [inicio, fin] de la selección que cruza párrafos; null si no hay.
  (int, int)? across;

  int? _pointer; // dedo / mouse apretado sobre el bloque
  bool _armed = false; // el dedo ya aguantó lo suficiente para que arrastrar seleccione
  Timer? _holdTimer;
  int? _anchor; // posición global donde empezó el arrastre

  /// Cuánto hay que mantener apretado (con dedo o lápiz) antes de que arrastrar seleccione.
  static const kHoldToSelect = Duration(milliseconds: 350);

  /// Rango local [inicio, fin) de la selección entre párrafos en el párrafo [i] (null si no lo toca).
  (int, int)? acrossLocal(int i) {
    final x = across;
    if (x == null) return null;
    final g = body.globalOf(i, 0), len = body.paras[i].length;
    final lo = max(x.$1, g) - g, hi = min(x.$2, g + len) - g;
    return hi > lo ? (lo, hi) : null;
  }

  /// Texto de la selección entre párrafos (párrafos separados por salto de línea).
  String? get acrossText {
    final x = across;
    return x == null ? null : body.plainText.substring(x.$1, x.$2);
  }

  /// Arma la selección entre párrafos entre las posiciones globales [a] y [b] (en cualquier orden).
  void selectAcross(int a, int b) {
    a = a.clamp(0, body.length);
    b = b.clamp(0, body.length);
    across = a == b ? null : (min(a, b), max(a, b));
    pending = null;
    _syncAll();
    onFocus();
  }

  Future<void> copyAcross() async {
    final t = acrossText;
    if (t != null) await Clipboard.setData(ClipboardData(text: t));
  }

  Future<void> cutAcross() async {
    await copyAcross();
    deleteAcross();
  }

  /// Borra lo seleccionado entre párrafos (los de en medio desaparecen y los de las puntas se unen).
  void deleteAcross() {
    final x = across;
    if (x == null) return;
    across = null;
    final before = fields.length;
    _setBody(body.replaceRange(x.$1, x.$2, ''));
    _afterStructure(body.locate(x.$1).para, before, x.$1);
  }

  /// El punto [global] cae sobre alguno de los campos del bloque.
  bool containsGlobal(Offset global) {
    for (final f in fields) {
      final box = f.focus.context?.findRenderObject();
      if (box is RenderBox && box.attached && (box.localToGlobal(Offset.zero) & box.size).contains(global)) return true;
    }
    return false;
  }

  /// Párrafo cuyo campo cae en [global] (el de más abajo cuyo tope quedó por encima del punto).
  int _paraAt(Offset global) {
    var best = 0;
    for (var i = 0; i < fields.length; i++) {
      final box = fields[i].focus.context?.findRenderObject();
      if (box is RenderBox && box.attached && box.localToGlobal(Offset.zero).dy <= global.dy) best = i;
    }
    return best;
  }

  /// Posición global del carácter que está bajo [global] dentro del párrafo [i].
  int _globalAt(int i, Offset global) {
    final st = fields[i].focus.context?.findAncestorStateOfType<EditableTextState>();
    var off = body.paras[i].length;
    if (st != null) {
      off = (st.renderEditable.getPositionForPoint(global).offset - 1).clamp(0, body.paras[i].length);
    }
    return body.globalOf(i, off);
  }

  void pointerDown(PointerDownEvent e) {
    if (_pointer != null) return;
    _pointer = e.pointer;
    _anchor = null;
    // con el mouse arrastrar ya es seleccionar; con el dedo / lápiz hace falta mantener apretado
    _armed = e.kind == PointerDeviceKind.mouse;
    _holdTimer?.cancel();
    if (!_armed) _holdTimer = Timer(kHoldToSelect, () => _armed = true);
    if (across != null) {
      across = null; // un toque nuevo suelta la selección anterior
      _syncAll();
    }
    if (fields.isNotEmpty) _anchor = _globalAt(_paraAt(e.position), e.position);
  }

  void pointerMove(PointerMoveEvent e) {
    if (e.pointer != _pointer || !_armed || _anchor == null || fields.length < 2) return;
    final i = _paraAt(e.position);
    // mientras no salga del párrafo de origen, el campo se arregla solo
    if (across == null && i == body.locate(_anchor!).para) return;
    selectAcross(_anchor!, _globalAt(i, e.position));
  }

  void pointerUp(PointerEvent e) {
    if (e.pointer != _pointer) return;
    _pointer = null;
    _holdTimer?.cancel();
    final x = across;
    if (x == null) return;
    // el campo de origen quedó con su propia selección (y su menú nativo): se lo deja con el cursor
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (across != x) return;
      final l = body.locate(x.$1);
      final f = fields[l.para.clamp(0, fields.length - 1)];
      f.ctl.setSilently(f.ctl.value.copyWith(selection: TextSelection.collapsed(offset: l.offset + 1)));
    });
  }

  // ---- edición del usuario ----
  /// Una edición de [old] a [nv] en el campo [i]. Devuelve el valor a aplicar, o null si ya lo resolvió
  /// (partir con Enter, unir con retroceso).
  TextEditingValue? userEdit(int i, String old, TextEditingValue nv) {
    across = null;
    var text = nv.text;
    if (!text.startsWith(kGuide)) {
      if (old.length == 1 + text.length && old.substring(1) == text) {
        _backspaceAtStart(i); // se borró solo el guía: retroceso al principio
        _syncAll();
        return null;
      }
      text = kGuide + text; // se borró junto con otra cosa (seleccionar todo y escribir)
      nv = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: (nv.selection.extentOffset + 1).clamp(1, text.length)),
      );
    }
    final o = old.substring(1), n = text.substring(1);
    var p = 0;
    while (p < o.length && p < n.length && o[p] == n[p]) {
      p++;
    }
    var s = 0;
    while (s < o.length - p && s < n.length - p && o[o.length - 1 - s] == n[n.length - 1 - s]) {
      s++;
    }
    final ins = n.substring(p, n.length - s);
    final from = body.globalOf(i, p), to = body.globalOf(i, o.length - s);
    if (ins.contains('\n')) {
      final before = fields.length;
      if (ins == '\n' && from == to) {
        final r = body.enter(from);
        _setBody(r.body);
        _afterStructure(i, before, r.caret);
      } else {
        _setBody(body.replaceRange(from, to, ins, style: pending));
        _afterStructure(i, before, from + ins.length);
      }
      pending = null;
      return null;
    }
    _setBody(body.replaceRange(from, to, ins, style: ins.isEmpty ? null : pending));
    if (ins.isNotEmpty) pending = null;
    onEdited();
    return nv;
  }

  void _backspaceAtStart(int i) {
    final before = fields.length;
    final r = body.backspaceAtStart(i);
    _setBody(r.body);
    _afterStructure(max(0, i - 1), before, r.caret);
  }

  /// Después de partir / unir párrafos: igualar la cantidad de campos, poner el cursor y avisar.
  void _afterStructure(int from, int before, int caretG) {
    final delta = body.paras.length - before;
    if (delta > 0) {
      for (var k = 0; k < delta; k++) {
        fields.insert(from + 1 + k, _newField(from + 1 + k));
      }
    } else if (delta < 0) {
      final gone = fields.sublist(from + 1, from + 1 - delta);
      fields.removeRange(from + 1, from + 1 - delta);
      _disposeLater(gone);
    }
    _numbers = null;
    _syncAll();
    final l = body.locate(caretG);
    focusAt(l.para, l.offset);
    onStructure();
    onEdited();
  }

  // ---- formato de carácter ----
  /// Formato del texto en el cursor / selección, para marcar los botones.
  bool fmtActive(Fmt f) {
    final (s, e) = globalSel;
    if (s != e) return body.allHave(s, e, f);
    return (pending ?? body.styleAt(s)).has(f);
  }

  int? get currentColor {
    final (s, e) = globalSel;
    return (pending ?? body.styleAt(s == e ? s : s + 1)).color;
  }

  int? get currentHighlight {
    final (s, e) = globalSel;
    return (pending ?? body.styleAt(s == e ? s : s + 1)).highlight;
  }

  /// Tamaño (pt) común de lo seleccionado o del cursor; null si es automático o mixto.
  double? get currentSize {
    final (s, e) = globalSel;
    if (s != e) return body.commonSize(s, e);
    return (pending ?? body.styleAt(s)).size;
  }

  /// Hay tamaños distintos en la selección (la barra no muestra ninguno).
  bool get mixedSize {
    final (s, e) = globalSel;
    if (s == e) return false;
    final c = body.commonSize(s, e);
    if (c != null) return false;
    final sizes = <double?>{};
    var base = 0;
    for (final p in body.paras) {
      var pos = base;
      for (final r in p.runs) {
        final a = pos, b = pos + r.text.length;
        pos = b;
        if (r.text.isNotEmpty && a < e && b > s) sizes.add(r.style.size);
      }
      base += p.length + 1;
    }
    return sizes.length > 1;
  }

  void setSize(double? pt) {
    final (s, e) = globalSel;
    if (s == e) {
      pending = (pending ?? body.styleAt(s)).withSize(pt);
      onFocus();
      return;
    }
    _apply(body.setSize(s, e, pt));
    onStructure();
  }

  /// Salta al tamaño anterior / siguiente de [kSizes] (desde el automático de [autoPt]).
  void stepSize(int dir, double autoSize) {
    final cur = currentSize ?? autoSize;
    final next = dir > 0 ? kSizes.where((x) => x > cur) : kSizes.where((x) => x < cur);
    if (next.isEmpty) return;
    setSize(dir > 0 ? next.first : next.last);
  }

  void toggleFmt(Fmt f) {
    final (s, e) = globalSel;
    if (s == e) {
      pending = (pending ?? body.styleAt(s)).withFmt(f, !(pending ?? body.styleAt(s)).has(f));
      onFocus();
      return;
    }
    _apply(body.toggle(s, e, f));
  }

  void setColor(int? c) {
    final (s, e) = globalSel;
    if (s == e) {
      pending = (pending ?? body.styleAt(s)).withColor(c);
      onFocus();
      return;
    }
    _apply(body.setColor(s, e, c));
  }

  void setHighlight(int? c) {
    if (c != null) lastHighlight = c;
    final (s, e) = globalSel;
    if (s == e) {
      pending = (pending ?? body.styleAt(s)).withHighlight(c);
      onFocus();
      return;
    }
    _apply(body.setHighlight(s, e, c));
  }

  // ---- formato de párrafo ----
  Para get activePara => body.paras[active];

  void setParaStyle(ParaStyle st) => _applyPara((s, e) => body.setParaStyle(s, e, st));
  void setList(ListKind k) => _applyPara((s, e) => body.setList(s, e, k));
  void setAlign(ParaAlign a) => _applyPara((s, e) => body.setAlign(s, e, a));
  void indentBy(int d) => _applyPara((s, e) => body.indent(s, e, d));

  void toggleChecked(int i) {
    _setBody(body.setChecked(i, !body.paras[i].checked));
    _syncAll();
    onStructure();
    onEdited();
  }

  void _applyPara(RichBody Function(int, int) f) {
    final (s, e) = globalSel;
    _apply(f(s, e));
    onStructure();
  }

  void _apply(RichBody b) {
    _setBody(b);
    _syncAll();
    onFocus();
    onEdited();
  }
}
