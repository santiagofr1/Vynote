import 'package:material_ui/material_ui.dart';

import '../../../../core/domain/domain.dart';
import '../../../../core/theme/metrics.dart';
import '../../../../l10n/l10n.dart';
import '../../../editor/page_editor/page_editor.dart';
import '../atoms/color_swatch_dot.dart';

/// Colores favoritos y "más colores" (abre el panel de la herramienta). Clic derecho o mantener apretado un favorito lo
/// borra. Atenuados cuando la herramienta no tiene color.
class FavoriteColors extends StatelessWidget {
  const FavoriteColors({super.key, required this.ed, required this.onChanged});
  final PageEditorState? ed;

  /// Cambió la lista de favoritos (hay que guardar las preferencias y redibujar).
  final VoidCallback onChanged;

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

  Future<void> _menu(BuildContext context, Offset at, ToolState ts, int i) async {
    if (ts.favorites.length < 2) return;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final del = await showMenu<bool>(
      context: context,
      position: RelativeRect.fromRect(at & Size.zero, Offset.zero & overlay.size),
      items: [
        PopupMenuItem<bool>(
          key: const ValueKey('panelFavDelete'),
          value: true,
          child: Text(context.l10n.penFavDelete),
        ),
      ],
    );
    if (del != true) return;
    ts.removeFavorite(i);
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final e = ed;
    if (e == null) return const SizedBox.shrink();
    final ts = e.tools, colored = ts.colored;
    return AnimatedOpacity(
      opacity: colored ? 1 : .38,
      duration: kShortAnim,
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final (i, c) in ts.favorites.indexed)
            GestureDetector(
              onSecondaryTapUp: (d) => _menu(context, d.globalPosition, ts, i),
              onLongPressStart: (d) => _menu(context, d.globalPosition, ts, i),
              child: ColorSwatchDot(
                key: ValueKey('fav-$i'),
                color: parseColor(c),
                selected: colored && ts.favSel == i,
                onTap: () => e.useFavorite(i),
              ),
            ),
          ColorSwatchDot(
            key: const ValueKey('moreColors'),
            color: null,
            gradient: _wheel,
            selected: colored && ts.favSel < 0,
            tooltip: context.l10n.toolMoreColors,
            onTap: e.openToolPanel,
          ),
        ],
      ),
    );
  }
}
