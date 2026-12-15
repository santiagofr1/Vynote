import 'dart:math';

import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/domain/domain.dart';
import '../../../core/theme/metrics.dart';
import '../../../l10n/l10n.dart';

/// Ícono y nombre de una herramienta de la barra (lo usan la barra y el diálogo de personalizarla).
({IconData icon, String label}) toolLook(BuildContext context, Tool t) {
  final l = context.l10n;
  return switch (t) {
    Tool.pen => (icon: Symbols.stylus, label: l.toolPen),
    Tool.hl => (icon: Symbols.ink_highlighter, label: l.toolHighlighter),
    Tool.paint => (icon: Symbols.brush, label: l.toolPaint),
    Tool.laser => (icon: Symbols.stylus_laser_pointer, label: l.toolLaser),
    Tool.shape => (icon: Symbols.shapes, label: l.toolShapes),
    Tool.text => (icon: Symbols.keyboard, label: l.toolText),
    Tool.select => (icon: Symbols.highlight_alt, label: l.toolSelect),
    Tool.title => (icon: Symbols.format_list_numbered, label: l.toolTitle),
    Tool.eraser => (icon: Symbols.ink_eraser, label: ''),
  };
}

/// Barra de herramientas del editor. Zonas de tamaño fijo para que nada salte al cambiar de herramienta.
/// Arriba:   [mover][herramientas] | [colores][más colores] | [deshacer][rehacer][candado] [engranaje]
/// Costado:  lo mismo, en columna. Las herramientas, el bloque de colores y el de deshacer se ordenan y esconden desde el engranaje.
class EditorToolbar extends StatelessWidget {
  final ToolState ts;
  final bool vertical;
  final Widget grip; // agarradera para mover la barra (la pone DockLayout)
  final bool canUndo, canRedo;
  final ValueChanged<Tool> onToolTap, onToolLongPress;

  /// Tocar un favorito: lo elige (su color pasa a ser el de la herramienta).
  final ValueChanged<int> onUseFavorite;
  final VoidCallback onOpenPanel, onUndo, onRedo, onToggleZoomLock;

  /// Abre el diálogo para personalizar la barra (orden y herramientas ocultas). Sin él no se dibuja el engranaje.
  final VoidCallback? onCustomize;

