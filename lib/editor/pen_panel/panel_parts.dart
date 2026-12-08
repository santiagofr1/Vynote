part of '../pen_panel.dart';

/// Rótulo y fila con slider que comparten los paneles.
mixin _PanelParts<T extends StatefulWidget> on State<T> {
  Widget _label(String t) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      t,
      style: TextStyle(
        fontSize: 13,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        fontWeight: FontWeight.w600,
      ),
    ),
  );

  /// Una sección que no aplica (su interruptor está apagado) sigue ocupando su lugar, apagada y sin respuesta al toque:
  /// así el panel no cambia de tamaño al prender o apagar opciones.
  Widget _dimmed(bool on, Widget child) => IgnorePointer(
    ignoring: !on,
    child: ExcludeFocus(
      excluding: !on,
      child: Opacity(opacity: on ? 1 : .38, child: child),
    ),
  );

  Widget _sliderRow(String label, String value, Widget slider) => Row(
    children: [
      SizedBox(
        width: 72,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      Expanded(child: slider),
      SizedBox(
        width: 44,
        child: Text(
          value,
          textAlign: TextAlign.right,
          style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
        ),
      ),
    ],
  );

  /// Favoritos: tocar uno lo elige (la rueda, el hex y el cuentagotas lo editan); "+" suma uno; mantener apretado
  /// abre el menú para borrarlo. [set] aplica el cambio y avisa.
  Widget _favSection(ToolState ts, void Function(VoidCallback) set) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _label(context.l10n.penFavorites),
      Wrap(
        children: [
          for (final (i, c) in ts.favorites.indexed)
            Builder(
              builder: (dotContext) => FavoriteDot(
                key: ValueKey('panelFav-$i'),
                color: c,
                selected: ts.favSel == i,
                onTap: () => set(() => ts.useFavorite(i)),
                onLongPress: ts.favorites.length > 1 ? () => _favMenu(dotContext, ts, i, set) : null,
              ),
            ),
          if (ts.favorites.length < ToolState.kFavMax)
            AddFavoriteDot(
              key: const ValueKey('panelFavAdd'),
              onTap: () {
                HapticFeedback.lightImpact();
                set(() => ts.addFavorite());
              },
            ),
        ],
      ),
      const SizedBox(height: 2),
      Text(
        context.l10n.penFavHelp,
        style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    ],
  );

  /// Menú del favorito [i] (anclado a su muestra) con la única opción de borrarlo.
  Future<void> _favMenu(BuildContext dotContext, ToolState ts, int i, void Function(VoidCallback) set) async {
    unawaited(HapticFeedback.selectionClick());
    final box = dotContext.findRenderObject() as RenderBox;
    final overlay = Overlay.of(dotContext).context.findRenderObject() as RenderBox;
    final pos = RelativeRect.fromRect(
      Rect.fromPoints(
        box.localToGlobal(Offset.zero, ancestor: overlay),
        box.localToGlobal(box.size.bottomRight(Offset.zero), ancestor: overlay),
      ),
      Offset.zero & overlay.size,
    );
    final del = await showMenu<bool>(
      context: dotContext,
      position: pos,
      items: [
        PopupMenuItem<bool>(
          key: const ValueKey('panelFavDelete'),
          value: true,
          child: Row(
            children: [
              const Icon(Icons.delete_outline, size: 20),
              const SizedBox(width: 10),
              Text(context.l10n.penFavDelete),
            ],
          ),
        ),
      ],
    );
    if (del == true && mounted) set(() => ts.removeFavorite(i));
  }
}
