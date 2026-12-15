import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/domain/domain.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/metrics.dart';
import '../../../l10n/language_settings.dart';
import '../../../rendering/text_layout.dart';
import '../spell/spell_bubble.dart';
import '../spell/spell_menu.dart';
import '../spell/spell_service.dart';
import 'rich_editing/rich_editing.dart';

/// Campos de edición (uno por párrafo, con su foco) de los bloques de texto de una página.
class TextFields {
  TextFields({required this.onFocusChange, required this.onLeftEmpty, required this.onEdited});

  /// Hay que redibujar (foco, párrafos nuevos, listas).
  final VoidCallback onFocusChange;

  /// Se salió de un bloque vacío: hay que borrarlo.
  final void Function(String id) onLeftEmpty;

  /// Se escribió / formateó un bloque: crece la hoja y se guarda.
  final void Function(TextBlock t) onEdited;

  /// Cambia con el foco, la selección y el formato: la barra de formato lo escucha.
  final tick = ValueNotifier(0);

  /// Último bloque donde se escribió o tuvo foco (el teclado vuelve ahí).
  String? lastEdited;

  late NotebookDoc doc;
  final _eds = <String, BlockEditor>{};

  /// Arma los campos de todos los textos de [p] (y suelta los de la página anterior).
  void attach(NotebookDoc p) {
    for (final id in _eds.keys.toList()) {
      _unbind(id);
    }
    doc = p;
    for (final t in p.texts.values) {
      _bind(t);
    }
  }

  /// Arma los campos de los textos de la página que todavía no tienen (hojas que se cargaron).
  void adoptNew() {
    for (final t in doc.texts.values.toList()) {
      if (!_eds.containsKey(t.id)) _bind(t);
    }
  }

  /// Suelta los campos de los textos que ya no están en la página (hojas que se descargaron).
  void releaseGone() {
    for (final id in _eds.keys.toList()) {
      if (!doc.texts.containsKey(id)) _unbind(id);
    }
  }

  BlockEditor? editor(String id) => _eds[id];

  /// El punto [global] (pantalla) está sobre el texto de algún bloque.
  bool textAt(Offset global) => _eds.values.any((e) => e.containsGlobal(global));
  bool get anyFocused => _eds.values.any((e) => e.hasFocus);

  /// El bloque que tiene el foco ahora.
  BlockEditor? get focused {
    for (final e in _eds.values) {
      if (e.hasFocus) return e;
    }
    return null;
  }

  /// El bloque al que se le aplican formato y herramientas: el que tiene el foco o, si no, el que tiene un rango
  /// seleccionado (con la herramienta Seleccionar o con Shift / Ctrl+A) aunque no tenga el foco.
  BlockEditor? get target {
    final f = focused;
    if (f != null) return f;
    for (final e in _eds.values) {
      if (e.across != null) return e;
    }
    return null;
  }

  /// Selecciona el rango [a, b] del texto [id] sin pedir el foco (herramienta Seleccionar); suelta el de los demás.
  void selectRange(String id, int a, int b) {
    final ed = _eds[id];
    if (ed == null) return;
    for (final o in _eds.values) {
      if (o != ed && o.across != null) {
        o.selectAcross(0, 0);
      }
    }
    ed.selectAcross(a, b);
    _notify();
  }

  /// Suelta todos los rangos seleccionados sin foco.
  void clearRanges() {
    var any = false;
    for (final e in _eds.values) {
      if (e.across != null && !e.hasFocus) {
        e.selectAcross(0, 0);
        any = true;
      }
    }
    if (any) _notify();
  }

  void _notify() => tick.value++;

  void _bind(TextBlock t) {
    late final BlockEditor ed;
    ed = BlockEditor(
      t,
      onStructure: () {
        _notify();
        onFocusChange();
      },
      onEdited: () {
        doc.markDirtyElement(ed.block); // cambió su contenido: la hoja se guarda
        lastEdited = ed.block.id;
        _notify();
        onEdited(ed.block);
      },
      onFocus: () {
        if (ed.hasFocus) lastEdited = ed.block.id;
        _notify();
        onFocusChange();
        if (!ed.hasFocus) {
          // pasó de un párrafo a otro del mismo bloque: se mira recién después del cuadro
          WidgetsBinding.instance.addPostFrameCallback((_) {
            final cur = _eds[ed.block.id];
            if (cur == ed && !ed.hasFocus && ed.body.isBlank && doc.texts.containsKey(ed.block.id)) {
              onLeftEmpty(ed.block.id);
            }
          });
        }
      },
    );
    _eds[t.id] = ed;
  }

  void _unbind(String id) {
    final e = _eds.remove(id);
    if (e == null) return;
    // los campos todavía están en pantalla este frame: se liberan después
    WidgetsBinding.instance.addPostFrameCallback((_) => e.dispose());
  }

