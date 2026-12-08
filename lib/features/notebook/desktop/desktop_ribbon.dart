import 'package:flutter/material.dart';

import '../../../l10n/l10n.dart';
import '../../editor/page_editor/page_editor.dart';
import 'desk_actions.dart';
import 'desk_button.dart';
import 'desktop_ribbon_tabs.dart';

/// Cinta de una sola fila bajo la barra de título: a la izquierda las pestañas (Inicio, Dibujar, Insertar, Página,
/// Vista) y al lado el contenido de la elegida. Se redibuja con `editor.chrome`; sin editor queda deshabilitada.
class DesktopRibbon extends StatefulWidget {
  const DesktopRibbon({super.key, required this.actions, required this.refresh});
  final DeskActions actions;

  /// Cambia cuando puede cambiar el marcador de la hoja que se ve (hoja, estructura).
  final Listenable refresh;

  @override
  State<DesktopRibbon> createState() => _DesktopRibbonState();
}

class _DesktopRibbonState extends State<DesktopRibbon> {
  RibbonTab _tab = RibbonTab.home; // no se guarda: siempre arranca en Inicio
  bool _hadText = false; // había un bloque de texto con foco en el cuadro anterior

  String _name(L l, RibbonTab t) => switch (t) {
    RibbonTab.home => l.deskTabHome,
    RibbonTab.draw => l.deskTabDraw,
    RibbonTab.insert => l.deskTabInsert,
    RibbonTab.page => l.deskTabPage,
    RibbonTab.view => l.deskTabView,
  };

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l = context.l10n;
    final a = widget.actions;
    final PageEditorState? ed = a.editor();
    return Container(
      key: const Key('desktopRibbon'),
      height: 44,
      margin: const EdgeInsets.fromLTRB(10, 0, 10, 8),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: cs.surfaceContainer,
        border: Border.all(color: cs.outlineVariant),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          for (final t in RibbonTab.values)
            Padding(
              padding: const EdgeInsets.only(right: 2),
              child: TextButton(
                key: ValueKey('ribbon-tab-${t.name}'),
                onPressed: () => setState(() => _tab = t),
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 30),
                  fixedSize: const Size.fromHeight(30),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
                  backgroundColor: _tab == t ? cs.secondaryContainer : null,
                  foregroundColor: _tab == t ? cs.onSecondaryContainer : cs.onSurfaceVariant,
                  textStyle: TextStyle(fontSize: 13, fontWeight: _tab == t ? FontWeight.w500 : FontWeight.w400),
                ),
                child: Text(_name(l, t)),
              ),
            ),
          const DeskDivider(),
          Expanded(
            child: ListenableBuilder(
              listenable: Listenable.merge([widget.refresh, ?ed?.chrome, ?ed?.textFields.tick]),
              builder: (context, _) {
                // al enfocar un bloque de texto la cinta salta sola a Inicio, donde está el formato
                final hasText = ed?.textFields.focused != null;
                if (hasText && !_hadText && _tab != RibbonTab.home) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) setState(() => _tab = RibbonTab.home);
                  });
                }
                _hadText = hasText;
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DeskRibbonContent(tab: _tab, ed: ed, a: a),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
