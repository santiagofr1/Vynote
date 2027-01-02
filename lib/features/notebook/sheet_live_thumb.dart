import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/domain.dart';
import '../../shared/widgets/sheet_thumb.dart';
import 'thumb_cache.dart';

/// Miniatura de una hoja: si está cargada se dibuja del documento vivo; si no, se lee de disco (con caché) y mientras
/// tanto se ve el papel. Se redibuja sola cuando la hoja se carga o se descarga.
class SheetLiveThumb extends StatefulWidget {
  final NotebookDoc doc;
  final SheetMeta meta;
  final int sheet, version;
  final bool isCur;
  final SheetThumbCache cache;
  final ValueListenable<int> liveVersion;
  const SheetLiveThumb({
    super.key,
    required this.doc,
    required this.meta,
    required this.sheet,
    required this.cache,
    required this.liveVersion,
    required this.version,
    required this.isCur,
  });

  @override
  State<SheetLiveThumb> createState() => _SheetLiveThumbState();
}

class _SheetLiveThumbState extends State<SheetLiveThumb> {
  late NotebookDoc _paper; // solo el papel de esta hoja, para mientras se lee

  @override
  void initState() {
    super.initState();
    widget.doc.addLoadListener(_onLoad);
    _paper = NotebookDoc.single(widget.meta, SheetContent());
  }

  @override
  void didUpdateWidget(SheetLiveThumb old) {
    super.didUpdateWidget(old);
    if (old.doc != widget.doc) {
      old.doc.removeLoadListener(_onLoad);
      widget.doc.addLoadListener(_onLoad);
    }
    if (old.meta != widget.meta) _paper = NotebookDoc.single(widget.meta, SheetContent());
  }

  @override
  void dispose() {
    widget.doc.removeLoadListener(_onLoad);
    super.dispose();
  }

  void _onLoad(String id, bool loaded) {
    if (mounted && id == widget.meta.id) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final w = widget, m = w.meta;
    if (w.doc.isLoaded(m.id)) {
      return ValueListenableBuilder(
        valueListenable: w.liveVersion,
        builder: (_, v, _) =>
            SheetThumb(doc: w.doc, sheet: w.sheet, version: w.version + (w.isCur ? v : 0), source: w.cache.source),
      );
    }
    final nb = w.doc.nb;
    final cached = w.cache.peek(nb, m);
    if (cached != null) return SheetThumb(doc: cached, version: m.rev, source: w.cache.source);
    return FutureBuilder<NotebookDoc?>(
      key: ValueKey('${m.id}#${m.rev}'),
      future: w.cache.get(nb, m),
      builder: (_, snap) =>
          SheetThumb(doc: snap.data ?? _paper, version: snap.data == null ? -1 : m.rev, source: w.cache.source),
    );
  }
}

