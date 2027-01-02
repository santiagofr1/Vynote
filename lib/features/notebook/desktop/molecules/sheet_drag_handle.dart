import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/glass_style.dart';
import '../../../../l10n/l10n.dart';

/// Asa redonda para arrastrar una miniatura y mover la hoja.
class SheetDragHandle extends StatelessWidget {
  const SheetDragHandle({super.key, required this.sheet, required this.onStart, required this.onMove, required this.onEnd});
  final int sheet;
  final VoidCallback onStart, onEnd;
  final ValueChanged<Offset> onMove;

  @override
  Widget build(BuildContext context) {
    final g = GlassStyle.from(context);
    return Draggable<int>(
      key: Key('thumbHandle-${sheet + 1}'),
      data: sheet,
      onDragStarted: onStart,
      onDragUpdate: (d) => onMove(d.globalPosition),
      onDragEnd: (_) => onEnd(),
      feedback: Material(
        elevation: 8,
        borderRadius: BorderRadius.circular(kGlassControlRadius),
        color: g.solid,
        child: SizedBox(
          width: 72,
          height: 96,
          child: Center(
            child: Text('${sheet + 1}', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600, color: g.text)),
          ),
        ),
      ),
      child: Tooltip(
        message: context.l10n.pagesDragToMove,
        child: MouseRegion(
          cursor: SystemMouseCursors.grab,
          child: Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(color: g.solid, shape: BoxShape.circle, border: Border.all(color: g.edge)),
            child: Icon(Symbols.drag_handle, size: 18, weight: 400, color: g.muted),
          ),
        ),
      ),
    );
  }
}
