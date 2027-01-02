import 'package:material_ui/material_ui.dart';

import '../../../../core/domain/domain.dart';
import '../../../../l10n/language_settings.dart';
import '../../../../shared/ui/atoms/glass_panel.dart';
import '../../../editor/page_editor/page_editor.dart';
import '../desk_actions.dart';
import '../molecules/panel_tabs.dart';
import '../tabs.dart';
import 'draw_tab.dart';
import 'insert_tab.dart';
import 'text_tab.dart';
import 'view_tab.dart';

/// Panel de herramientas de la derecha. La pestaña sigue sola a la herramienta que se elige y salta a Texto al entrar
/// en un bloque de texto.
class ToolPanel extends StatefulWidget {
  const ToolPanel({super.key, required this.actions, required this.tab, required this.refresh, required this.width});
  final DeskActions actions;
  final ValueNotifier<ToolTab> tab;
  final double width;

  /// Cambia cuando puede cambiar el marcador de la hoja que se ve (hoja, estructura).
  final Listenable refresh;

  @override
  State<ToolPanel> createState() => _ToolPanelState();
}

class _ToolPanelState extends State<ToolPanel> {
  Tool? _lastTool;
  bool _hadText = false; // había un bloque de texto con foco en el cuadro anterior

  /// Pasa a la pestaña que corresponde después del cuadro (no se puede avisar durante el armado).
  void _follow(ToolTab t) => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) widget.tab.value = t;
  });

  @override
  Widget build(BuildContext context) {
    final a = widget.actions;
    final ed = a.editor();
    return GlassPanel(
      key: const Key('deskToolPanel'),
      width: widget.width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ValueListenableBuilder(
            valueListenable: widget.tab,
            builder: (_, t, _) => PanelTabs(value: t, onChanged: (v) => widget.tab.value = v),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: Listenable.merge([widget.tab, widget.refresh, ?ed?.chrome, ?ed?.textFields.tick]),
              builder: (context, _) {
                final tool = ed?.tools.tool;
                final hasText = ed?.textFields.target != null;
                if (tool != null && _lastTool != null && tool != _lastTool) {
                  _follow(ToolTab.of(tool));
                } else if (hasText && !_hadText) {
                  _follow(ToolTab.text);
                }
                _lastTool = tool ?? _lastTool;
                _hadText = hasText;
                final spell = LanguageScope.maybeOf(context)?.spellCheck ?? true;
                return SingleChildScrollView(
                  // cada pestaña arranca arriba
                  key: ValueKey(widget.tab.value),
                  child: switch (widget.tab.value) {
                    ToolTab.insert => InsertTab(a: a),
                    ToolTab.text => TextTab(ed: ed, spellOn: spell, onSpellCheck: a.spellCheck),
                    ToolTab.draw => DrawTab(ed: ed),
                    ToolTab.view => ViewTab(a: a),
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
