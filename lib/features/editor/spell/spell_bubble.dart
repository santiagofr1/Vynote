import 'dart:math';

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import 'spell_service.dart';

/// Burbuja como la de Word: con el cursor sobre una palabra mal escrita aparece arriba de ella con las sugerencias.
/// Tocar una la aplica; con teclado, Tab (Shift+Tab hacia atrás) recorre las sugerencias y después Ignorar, Enter
/// aplica la resaltada, espacio la aplica y deja un espacio después, y Escape quita el resaltado (y si no hay, cierra
/// la burbuja). Cualquier otra tecla quita el resaltado y sigue al campo. Envuelve al `TextField` sin tocar su
/// diseño: la burbuja vive en el `Overlay`.
class SpellBubble extends StatefulWidget {
  const SpellBubble({
    super.key,
    required this.controller,
    required this.focus,
    required this.issues,
    required this.lead,
    this.issuesChanged,
    required this.onReplace,
    required this.onIgnore,
    required this.child,
  });

  final TextEditingController controller;
  final FocusNode focus;

  /// Palabras mal escritas vigentes (se pide de nuevo cada vez: la lista se reemplaza al chequear).
  final List<SpellIssue> Function() issues;

  /// Caracteres del campo antes del contenido chequeado (1 en los párrafos, por el carácter guía).
  final int lead;
  final Listenable? issuesChanged;
  final void Function(SpellIssue issue, String word) onReplace;
  final void Function(String word) onIgnore;
  final Widget child;

  @override
  State<SpellBubble> createState() => _SpellBubbleState();
}

class _SpellBubbleState extends State<SpellBubble> {
  final _portal = OverlayPortalController();
  final _rect = ValueNotifier<Rect?>(null);
  SpellIssue? _issue;

  /// Opción resaltada con el teclado (sugerencias y al final Ignorar); null = ninguna.
  final _hi = ValueNotifier<int?>(null);

  /// La lista de palabras sobre la que se aplicó algo: queda vieja hasta que el corrector vuelva a chequear.
  List<SpellIssue>? _appliedOn;

  /// Escape: la burbuja no vuelve hasta que cambie el cursor o el texto.
  (TextSelection, String)? _dismissed;
  bool _tracking = false;

  bool get _visible => _issue != null;

  @override
  void initState() {
    super.initState();
    _attach(widget);
    // el estado inicial (campo ya enfocado) se evalúa con el árbol armado
    SchedulerBinding.instance.addPostFrameCallback((_) => _recompute());
  }

  void _attach(SpellBubble w) {
    w.controller.addListener(_recompute);
    w.focus.addListener(_recompute);
    w.issuesChanged?.addListener(_recompute);
  }

  void _detach(SpellBubble w) {
    w.controller.removeListener(_recompute);
    w.focus.removeListener(_recompute);
    w.issuesChanged?.removeListener(_recompute);
  }