  /// Pone (o saca, si [t] es null) un bloque de texto en la página, con sus campos de edición.
  void put(String id, TextBlock? t) {
    if (t == null) {
      doc.texts.remove(id);
      _unbind(id);
      return;
    }
    doc.texts[id] = t;
    final e = _eds[id];
    if (e == null) {
      _bind(t);
    } else if (!identical(e.block, t) && e.block.body != t.body) {
      e.replaceModel(t);
    } else {
      e.block = t;
    }
  }

  /// Foca el último párrafo del bloque [id] y abre el teclado.
  void focusEnd(String id) {
    _eds[id]?.focusEnd();
    showKeyboard();
  }

  void dispose() {
    for (final e in _eds.values) {
      e.dispose();
    }
    tick.dispose();
  }
}

/// Pide al sistema que muestre el teclado (el foco solo no alcanza si se lo ocultó a mano).
void showKeyboard() {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    SystemChannels.textInput.invokeMethod<void>('TextInput.show').catchError((_) {});
  });
}

/// Un bloque de texto sobre la hoja. Solo se toca en modo texto; ahí aparece la agarradera para moverlo.
class TextBlockView extends StatelessWidget {
  final TextBlock block;
  final BlockEditor editor;
  final double scale;
  final double line; // alto del renglón (unidades de la hoja donde está)
  final bool textMode, selected;
  final bool free; // texto suelto del lienzo: se mueve con la agarradera (en las hojas el texto es un flujo)
  final ValueChanged<Offset> onHandleDrag; // delta en píxeles de pantalla
  final VoidCallback onHandleDragEnd;
  const TextBlockView({
    super.key,
    required this.block,
    required this.editor,
    required this.scale,
    required this.line,
    required this.textMode,
    required this.selected,
    required this.free,
    required this.onHandleDrag,
    required this.onHandleDragEnd,
  });

