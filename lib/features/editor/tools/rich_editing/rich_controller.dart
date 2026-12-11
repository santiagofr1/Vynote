part of 'rich_editing.dart';

/// Controlador del campo de UN párrafo. Muestra el párrafo con su formato ([buildTextSpan]) y
/// pasa lo que se escribe al modelo ([BlockEditor]) antes de aceptarlo.
class RichController extends TextEditingController {
  RichController(this.ed, this.index, String content) : super(text: kGuide + content);

  final BlockEditor ed;
  int index;
  bool _silent = false;

  /// Pone [v] sin tratarlo como una edición del usuario.
  void setSilently(TextEditingValue v) {
    _silent = true;
    try {
      super.value = v;
    } finally {
      _silent = false;
    }
  }

  /// Palabras mal escritas del contenido del párrafo (las pone el corrector); se subrayan en [buildTextSpan].
  List<SpellIssue> get spell => _spell;
  List<SpellIssue> _spell = const [];
  set spell(List<SpellIssue> v) {
    _spell = v;
    notifyListeners();
  }

  /// Texto del párrafo (sin el carácter guía).
  String get content => text.startsWith(kGuide) ? text.substring(1) : text;

  /// Alinea el campo con el modelo (texto y formato).
  void syncFromModel() {
    final want = kGuide + ed.body.paras[index].text;
    if (text == want) {
      notifyListeners(); // solo cambió el formato: se vuelve a armar el span
      return;
    }
    final len = want.length;
    setSilently(
      TextEditingValue(
        text: want,
        selection: TextSelection(
          baseOffset: selection.baseOffset.clamp(1, len),
          extentOffset: selection.extentOffset.clamp(1, len),
        ),
      ),
    );
  }

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) =>
      ed
          .layoutFor(index)
          .span(lead: kGuide, sel: ed.acrossLocal(index), misspelled: [for (final s in _spell) (s.start, s.end)]);

  @override
  set value(TextEditingValue v) {
    if (_silent) {
      super.value = v;
      return;
    }
    var nv = v;
    if (nv.text != text) {
      // un campo que el editor ya reemplazó (el bloque se rearmó, p. ej. al pasar texto a la hoja siguiente) y que
      // todavía no se desarmó: lo que llegue ya no es de ningún párrafo
      if (index >= ed.fields.length || !identical(ed.fields[index].ctl, this)) return;
      final r = ed.userEdit(index, text, nv);
      if (r == null) return; // lo resolvió el editor (partió o unió párrafos)
      nv = r;
    }
    final len = nv.text.length;
    if (nv.selection.isValid && (nv.selection.start < 1 || nv.selection.end > len)) {
      nv = nv.copyWith(
        selection: TextSelection(
          baseOffset: nv.selection.baseOffset.clamp(1, len),
          extentOffset: nv.selection.extentOffset.clamp(1, len),
        ),
      );
    }
    final selChanged = nv.selection != selection;
    super.value = nv;
    if (selChanged) ed.selectionChanged();
  }
}

class ParaField {
  final RichController ctl;
  final FocusNode focus;
  SpellChecker? spell;
  ParaField(this.ctl, this.focus);
}