  const EditorToolbar({
    super.key,
    required this.ts,
    required this.vertical,
    required this.grip,
    required this.canUndo,
    required this.canRedo,
    required this.onToolTap,
    required this.onToolLongPress,
    required this.onUseFavorite,
    required this.onOpenPanel,
    required this.onUndo,
    required this.onRedo,
    required this.onToggleZoomLock,
    this.onCustomize,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final colored = ts.colored;
    final cur = ts.current;
    final axis = vertical ? Axis.vertical : Axis.horizontal;
    return LayoutBuilder(
      builder: (context, box) {
        final room = vertical ? box.maxHeight : box.maxWidth;
        final items = ts.barItems;
        // Arriba, en pantallas angostas (teléfono vertical) los botones se achican un poco para que entren todas las
        // herramientas; lo que sigue (colores, deshacer) se alcanza desplazando la barra.
        final toolSlot = vertical
            ? _toolSlot
            : ((room - _base) / max(1, ts.barTools.length)).clamp(_minToolSlot, _toolSlot).toDouble();
        // Segmentos: las herramientas seguidas son uno solo; cada bloque (colores, deshacer) es otro.
        final segments = <List<String>>[];
        for (final id in items) {
          final isTool = ToolState.barTool(id) != null;
          if (isTool && segments.isNotEmpty && ToolState.barTool(segments.last.first) != null) {
            segments.last.add(id);
          } else {
            segments.add([id]);
          }
        }
        // Los favoritos (hasta 8): arriba se muestran tantos como entren; al costado (con scroll), todos.
        final fixed =
            _base +
            ts.barTools.length * toolSlot +
            (ts.barShows(ToolState.kBarColors) ? _colorsFixed : 0) +
            (ts.barShows(ToolState.kBarHistory) ? _historySlot : 0) +
            max(0, segments.length - 1) * _dividerSlot +
            (onCustomize == null ? 0 : _gearSlot);
        final nColors = vertical
            ? ts.favorites.length
            : ((room - fixed) / _slot.width).floor().clamp(0, ts.favorites.length);
        final side = BorderSide(color: cs.outlineVariant.withValues(alpha: .6));
        Widget block(String id) => switch (id) {
          ToolState.kBarColors => KeyedSubtree(
            key: const Key('barColors'),
            child: AnimatedOpacity(
              opacity: colored ? 1 : .38,
              duration: kShortAnim,
              child: Flex(
                direction: axis,
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (i, c) in ts.favorites.take(nColors).indexed)
                    _swatch(cs, c, colored && ts.favSel == i, slot: i),
                  _moreColors(context, cs, colored && ts.favSel < 0, cur.color),
                ],
              ),
            ),
          ),
          _ => KeyedSubtree(
            key: const Key('barHistory'),
            child: Flex(
              direction: axis,
              mainAxisSize: MainAxisSize.min,
              children: [
                _icon(cs, Symbols.undo, context.l10n.toolUndo, canUndo ? onUndo : null),
                _icon(cs, Symbols.redo, context.l10n.toolRedo, canRedo ? onRedo : null),
                _lockBtn(context, cs),
              ],
            ),
          ),
        };
        final children = <Widget>[
          grip,
          if (vertical) const SizedBox(height: 4),
          for (final (n, seg) in segments.indexed) ...[
            if (n > 0) KeyedSubtree(key: ValueKey('barDivider-$n'), child: _divider(cs)),
            for (final id in seg)
              if (ToolState.barTool(id) case final t?) _toolBtn(context, cs, t, toolSlot) else block(id),
          ],
          if (onCustomize != null)
            KeyedSubtree(
              key: const Key('toolCustomize'),
              child: _icon(cs, Symbols.settings, context.l10n.toolbarCustomizeTitle, onCustomize),
            ),
        ];
        return Container(
          width: vertical ? 60 : null,
          height: vertical ? null : 56,
          decoration: BoxDecoration(
            color: cs.surfaceContainer,
            border: Border(
              bottom: ts.dock == 'top' ? side : BorderSide.none,
              right: ts.dock == 'left' ? side : BorderSide.none,
              left: ts.dock == 'right' ? side : BorderSide.none,
            ),
          ),
          padding: vertical ? const EdgeInsets.symmetric(vertical: 6) : const EdgeInsets.symmetric(horizontal: 6),
          child: vertical
              ? SingleChildScrollView(child: Column(children: children))
              // Centrada si sobra lugar; si no entra (pantalla muy angosta) se desplaza en vez de desbordar.
              : SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Container(
                    constraints: BoxConstraints(minWidth: max(0, box.maxWidth - 12)),
                    alignment: Alignment.center,
                    child: Row(mainAxisSize: MainAxisSize.min, children: children),
                  ),
                ),
        );
      },
    );
  }

  // Anchos (dp) de la barra horizontal, medidos en un test de widgets bajo Linux (sin el ancho de los favoritos).
  static const _base = 38.0; // la agarradera (26) y el padding de 6 a cada lado
  static const _toolSlot = 48.0; // 46 de ancho + 1 de margen a cada lado
  static const _minToolSlot = 46.0; // lo más angosto: 44 de ancho, tan ancho como alto
  static const _colorsFixed = 32.0; // el bloque de colores sin favoritos: solo "más colores", un [_slot] horizontal
  static const _historySlot = 140.0; // deshacer (48) + rehacer (48) + candado (44)
  static const _dividerSlot = 17.0; // 1 de raya + 8 de margen a cada lado
  static const _gearSlot = 48.0; // el engranaje es un _icon: 48 de ancho con su área de toque

  Widget _lockBtn(BuildContext context, ColorScheme cs) {
    final on = ts.zoomLocked;
    return Tooltip(
      message: on ? context.l10n.toolZoomLocked((ts.zoom * 100).round()) : context.l10n.toolZoomLock,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onToggleZoomLock,
        child: AnimatedContainer(
          duration: kShortAnim,
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: on ? cs.secondaryContainer : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(
            on ? Symbols.lock : Symbols.lock_open,
            size: 21,
            weight: on ? 400 : 300,
            color: on ? cs.onSecondaryContainer : cs.onSurfaceVariant,
          ),
        ),
      ),
    );
  }

  Widget _divider(ColorScheme cs) => Container(
    width: vertical ? 22 : 1,
    height: vertical ? 1 : 22,
    margin: vertical ? const EdgeInsets.symmetric(vertical: 8) : const EdgeInsets.symmetric(horizontal: 8),
    color: cs.outlineVariant,
  );

  Widget _icon(ColorScheme cs, IconData icon, String tip, VoidCallback? onTap) => IconButton(
    onPressed: onTap,
    tooltip: tip,
    icon: Icon(icon, size: 22, weight: 300, opticalSize: 24),
    color: cs.onSurfaceVariant,
    disabledColor: cs.onSurface.withValues(alpha: .28),
    style: IconButton.styleFrom(
      minimumSize: const Size(44, 44),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
  );

  /// [preset]: lápiz o resaltador (muestra su color con un puntito y abre opciones al mantener).
  Widget _toolBtn(BuildContext context, ColorScheme cs, Tool t, double slot) {
    final (icon, tip) = (toolLook(context, t).icon, toolLook(context, t).label);
    final preset = switch (t) {
      Tool.pen || Tool.shape => ts.pen,
      Tool.hl => ts.hl,
      Tool.paint => ts.paint,
      Tool.laser => ts.laser,
      _ => null,
    };
    final on = ts.tool == t;
    final btn = Tooltip(
      key: ValueKey('tool-${t.name}'),
      message: tip,
      waitDuration: kTooltipWait,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => onToolTap(t),
        onLongPress: preset == null ? null : () => onToolLongPress(t),
        child: AnimatedContainer(
          duration: kShortAnim,
          curve: Curves.easeOutQuart,
          width: slot - 2,
          height: 44,
          margin: const EdgeInsets.all(1),
          decoration: BoxDecoration(
            color: on ? cs.secondaryContainer : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Icon(
                icon,
                size: 22,
                weight: on ? 400 : 300,
                opticalSize: 24,
                color: on ? cs.onSecondaryContainer : cs.onSurfaceVariant,
              ),
              if (preset != null)
                Positioned(
                  bottom: 5,
                  child: Container(
                    width: 5,
                    height: 5,
                    decoration: BoxDecoration(
                      color: parseColor(preset.color).withValues(alpha: max(preset.opacity, .45)),
                      shape: BoxShape.circle,
                      border: Border.all(color: cs.outlineVariant.withValues(alpha: .6), width: .5),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    // Título se aplica solo al texto elegido: tocarlo no tiene que sacarle el foco al campo
    return t == Tool.title ? TextFieldTapRegion(child: btn) : btn;
  }

  Size get _slot => vertical ? const Size(48, 34) : const Size(32, 44);

  Widget _swatch(ColorScheme cs, String c, bool on, {int? slot}) => InkWell(
    key: slot == null ? null : ValueKey('fav-$slot'),
    customBorder: const CircleBorder(),
    onTap: slot == null ? null : () => onUseFavorite(slot),
    child: SizedBox.fromSize(
      size: _slot,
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
      child: SizedBox.fromSize(
        size: _slot,
        child: Center(
          // Con un color que no es favorito: anillo de selección y el color actual adentro, rodeado por la ruleta.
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
}
