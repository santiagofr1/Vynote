import 'package:material_ui/material_ui.dart';

import '../../../core/theme/metrics.dart';
import '../../../l10n/l10n.dart';
import '../../../rendering/text_layout.dart';
import 'spell_service.dart';

/// Controlador de los campos de texto plano (notas adhesivas) que subraya en rojo ondulado las palabras de [spell].
class SpellTextController extends TextEditingController {
  SpellTextController({super.text});

  List<SpellIssue> get spell => _spell;
  List<SpellIssue> _spell = const [];
  set spell(List<SpellIssue> v) {
    _spell = v;
    notifyListeners();
  }

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    final t = text;
    final bad = [for (final i in _spell) if (i.start >= 0 && i.end <= t.length && i.start < i.end) i];
    // mientras se compone una palabra (teclado del celular) se deja el armado de siempre
    if (bad.isEmpty || (withComposing && value.isComposingRangeValid)) {
      return super.buildTextSpan(context: context, style: style, withComposing: withComposing);
    }
    const wavy = TextStyle(
      decoration: TextDecoration.underline,
      decorationStyle: TextDecorationStyle.wavy,
      decorationColor: kSpellError,
      decorationThickness: 1.4,
    );
    final kids = <InlineSpan>[];
    var pos = 0;
    for (final i in bad) {
      if (i.start < pos) continue;
      if (i.start > pos) kids.add(TextSpan(text: t.substring(pos, i.start)));
      kids.add(TextSpan(text: t.substring(i.start, i.end), style: wavy));
      pos = i.end;
    }
    if (pos < t.length) kids.add(TextSpan(text: t.substring(pos)));
    return TextSpan(style: style, children: kids);
  }
}

/// Menú contextual de un campo con corrector: si el toque cae sobre una palabra mal escrita, antepone las sugerencias y
/// "Ignorar" a los botones de siempre. [lead] es la cantidad de caracteres que el campo tiene antes del contenido chequeado
/// (1 en los párrafos, por el carácter guía).
Widget spellContextMenu(
  BuildContext context,
  EditableTextState state, {
  required List<SpellIssue> issues,
  required int lead,
  required void Function(SpellIssue issue, String word) onReplace,
  required void Function(String word) onIgnore,
}) {
  // en PC el clic derecho no mueve el cursor: la palabra es la que está bajo el clic
  final int at = desktopUi
      ? state.renderEditable.getPositionForPoint(state.contextMenuAnchors.primaryAnchor).offset
      : state.textEditingValue.selection.start;
  final issue = issueAt(issues, at - lead);
  final items = <ContextMenuButtonItem>[];
  if (issue != null) {
    final text = state.textEditingValue.text;
    final from = lead + issue.start, to = lead + issue.end;
    if (to <= text.length) {
      for (final s in issue.suggestions.take(4)) {
        items.add(
          ContextMenuButtonItem(
            label: s,
            onPressed: () {
              onReplace(issue, s);
              state.hideToolbar();
            },
          ),
        );
      }
      final word = text.substring(from, to);
      items.add(
        ContextMenuButtonItem(
          label: context.l10n.spellIgnore,
          onPressed: () {
            onIgnore(word);
            state.hideToolbar();
          },
        ),
      );
    }
  }
  return AdaptiveTextSelectionToolbar.buttonItems(
    anchors: state.contextMenuAnchors,
    buttonItems: [...items, ...state.contextMenuButtonItems],
  );
}
