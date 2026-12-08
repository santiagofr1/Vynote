import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/domain/domain.dart';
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
  });
  final Notebook nb;

  /// El documento abierto (null mientras carga o se cambia de sección) y la hoja que se ve.
  final NotebookDoc? Function() doc;
  final int Function() curSheet;

  /// Cambia la hoja que se ve o la estructura.
  final Listenable refresh;
  final VoidCallback onRename;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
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
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w500, color: cs.onSurface),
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
        if (doc() != null && !nb.canvas)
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

/// Campo de búsqueda de la barra de arriba.
class NotebookSearchField extends StatelessWidget {
  const NotebookSearchField({super.key, required this.controller, required this.nbName, required this.onChanged});
  final TextEditingController controller;
  final String nbName;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => TextField(
    key: const Key('searchField'),
    controller: controller,
    autofocus: true,
    decoration: InputDecoration(
      hintText: context.l10n.notebookSearchIn(nbName),
      prefixIcon: const Icon(Symbols.search, weight: 300),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(vertical: 10),
    ),
    onChanged: onChanged,
  );
}
