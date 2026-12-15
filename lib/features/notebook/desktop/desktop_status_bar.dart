import 'package:material_ui/material_ui.dart';

import '../../../core/domain/domain.dart';
import '../../../l10n/l10n.dart';
import '../../../sync/sync_controller.dart';
import '../../editor/page_editor/page_editor.dart';
import 'desk_sync_status.dart';

/// Barra de estado de abajo (28 px): "Página n de total" a la izquierda; a la derecha la sincronización y el zoom
/// (un clic en el zoom lo bloquea o lo suelta).
class DesktopStatusBar extends StatelessWidget {
  const DesktopStatusBar({
    super.key,
    required this.nb,
    required this.doc,
    required this.curSheet,
    required this.refresh,
    required this.editor,
    this.sync,
    this.onOpenSync,
  });
  final Notebook nb;
  final NotebookDoc? Function() doc;
  final int Function() curSheet;

  /// Cambia la hoja que se ve o la estructura.
  final Listenable refresh;
  final PageEditorState? Function() editor;
  final SyncController? sync;
  final VoidCallback? onOpenSync;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final style = TextStyle(fontSize: 12, color: cs.onSurfaceVariant);
    final ed = editor();
    return Container(
      key: const Key('desktopStatusBar'),
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        border: Border(top: BorderSide(color: cs.outlineVariant)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (!nb.canvas)
            ListenableBuilder(
              listenable: refresh,
              builder: (_, _) {
                final d = doc();
                return d == null ? const SizedBox.shrink() : Text(context.l10n.deskPageOf(curSheet() + 1, d.sheetCount), style: style);
              },
            ),
          const Spacer(),
          if (sync != null && onOpenSync != null) DeskSyncStatus(sync: sync!, onTap: onOpenSync!),
          if (ed != null)
            ListenableBuilder(
              listenable: ed.chrome,
              builder: (_, _) => Tooltip(
                message: context.l10n.deskLockZoom,
                child: InkWell(
                  key: const Key('statusZoom'),
                  borderRadius: BorderRadius.circular(4),
                  onTap: ed.toggleZoomLock,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    child: Text(
                      context.l10n.deskZoomPercent((ed.tools.zoom * 100).round()),
                      style: style.copyWith(fontWeight: ed.tools.zoomLocked ? FontWeight.w600 : null),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