  @override
  void didUpdateWidget(SpellBubble old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller || old.focus != widget.focus || old.issuesChanged != widget.issuesChanged) {
      _detach(old);
      _attach(widget);
    }
  }

  @override
  void dispose() {
    _detach(widget);
    _rect.dispose();
    _hi.dispose();
    super.dispose();
  }

  SpellIssue? _find() {
    if (!widget.focus.hasFocus) return null;
    final list = widget.issues();
    if (identical(list, _appliedOn)) return null;
    final sel = widget.controller.selection;
    if (!sel.isValid || !sel.isCollapsed) return null;
    final text = widget.controller.text;
    final at = sel.baseOffset;
    for (final i in list) {
      if (widget.lead + i.end > text.length) continue;
      if (at >= widget.lead + i.start && at <= widget.lead + i.end) {
        if (_dismissed == (sel, text)) return null; // sigue el mismo cursor y texto con que se cerró
        return i;
      }
    }
    return null;
  }

  void _recompute() {
    if (!mounted) return;
    final d = _dismissed;
    if (d != null && d != (widget.controller.selection, widget.controller.text)) _dismissed = null;
    final i = _find();
    final was = _visible;
    final changed = i != _issue;
    _issue = i;
    if (changed || i == null) _hi.value = null;
    if (i == null) {
      if (was) {
        _portal.hide();
        _rect.value = null;
      }
      return;
    }
    if (!was) _portal.show();
    if (changed || !was) _measure();
    _startTracking();
  }

  RenderEditable? _editable() {
    RenderEditable? found;
    void visit(RenderObject o) {
      if (found != null) return;
      if (o is RenderEditable) {
        found = o;
        return;
      }
      o.visitChildren(visit);
    }

    final ro = context.findRenderObject();
    if (ro != null) visit(ro);
    return found;
  }

  /// Rectángulo de la palabra en coordenadas del Overlay, o null si todavía no se puede medir.
  Rect? _wordRect() {
    final i = _issue;
    if (i == null || !mounted) return null;
    final ed = _editable();
    final ov = Overlay.maybeOf(context)?.context.findRenderObject();
    if (ed == null || !ed.attached || !ed.hasSize || ov is! RenderBox || !ov.hasSize) return null;
    if (widget.lead + i.end > widget.controller.text.length) return null;
    final boxes = ed.getBoxesForSelection(
      TextSelection(baseOffset: widget.lead + i.start, extentOffset: widget.lead + i.end),
    );
    if (boxes.isEmpty) return null;
    final r = boxes.first.toRect();
    final tl = ov.globalToLocal(ed.localToGlobal(r.topLeft));
    final bl = ov.globalToLocal(ed.localToGlobal(r.bottomLeft));
    return Rect.fromLTRB(tl.dx, tl.dy, tl.dx + r.width, bl.dy);
  }

  void _measure() {
    final r = _wordRect();
    if (r != _rect.value) _rect.value = r;
  }

  /// Sigue a la palabra (scroll, teclado que sube) sin pedir cuadros: solo mira cuando ya hay uno.
  void _startTracking() {
    if (_tracking) return;
    _tracking = true;
    SchedulerBinding.instance.addPostFrameCallback(_track);
  }

  void _track(Duration _) {
    if (!mounted || !_visible) {
      _tracking = false;
      return;
    }
    _measure();
    SchedulerBinding.instance.addPostFrameCallback(_track);
  }

  void _apply(SpellIssue issue, String s) {
    widget.onReplace(issue, s);
    _hideApplied();
  }

  void _ignore(SpellIssue issue) {
    final text = widget.controller.text;
    widget.onIgnore(text.substring(widget.lead + issue.start, widget.lead + issue.end));
    _hideApplied();
  }

  void _hideApplied() {
    _appliedOn = widget.issues();
    _recompute();
  }

  /// Cantidad de opciones navegables: las sugerencias mostradas y Ignorar al final.
  int _count(SpellIssue i) => min(3, i.suggestions.length) + 1;

  /// Aplica la opción resaltada; con [space] el texto queda con un espacio después de la palabra.
  void _applyHi(SpellIssue i, int h, {required bool space}) {
    final n = _count(i);
    if (h < n - 1) {
      _apply(i, space ? '${i.suggestions[h]} ' : i.suggestions[h]);
      return;
    }
    final word = widget.controller.text.substring(widget.lead + i.start, widget.lead + i.end);
    _ignore(i);
    if (space) widget.onReplace(i, '$word ');
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    final i = _issue;
    if (i == null || e is! KeyDownEvent) return KeyEventResult.ignored;
    final k = HardwareKeyboard.instance;
    final key = e.logicalKey;
    final h = _hi.value;
    if (key == LogicalKeyboardKey.escape) {
      if (h != null) {
        _hi.value = null;
        return KeyEventResult.handled;
      }
      _dismissed = (widget.controller.selection, widget.controller.text);
      _recompute();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.tab && !k.isControlPressed && !k.isAltPressed) {
      final n = _count(i);
      _hi.value = k.isShiftPressed
          ? (h == null ? n - 1 : (h - 1 + n) % n)
          : (h == null ? 0 : (h + 1) % n);
      return KeyEventResult.handled;
    }
    if (h == null) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter) {
      _applyHi(i, h, space: false);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.space) {
      _applyHi(i, h, space: true);
      return KeyEventResult.handled;
    }
    // los modificadores solos no cuentan: hay que poder apretar Shift antes de Tab
    if (key == LogicalKeyboardKey.shiftLeft ||
        key == LogicalKeyboardKey.shiftRight ||
        key == LogicalKeyboardKey.controlLeft ||
        key == LogicalKeyboardKey.controlRight ||
        key == LogicalKeyboardKey.altLeft ||
        key == LogicalKeyboardKey.altRight ||
        key == LogicalKeyboardKey.metaLeft ||
        key == LogicalKeyboardKey.metaRight) {
      return KeyEventResult.ignored;
    }
    _hi.value = null;
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) => OverlayPortal(
    controller: _portal,
    overlayChildBuilder: _overlay,
    child: Focus(canRequestFocus: false, skipTraversal: true, onKeyEvent: _onKey, child: widget.child),
  );

  Widget _overlay(BuildContext ctx) {
    final ov = Overlay.of(ctx).context.findRenderObject();
    final size = ov is RenderBox && ov.hasSize ? ov.size : MediaQuery.sizeOf(ctx);
    return ListenableBuilder(
      listenable: Listenable.merge([_rect, _hi]),
      builder: (ctx, _) {
        final r = _rect.value;
        final i = _issue;
        if (r == null || i == null) return const SizedBox.shrink();
        const gap = 6.0, w = 320.0;
        final left = max(8.0, min(r.left, size.width - 8 - w));
        final above = r.top - gap >= 48;
        return Positioned(
          left: left,
          top: above ? null : r.bottom + gap,
          bottom: above ? size.height - (r.top - gap) : null,
          child: TextFieldTapRegion(child: _bubble(ctx, i)),
        );
      },
    );
  }

  Widget _bubble(BuildContext ctx, SpellIssue i) {
    final cs = Theme.of(ctx).colorScheme;
    final l = ctx.l10n;
    final hi = _hi.value;
    final nSug = min(3, i.suggestions.length);
    final btn = TextButton.styleFrom(
      visualDensity: VisualDensity.compact,
      minimumSize: const Size(0, 36),
      padding: const EdgeInsets.symmetric(horizontal: 10),
    );
    // el botón resaltado con el teclado se pinta distinto y lleva la clave spellBubbleHi
    Widget opt(int idx, Widget b) => idx == hi ? KeyedSubtree(key: const Key('spellBubbleHi'), child: b) : b;
    final hiStyle = btn.merge(
      TextButton.styleFrom(backgroundColor: cs.primaryContainer, foregroundColor: cs.onPrimaryContainer),
    );
    return Material(
      key: const Key('spellBubble'),
      elevation: 3,
      color: cs.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (i.suggestions.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  l.spellNoSuggestions,
                  style: Theme.of(ctx).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              )
            else
              for (var k = 0; k < nSug; k++)
                opt(
                  k,
                  TextButton(
                    key: Key('spellSuggest-$k'),
                    style: k == hi ? hiStyle : btn,
                    onPressed: () => _apply(i, i.suggestions[k]),
                    child: Text(i.suggestions[k], style: k == 0 ? const TextStyle(fontWeight: FontWeight.w600) : null),
                  ),
                ),
            Container(
              width: 1,
              height: 20,
              margin: const EdgeInsets.symmetric(horizontal: 4),
              color: cs.outlineVariant,
            ),
            opt(
              nSug,
              TextButton(
                key: const Key('spellBubbleIgnore'),
                style: nSug == hi ? hiStyle : btn,
                onPressed: () => _ignore(i),
                child: Text(
                  l.spellIgnore,
                  style: nSug == hi ? null : TextStyle(color: cs.onSurfaceVariant),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
