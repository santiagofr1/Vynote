import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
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
          // flecha para volver a la biblioteca (también Archivo → Volver y Ctrl+W)
          IconButton(
            key: const Key('back'),
            tooltip: '${context.l10n.deskBackToLibrary} (Ctrl+W)',
            onPressed: actions.leave,
            icon: const Icon(Symbols.arrow_back, size: 20, weight: 300),
            style: IconButton.styleFrom(
              minimumSize: const Size(32, 32),
              fixedSize: const Size(32, 32),
              padding: EdgeInsets.zero,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
            ),
          ),
          Container(width: 1, height: 18, margin: const EdgeInsets.symmetric(horizontal: 4), color: cs.outlineVariant),
          DesktopMenuBar(actions: actions, reading: reading),
          Expanded(child: Center(child: title)),
          if (exitReading != null) ...[exitReading!, const SizedBox(width: 8)],
          SizedBox(width: 260, height: 32, child: searchField),
        ],
      ),
    );
  }
}
