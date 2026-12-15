import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../sync/sync_controller.dart';
import '../../notebook/desktop/desk_sync_status.dart';

/// Barra de estado de abajo de la biblioteca de escritorio (28 px): cuántos cuadernos y carpetas se ven y, a la derecha,
/// el estado de la sincronización.
class DeskLibStatusBar extends StatelessWidget {
  const DeskLibStatusBar({
    super.key,
    required this.notebooks,
    required this.folders,
    required this.sync,
    required this.onOpenSync,
  });
  final int notebooks, folders;
  final SyncController sync;
  final VoidCallback onOpenSync;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l = context.l10n;
    return Container(
      key: const Key('deskLibStatusBar'),
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        border: Border(top: BorderSide(color: cs.outlineVariant)),
      ),
      child: Row(
        children: [
          Text(
            '${l.libraryNotebookCount(notebooks)} · ${l.libraryFolderCount(folders)}',
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
          ),
          const Spacer(),
          DeskSyncStatus(sync: sync, onTap: onOpenSync),
        ],
      ),
    );
  }
}
