import 'package:material_ui/material_ui.dart';

import '../../../../core/domain/domain.dart';
import '../../../../core/theme/glass_style.dart';
import '../../../../l10n/l10n.dart';
import '../../../../shared/ui/molecules/glass_segmented.dart';

/// Grosor a mano: una barra para lápiz, resaltador y pintura; tres tamaños para la goma.
class WidthControl extends StatelessWidget {
  const WidthControl({super.key, required this.ts, required this.onChanged});
  final ToolState ts;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final g = GlassStyle.from(context);
    if (ts.tool == Tool.eraser) {
      return GlassSegmented<int>(
        keyPrefix: 'deskEraser',
        options: [(0, l.penEraserSmall), (1, l.penEraserMedium), (2, l.penEraserLarge)],
        value: ts.eraserSize,
        onChanged: (v) {
          ts.eraserSize = v;
          onChanged();
        },
      );
    }
    // los mismos límites que los paneles de cada herramienta
    final (min, max) = switch (ts.tool) {
      Tool.paint => (16.0, 70.0),
      Tool.hl => (6.0, 60.0),
      _ => (.6, 16.0),
    };
    final p = ts.current;
    return Row(
      children: [
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
            ),
            child: Slider(
              key: const Key('deskWidth'),
              value: p.width.clamp(min, max),
              min: min,
              max: max,
              onChanged: (v) {
                p.width = (v * 10).round() / 10;
                onChanged();
              },
            ),
          ),
        ),
        SizedBox(
          width: 30,
          child: Text(
            p.width.toStringAsFixed(p.width < 10 ? 1 : 0),
            textAlign: TextAlign.right,
            style: TextStyle(fontSize: 12, color: g.muted),
          ),
        ),
      ],
    );
  }
}
