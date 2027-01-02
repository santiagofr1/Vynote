import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/glass_style.dart';
import '../../../../l10n/l10n.dart';
import '../../../editor/page_editor/page_editor.dart';

/// Alejar, porcentaje (un clic bloquea o suelta el zoom; en negrita si está bloqueado) y acercar.
class ZoomControl extends StatelessWidget {
  const ZoomControl({super.key, required this.ed, this.percentKey});
  final PageEditorState ed;
  final Key? percentKey;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final g = GlassStyle.from(context);
    Widget step(Key k, IconData icon, String tip, int dir) => IconButton(
      key: k,
      tooltip: tip,
      onPressed: () => ed.zoomStep(dir),
      icon: Icon(icon, size: 16, weight: 300, color: g.text),
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 28, height: 28),
      style: IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
    );
    return ListenableBuilder(
      listenable: ed.chrome,
      builder: (_, _) => Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          step(const Key('deskZoomOut'), Symbols.remove, l.deskZoomOut, -1),
          Tooltip(
            message: l.deskLockZoom,
            child: InkWell(
              key: percentKey,
              canRequestFocus: false,
              borderRadius: BorderRadius.circular(kGlassControlRadius),
              onTap: ed.toggleZoomLock,
              child: SizedBox(
                width: 58,
                height: 24,
                child: Center(
                  child: Text(
                    l.deskZoomPercent((ed.tools.zoom * 100).round()),
                    style: TextStyle(
                      fontSize: 12,
                      color: g.text,
                      fontWeight: ed.tools.zoomLocked ? FontWeight.w700 : null,
                    ),
                  ),
                ),
              ),
            ),
          ),
          step(const Key('deskZoomIn'), Symbols.add, l.deskZoomIn, 1),
        ],
      ),
    );
  }
}
