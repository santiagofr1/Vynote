import 'package:material_ui/material_ui.dart';

import '../../../../core/domain/domain.dart';
import '../../../../core/theme/glass_style.dart';
import '../../../../l10n/l10n.dart';
import '../../../../shared/ui/atoms/glass_panel.dart';
import '../../../../sync/sync_controller.dart';
import '../../../editor/page_editor/page_editor.dart';
import '../molecules/desk_sync_status.dart';
import '../molecules/zoom_control.dart';

/// Barra de estado de abajo: "Página n de total" y la sección a la izquierda; a la derecha la sincronización y el zoom
/// (un clic en el porcentaje lo bloquea o lo suelta).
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
    this.onSections,
  });
  final Notebook nb;
  final NotebookDoc? Function() doc;
  final int Function() curSheet;

  /// Cambia la hoja que se ve o la estructura.
  final Listenable refresh;
  final PageEditorState? Function() editor;
  final SyncController? sync;
  final VoidCallback? onOpenSync;

  /// Lista de secciones anclada al nombre (global).
  final ValueChanged<Rect>? onSections;

  @override
  Widget build(BuildContext context) {
    final g = GlassStyle.from(context);
    final style = TextStyle(fontSize: 12, color: g.text);
    final ed = editor();
    final sections = onSections;
    return GlassPanel(
      key: const Key('desktopStatusBar'),
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        children: [
          if (!nb.canvas)
            ListenableBuilder(
              listenable: refresh,
              builder: (_, _) {
                final d = doc();
                return d == null
                    ? const SizedBox.shrink()
                    : Padding(
                        padding: const EdgeInsets.only(right: 16),
                        child: Text(
                          context.l10n.deskPageOf(curSheet() + 1, d.sheetCount),
                          key: const Key('pageCounter'),
                          style: style,
                        ),
                      );
              },
            ),
          if (sections != null)
            Flexible(
              child: Builder(
                builder: (c) => InkWell(
                  key: const Key('sectionsButton'),
                  borderRadius: BorderRadius.circular(kGlassControlRadius),
                  onTap: () {
                    final b = c.findRenderObject() as RenderBox;
                    sections(b.localToGlobal(Offset.zero) & b.size);
                  },
                  child: ListenableBuilder(
                    listenable: refresh,
                    builder: (_, _) => Text(
                      context.l10n.deskSectionLabel(nb.activeSection.name),
                      key: const Key('sectionName'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: style,
                    ),
                  ),
                ),
              ),
            ),
          const Spacer(),
          if (sync != null && onOpenSync != null) DeskSyncStatus(sync: sync!, onTap: onOpenSync!),
          if (ed != null) ...[const SizedBox(width: 12), ZoomControl(ed: ed, percentKey: const Key('statusZoom'))],
        ],
      ),
    );
  }
}
