import 'package:flutter/material.dart';

import 'desk_actions.dart';
import 'desktop_menu_bar.dart';

/// Barra de título del cuaderno de escritorio (40 px): menús, el título del cuaderno al medio, el buscador (la
/// sincronización está en la barra de estado). La ventana del sistema ya trae su barra con minimizar y cerrar: acá no hay botones de ventana.
class DesktopTitleBar extends StatelessWidget {
  const DesktopTitleBar({
    super.key,
    required this.actions,
    required this.title,
    required this.searchField,
    required this.reading,
    this.exitReading,
  });
  final DeskActions actions;

  /// El `NotebookTitle` y el `NotebookSearchField` de siempre.
  final Widget title, searchField;
  final bool reading;

  /// En modo lectura la cinta se oculta y queda este botón para salir.
  final Widget? exitReading;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      height: 40,
      color: cs.surfaceContainerLow,
      padding: const EdgeInsets.only(left: 6, right: 10),
      child: Row(
        children: [
          DesktopMenuBar(actions: actions, reading: reading),
          Expanded(child: Center(child: title)),
          if (exitReading != null) ...[exitReading!, const SizedBox(width: 8)],
          SizedBox(width: 260, height: 32, child: searchField),
        ],
      ),
    );
  }
}