  @override
  Widget build(BuildContext context) {
    final t = block;
    final lang = LanguageScope.maybeOf(context, listen: true);
    editor
      ..line = line
      ..scale = scale
      // corrector: el idioma de la escritura (o el de la app), el ajuste y la lista personal
      ..spellLang = lang?.effectiveInk(Localizations.localeOf(context).languageCode) ?? Localizations.localeOf(context).languageCode
      ..spellOn = lang?.spellCheck ?? true
      ..spellIgnore = lang?.spellIgnore ?? const {};
    final focused = editor.hasFocus && textMode;
    final view = Positioned(
      left: t.x * scale,
      top: t.y * scale,
      width: t.w * scale,
      child: _transformed(
        IgnorePointer(
          ignoring: !textMode,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                // el texto va de corrido sobre la hoja, como en un procesador de texto: sin recuadro al escribir (#59)
                decoration: selected
                    ? BoxDecoration(color: const Color(0x1A2F5BD3), borderRadius: BorderRadius.circular(3))
                    // nunca null: con null el Container saca su DecoratedBox y, al tomar el foco, los campos se arman
                    // de nuevo: el campo nuevo queda con el foco pero sin conexión con el teclado (no se puede escribir)
                    : const BoxDecoration(),
                // Listener (no entra a la arena de gestos): mira el dedo para la selección entre párrafos
                child: Listener(
                  behavior: HitTestBehavior.translucent,
                  onPointerDown: editor.pointerDown,
                  onPointerMove: editor.pointerMove,
                  onPointerUp: editor.pointerUp,
                  onPointerCancel: editor.pointerUp,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [for (var i = 0; i < editor.fields.length; i++) _paraRow(i)],
                  ),
                ),
              ),
              if (free && textMode && (focused || !desktopUi)) // solo en el lienzo; en PC, en el bloque que se está escribiendo (#59)
                Positioned(
                  left: -30,
                  top: 0,
                  child: GestureDetector(
                    onPanUpdate: (d) => onHandleDrag(d.delta),
                    onPanEnd: (_) => onHandleDragEnd(),
                    child: SizedBox(
                      width: 26,
                      height: max(line * scale, 28),
                      child: const Icon(Symbols.drag_indicator, size: 20, color: Color(0x99777777)),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    return view;
  }

  /// Con escala o giro el campo se edita con la MISMA transformación (un [Transform] alrededor del bloque: el foco, el cursor y
  /// los toques siguen andando porque Flutter los lleva por la matriz; es lo más robusto y el texto se ve igual que sin
  /// editar). La escala sale desde la esquina de arriba a la izquierda y el giro es alrededor del centro del rectángulo ya
  /// escalado, el mismo que mide el modelo (`textRect`).
  Widget _transformed(Widget child) {
    final t = block;
    if (!t.transformed) return child;
    final r = textRect(t, line);
    final c = Offset(r.width / 2, r.height / 2) * scale;
    final m = Matrix4.identity()
      ..translateByDouble(c.dx, c.dy, 0, 1)
      ..rotateZ(t.angle)
      ..translateByDouble(-c.dx, -c.dy, 0, 1)
      ..scaleByDouble(t.scale, t.scale, 1, 1);
    return Transform(transform: m, child: child);
  }

  /// La fila del párrafo [i], reusada mientras no cambie nada de lo que la define: con el mismo widget Flutter no
  /// reconstruye el campo, y al escribir solo se rearma el párrafo que cambió (con cientos de párrafos pegados,
  /// rearmarlos todos en cada tecla trababa la app, #61).
  Widget _paraRow(int i) {
    final f = editor.fields[i], pl = editor.layoutFor(i);
    final key = (
      i,
      block.id,
      line * scale,
      pl.base,
      pl.strut,
      pl.indent,
      pl.markerWidth,
      pl.marker,
      pl.lines,
      pl.align,
      pl.para.list,
      pl.para.checked,
    );
    final cached = _rows[f];
    if (cached != null && cached.$1 == key) return cached.$2;
    // con `Builder`: la fila se guarda en caché y no debe retener el contexto de un armado viejo
    final w = Builder(key: ValueKey(f.ctl), builder: (context) => _buildRow(context, i, f, pl));
    _rows[f] = (key, w);
    return w;
  }

  static final _rows = Expando<(Object, Widget)>('filas de párrafo');

  /// Sin ningún borde: el tema general les pone a los campos uno redondeado al tener el foco, que marcaba el
  /// renglón donde se escribe (#59).
  static final _deskField = const InputDecoration.collapsed(
    hintText: '',
    border: InputBorder.none,
  ).copyWith(focusedBorder: InputBorder.none, enabledBorder: InputBorder.none);

  Widget _buildRow(BuildContext context, int i, ParaField f, ParaLayout pl) {
    final h = line * scale;
    // pasa por `RichController.value` como si lo hubiera escrito la persona (con deshacer y formato)
    void replace(SpellIssue issue, String word) {
      final c = f.ctl;
      c.value = c.value.copyWith(
        text: c.text.replaceRange(1 + issue.start, 1 + issue.end, word),
        selection: TextSelection.collapsed(offset: 1 + issue.start + word.length),
        composing: TextRange.empty,
      );
    }

    void ignore(String word) {
      editor.spellIgnore = {...editor.spellIgnore, word.toLowerCase()};
      LanguageScope.maybeOf(context)?.addSpellIgnore(word);
      f.spell?.schedule(f.ctl.content);
    }

    Widget marker = const SizedBox.shrink();
    if (pl.marker != null) {
      marker = Text(pl.marker!, style: pl.base, strutStyle: pl.strut);
    } else if (pl.para.list == ListKind.checklist) {
      final side = checkboxSide(line) * scale;
      marker = GestureDetector(
        key: Key('check-${block.id}-$i'),
        behavior: HitTestBehavior.opaque,
        onTap: () => editor.toggleChecked(i),
        child: Align(
          alignment: Alignment.centerLeft,
          child: CustomPaint(size: Size(side, side), painter: _CheckPainter(pl.para.checked)),
        ),
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: pl.indent),
        SizedBox(width: pl.markerWidth, height: pl.marker != null ? h * pl.lines : h, child: marker),
        Expanded(
          child: Focus(
            canRequestFocus: false,
            onKeyEvent: (_, e) => editor.handleKey(f.ctl.index, e) ? KeyEventResult.handled : KeyEventResult.ignored,
            child: SpellBubble(
              controller: f.ctl,
              focus: f.focus,
              issues: () => f.ctl.spell,
              lead: 1,
              issuesChanged: f.spell,
              onReplace: replace,
              onIgnore: ignore,
              child: TextField(
                key: Key('para-${block.id}-$i'),
                controller: f.ctl,
                focusNode: f.focus,
                maxLines: null,
                textAlign: pl.align,
                style: pl.base,
                strutStyle: pl.strut,
                decoration: _deskField,
                cursorColor: kAccent,
                // no se usa `spellCheckConfiguration`: pisaría el `buildTextSpan` del controlador y se perdería el formato
                contextMenuBuilder: (ctx, state) =>
                    spellContextMenu(ctx, state, issues: f.ctl.spell, lead: 1, onReplace: replace, onIgnore: ignore),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _CheckPainter extends CustomPainter {
  final bool checked;
  _CheckPainter(this.checked);
  @override
  void paint(Canvas c, Size s) => paintCheckbox(c, Offset.zero & s, checked, kInk);
  @override
  bool shouldRepaint(_CheckPainter o) => o.checked != checked;
}
