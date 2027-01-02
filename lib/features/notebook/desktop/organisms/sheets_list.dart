import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/domain/domain.dart';
import '../../../../core/theme/metrics.dart';
import '../../../../l10n/l10n.dart';
import '../../pages_panel.dart' show SheetAction;
import '../../thumb_cache.dart';
import '../atoms/side_note.dart';
import '../molecules/sheet_card.dart';
import '../molecules/sheet_context_menu.dart';
import '../molecules/sheet_drag_handle.dart';

/// Las miniaturas de la columna: todas las hojas de la sección o solo las marcadas. El asa mueve una hoja.
class SheetsList extends StatefulWidget {
  const SheetsList({
    super.key,
    required this.doc,
    required this.thumbs,
    required this.current,
    required this.structure,
    required this.liveVersion,
    required this.onlyBookmarks,
    required this.onOpen,
    required this.onToggleBookmark,
    required this.onAction,
    required this.onMove,
  });
  final NotebookDoc doc;
  final SheetThumbCache thumbs;
  final ValueListenable<int> current, structure, liveVersion;
  final bool onlyBookmarks;
  final ValueChanged<int> onOpen, onToggleBookmark;
  final void Function(int sheet, SheetAction action) onAction;
  final void Function(int from, int to) onMove;

  @override
  State<SheetsList> createState() => _SheetsListState();
}

class _SheetsListState extends State<SheetsList> {
  final _scroll = ScrollController();
  final _listKey = GlobalKey();
  int? _dragFrom;
  Offset? _dragAt;
  Timer? _autoScroll;

  @override
  void dispose() {
    _autoScroll?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  void _dragStart(int k) {
    setState(() => _dragFrom = k);
    HapticFeedback.mediumImpact();
    _autoScroll = Timer.periodic(kFrame, (_) => _tick());
  }

  void _dragEnd() {
    _autoScroll?.cancel();
    _autoScroll = null;
    if (mounted) setState(() => _dragFrom = null);
  }

  /// Arrastrando cerca del borde de arriba o de abajo, la lista scrollea sola.
  void _tick() {
    final at = _dragAt, box = _listKey.currentContext?.findRenderObject();
    if (at == null || box is! RenderBox || !_scroll.hasClients) return;
    final y = box.globalToLocal(at).dy, h = box.size.height;
    const edge = 56.0;
    final dy = y < edge ? -(edge - y) / 4 : (y > h - edge ? (y - (h - edge)) / 4 : 0.0);
    if (dy == 0) return;
    _scroll.jumpTo((_scroll.offset + dy).clamp(0.0, _scroll.position.maxScrollExtent));
  }

  Future<void> _menu(Offset at, int k) async {
    final v = await showSheetContextMenu(context, at, k: k, count: widget.doc.sheetCount);
    if (v != null && mounted) widget.onAction(k, v);
  }

  Widget _card(int k, int cur) {
    final w = widget, doc = w.doc;
    final card = SheetCard(
      doc: doc,
      sheet: k,
      current: k == cur,
      thumbs: w.thumbs,
      liveVersion: w.liveVersion,
      // al editar solo se repinta la hoja abierta; con la estructura cambian todas
      version: w.structure.value * 1000003,
      onOpen: () => w.onOpen(k),
      onMenu: (at) => _menu(at, k),
      onToggleBookmark: () => w.onToggleBookmark(k),
      handle: (s) => SheetDragHandle(
        sheet: s,
        onStart: () => _dragStart(s),
        onMove: (at) => _dragAt = at,
        onEnd: _dragEnd,
      ),
    );
    return DragTarget<int>(
      key: Key('thumbDrop-${k + 1}'),
      onWillAcceptWithDetails: (d) => d.data != k,
      onAcceptWithDetails: (d) => w.onMove(d.data, k),
      builder: (context, candidates, _) => Opacity(
        opacity: _dragFrom == k ? .35 : 1,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: candidates.isEmpty
                  ? null
                  : Border(top: BorderSide(color: Theme.of(context).colorScheme.tertiary, width: 3)),
            ),
            child: w.onlyBookmarks ? KeyedSubtree(key: Key('bookmarkItem-${doc.sheets[k].id}'), child: card) : card,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.current, widget.structure]),
    builder: (context, _) {
      final doc = widget.doc;
      final n = doc.sheetCount, cur = widget.current.value.clamp(0, n - 1);
      final list = [
        for (var k = 0; k < n; k++)
          if (!widget.onlyBookmarks || doc.sheets[k].bookmark) k,
      ];
      if (list.isEmpty) {
        return Align(
          alignment: Alignment.topCenter,
          child: SideNote(context.l10n.deskNoBookmarks, key: const Key('noBookmarks')),
        );
      }
      return ListView.builder(
        key: _listKey,
        controller: _scroll,
        padding: const EdgeInsets.only(top: 6, bottom: 12),
        itemCount: list.length,
        itemBuilder: (context, i) => Center(child: _card(list[i], cur)),
      );
    },
  );
}
