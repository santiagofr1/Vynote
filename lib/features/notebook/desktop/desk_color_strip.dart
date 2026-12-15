import 'package:material_ui/material_ui.dart';

import '../../../core/domain/domain.dart';
import '../../../core/theme/metrics.dart';
import '../../../l10n/l10n.dart';

/// Colores favoritos + "más colores" (+ grosor) de la cinta. Misma lógica de selección que `EditorToolbar`:
/// atenuado cuando la herramienta no tiene color (texto, seleccionar, título).
class DeskColorStrip extends StatelessWidget {
  const DeskColorStrip({
    super.key,
    required this.ts,
    required this.maxFavorites,
    required this.onFavorite,
    required this.onOpenPanel,
    this.showWidth = false,
  });
  final ToolState ts;
  final int maxFavorites;
  final ValueChanged<int>? onFavorite;
  final VoidCallback? onOpenPanel;

  /// Muestra también el botón del grosor (pestaña Dibujar).
  final bool showWidth;

  static const _wheel = SweepGradient(
    colors: [
      Color(0xFFD9625B),
      Color(0xFFDDB24A),
      Color(0xFF5FAE78),
      Color(0xFF5B8FD9),
      Color(0xFF9B78D0),
      Color(0xFFD9625B),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final colored = ts.colored;
    final eraser = ts.tool == Tool.eraser;
    final colors = AnimatedOpacity(
      opacity: colored ? 1 : .38,
      duration: kShortAnim,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, c) in ts.favorites.take(maxFavorites).indexed) _swatch(cs, c, colored && ts.favSel == i, i),
          _moreColors(context, cs, colored && ts.favSel < 0, ts.current.color),
          if (showWidth && ts.tool != Tool.laser && !eraser) _widthBtn(context, cs, ts.current),
        ],
      ),
    );
    // con la goma el botón de tamaño (círculo vacío) queda activo aunque los colores estén atenuados
    return eraser && showWidth ? Row(mainAxisSize: MainAxisSize.min, children: [colors, _widthBtn(context, cs, ts.current)]) : colors;
  }

  Widget _swatch(ColorScheme cs, String c, bool on, int slot) => InkWell(
    key: ValueKey('fav-$slot'),
    customBorder: const CircleBorder(),
    onTap: onFavorite == null ? null : () => onFavorite!(slot),
    child: SizedBox(
      width: 28,
      height: 32,
      child: Center(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          width: on ? 21 : 16,
          height: on ? 21 : 16,
          padding: EdgeInsets.all(on ? 2.5 : 0),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: on ? Border.all(color: cs.primary, width: 1.5) : null,
          ),
          child: Container(
            decoration: BoxDecoration(
              color: parseColor(c),
              shape: BoxShape.circle,
              border: Border.all(color: cs.outline.withValues(alpha: .6), width: .8),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _moreColors(BuildContext context, ColorScheme cs, bool on, String color) => Tooltip(
    message: context.l10n.toolMoreColors,
    child: InkWell(
      key: const ValueKey('moreColors'),
      customBorder: const CircleBorder(),
      onTap: onOpenPanel,
      child: SizedBox(
        width: 28,
        height: 32,
        child: Center(
          child: on
              ? Container(
                  width: 21,
                  height: 21,
                  padding: const EdgeInsets.all(2.5),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: cs.primary, width: 1.5),
                  ),
                  child: Container(
                    padding: const EdgeInsets.all(2),
                    decoration: const BoxDecoration(shape: BoxShape.circle, gradient: _wheel),
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: parseColor(color), shape: BoxShape.circle),
                    ),
                  ),
                )
              : Container(
                  width: 16,
                  height: 16,
                  decoration: const BoxDecoration(shape: BoxShape.circle, gradient: _wheel),
                ),
        ),
      ),
    ),
  );

  /// Grosor actual: punto para el lápiz, barrita para el resaltador (mismo dibujo que la barra de la tablet).
  Widget _widthBtn(BuildContext context, ColorScheme cs, PenPreset p) {
    final eraser = ts.tool == Tool.eraser;
    final hl = ts.tool == Tool.hl || ts.tool == Tool.paint;
    final d = eraser ? const [8.0, 12.0, 16.0][ts.eraserSize] : hl ? (p.width / 60 * 18).clamp(5.0, 18.0) : p.width.clamp(2.5, 16.0);
    return Tooltip(
      message: context.l10n.toolPenOptions,
      child: InkWell(
        key: const ValueKey('penWidth'),
        borderRadius: BorderRadius.circular(7),
        onTap: onOpenPanel,
        child: SizedBox(
          width: 36,
          height: 32,
          child: Center(
            child: Container(
              width: d,
              height: hl && !eraser ? d * .6 : d,
              decoration: BoxDecoration(
                // la goma es un círculo vacío (como su contorno sobre la hoja)
                color: eraser ? null : cs.onSurfaceVariant,
                border: eraser ? Border.all(color: cs.onSurfaceVariant, width: 1.4) : null,
                shape: hl && !eraser ? BoxShape.rectangle : BoxShape.circle,
                borderRadius: hl && !eraser ? BorderRadius.circular(1.5) : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
