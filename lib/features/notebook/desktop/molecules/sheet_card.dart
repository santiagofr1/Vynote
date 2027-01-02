import 'package:flutter/foundation.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/domain/domain.dart';
import '../../../../core/theme/glass_style.dart';
import '../../../../l10n/l10n.dart';
import '../../sheet_live_thumb.dart';
import '../../thumb_cache.dart';

/// Miniatura grande de una hoja con el marcador colgando, el asa para moverla y su número debajo. Clic va a la hoja;
/// clic derecho o mantener apretado abre su menú.
class SheetCard extends StatefulWidget {
  const SheetCard({
    super.key,
    required this.doc,
    required this.sheet,
    required this.current,
    required this.thumbs,
    required this.liveVersion,
    required this.version,
    required this.onOpen,
    required this.onMenu,
    required this.onToggleBookmark,
    this.handle,
    this.width = 132,
  });
  final NotebookDoc doc;
  final int sheet, version;
  final bool current;
  final SheetThumbCache thumbs;
  final ValueListenable<int> liveVersion;
  final VoidCallback onOpen, onToggleBookmark;
  final ValueChanged<Offset> onMenu;

  /// Arma el asa de arrastre (null: la hoja no se puede mover desde acá).
  final Widget Function(int sheet)? handle;
  final double width;

  @override
  State<SheetCard> createState() => _SheetCardState();
}

class _SheetCardState extends State<SheetCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final w = widget, k = w.sheet, meta = w.doc.sheets[k], n = k + 1;
    final g = GlassStyle.from(context);
    final accent = Theme.of(context).colorScheme.primary;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Column(
        children: [
          GestureDetector(
            key: Key('thumb-$n'),
            onTap: w.onOpen,
            onSecondaryTapUp: (d) => w.onMenu(d.globalPosition),
            onLongPressStart: (d) => w.onMenu(d.globalPosition),
            child: SizedBox(
              width: w.width,
              height: w.width * kSheetH / kW,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: Container(
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(4)),
                      foregroundDecoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: w.current ? accent : g.edge, width: w.current ? 2 : 1),
                      ),
                      child: SheetLiveThumb(
                        doc: w.doc,
                        meta: meta,
                        sheet: k,
                        cache: w.thumbs,
                        liveVersion: w.liveVersion,
                        version: w.version,
                        isCur: w.current,
                      ),
                    ),
                  ),
                  Positioned(
                    top: -6,
                    right: 4,
                    // sin marcar solo se ve con el mouse encima (igual se puede tocar)
                    child: Opacity(
                      opacity: meta.bookmark || _hover ? 1 : 0,
                      child: IconButton(
                        key: ValueKey('thumbBookmark-${meta.id}'),
                        tooltip: meta.bookmark ? context.l10n.menuMoreBookmarkRemove : context.l10n.pagesBookmark,
                        onPressed: w.onToggleBookmark,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints.tightFor(width: 28, height: 32),
                        icon: Icon(
                          Symbols.bookmark,
                          size: 26,
                          fill: meta.bookmark ? 1 : 0,
                          weight: 400,
                          color: accent,
                        ),
                      ),
                    ),
                  ),
                  if (w.handle != null)
                    Positioned(left: 4, bottom: 4, child: Opacity(opacity: _hover ? 1 : 0, child: w.handle!(k))),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            meta.title.isEmpty ? '$n' : '$n · ${meta.title}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              color: w.current ? accent : g.muted,
              fontWeight: w.current ? FontWeight.w700 : FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }
}
