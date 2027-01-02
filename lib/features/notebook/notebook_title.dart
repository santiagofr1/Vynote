import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/domain.dart';
import '../../core/theme/glass_style.dart';
import '../../l10n/l10n.dart';

/// Nombre del cuaderno (siempre arriba a la izquierda) y la hoja que se ve: "2 / 5".
class NotebookTitle extends StatelessWidget {
  const NotebookTitle({
    super.key,
    required this.nb,
    required this.doc,
    required this.curSheet,
    required this.refresh,
    required this.onRename,
    this.desktop = false,
  });
  final Notebook nb;

  /// El documento abierto (null mientras carga o se cambia de sección) y la hoja que se ve.
  final NotebookDoc? Function() doc;
  final int Function() curSheet;

  /// Cambia la hoja que se ve o la estructura.
  final Listenable refresh;
  final VoidCallback onRename;

  /// Barra de título de escritorio: va centrado y sin el contador de hojas (lo muestra la barra de estado).
  final bool desktop;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: desktop ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: desktop ? MainAxisSize.min : MainAxisSize.max,
          children: [
            Flexible(
              child: Tooltip(
                message: context.l10n.libraryRenameNotebook,
                child: InkWell(
                  key: const Key('nbTitleTap'),
                  borderRadius: BorderRadius.circular(8),
                  onTap: onRename,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    child: Text(
                      nb.name,
                      key: const Key('nbTitle'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: desktop
                          ? TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: GlassStyle.from(context).text)
                          : TextStyle(fontSize: 18, fontWeight: FontWeight.w500, color: cs.onSurface),
                    ),
                  ),
                ),
              ),
            ),
            if (nb.favorite)
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: Icon(Symbols.star, size: 18, fill: 1, color: cs.primary),
              ),
            if (nb.pin != null)
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Icon(Symbols.lock, size: 16, weight: 400, color: cs.onSurfaceVariant),
              ),
          ],
        ),
        if (!desktop && doc() != null && !nb.canvas)
          ListenableBuilder(
            listenable: refresh,
            builder: (_, _) {
              // solo la hoja actual y el total: el título de la hoja (ej. el nombre del PDF importado) no va acá
              return Text(
                context.l10n.notebookSheetCounter(curSheet() + 1, doc()!.sheetCount),
                key: const Key('sheetCounter'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
              );
            },
          ),
      ],
    );
  }
}

/// Campo de búsqueda de la barra de arriba. En escritorio ([desktop]) es más bajo, no toma el foco solo
/// (se lo da Ctrl+F con [focusNode]) y trae una X para cerrar la búsqueda ([onClose]).
class NotebookSearchField extends StatelessWidget {
  const NotebookSearchField({
    super.key,
    required this.controller,
    required this.nbName,
    required this.onChanged,
    this.desktop = false,
    this.focusNode,
    this.onClose,
  });
  final TextEditingController controller;
  final String nbName;
  final ValueChanged<String> onChanged;
  final bool desktop;
  final FocusNode? focusNode;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) => TextField(
    key: const Key('searchField'),
    controller: controller,
    focusNode: focusNode,
    autofocus: !desktop,
    style: desktop ? const TextStyle(fontSize: 13) : null,
    decoration: InputDecoration(
      hintText: context.l10n.notebookSearchIn(nbName),
      prefixIcon: Icon(Symbols.search, weight: 300, size: desktop ? 18 : 24),
      prefixIconConstraints: desktop ? const BoxConstraints(minWidth: 36, minHeight: 32) : null,
      suffixIcon: desktop && onClose != null
          ? ListenableBuilder(
              listenable: controller,
              builder: (_, _) => controller.text.isEmpty
                  ? const SizedBox.shrink()
                  : IconButton(
                      key: const Key('searchClear'),
                      tooltip: context.l10n.notebookSearchClose,
                      iconSize: 16,
                      padding: EdgeInsets.zero,
                      onPressed: onClose,
                      icon: const Icon(Symbols.close, weight: 300),
                    ),
            )
          : null,
      suffixIconConstraints: desktop ? const BoxConstraints(minWidth: 32, minHeight: 32) : null,
      isDense: true,
      contentPadding: EdgeInsets.symmetric(vertical: desktop ? 6 : 10),
    ),
    onChanged: onChanged,
  );
}
