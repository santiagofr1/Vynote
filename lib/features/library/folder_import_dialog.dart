import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';

/// Progreso de la importación de una carpeta: (hechos, total, nombre actual); con "Cancelar".
class FolderImportDialog extends StatelessWidget {
  const FolderImportDialog({super.key, required this.progress, required this.onCancel});
  final ValueListenable<(int, int, String)> progress;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.l10n.libraryImportingFolder),
    content: SizedBox(
      width: 320, // ancho fijo y renglón del nombre siempre reservado: el diálogo no cambia con el avance
      child: ValueListenableBuilder(
        valueListenable: progress,
        builder: (ctx, v, _) {
          final style = TextStyle(color: Theme.of(ctx).colorScheme.onSurfaceVariant);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LinearProgressIndicator(value: v.$2 == 0 ? null : v.$1 / v.$2, borderRadius: BorderRadius.circular(4)),
              const SizedBox(height: 12),
              Text(ctx.l10n.exportFolderProgress(v.$1 < v.$2 ? v.$1 + 1 : v.$2, v.$2), maxLines: 1, style: style),
              Text(
                v.$3.isEmpty ? ' ' : v.$3,
                style: style.copyWith(fontSize: 12),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          );
        },
      ),
    ),
    actions: [
      TextButton(key: const Key('cancelFolderImport'), onPressed: onCancel, child: Text(context.l10n.commonCancel)),
    ],
  );
}
