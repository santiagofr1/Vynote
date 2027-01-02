part of 'notebook_screen.dart';

/// Hojas y plantillas: agregar, renombrar, duplicar, borrar, marcadores.
extension SheetActions on NotebookScreenState {
  void _addSheetAfter(int k) => _sheetOp((d) => [SheetPresenceOp.added(d, d.insertSheet(k + 1))], goTo: k + 1);

  /// Hoja nueva después de [k] con el fondo que se elija (incluidas las plantillas).
  Future<void> _addSheetWithTemplate(int k) async {
    final d = doc;
    if (d == null) return;
    final r = await showStyleDialog(context, d, store: store, sheet: k, forNew: true);
    if (r == null || !mounted) return;
    final meta = nb.newSheet()
      ..bg = r.bg
      ..image = r.bg == 'image' ? r.image : null
      ..paper = r.paper
      ..spacing = r.spacing
      ..size = r.size;
    _sheetOp((d) => [SheetPresenceOp.added(d, d.insertSheet(k + 1, meta: meta))], goTo: k + 1);
  }

  /// Guarda la hoja [k] como plantilla propia (imagen de la hoja tal como se ve), pidiendo el nombre.
  Future<void> _saveTemplate(int k) async {
    final d = doc;
    if (d == null) return;
    final n = (await readTemplates(store)).length + 1;
    if (!mounted) return;
    final title = d.sheets[k].title;
    final name = await _askTemplateName(title.isEmpty ? context.l10n.notebookTemplateDefault(n) : title);
    if (name == null || !mounted) return;
    try {
      await templateFromSheet(store, d, k, name.trim().isEmpty ? context.l10n.notebookTemplateDefault(n) : name.trim());
    } catch (e) {
      if (mounted) snack(context, context.l10n.notebookTemplateFailed(errText(context.l10n, e)));
      return;
    }
    if (mounted) snack(context, context.l10n.notebookTemplateSaved);
  }

  Future<String?> _askTemplateName(String initial) {
    final ctl = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.l10n.pagesSaveTemplate),
        content: TextField(
          key: const Key('tplName'),
          controller: ctl,
          autofocus: true,
          decoration: InputDecoration(labelText: ctx.l10n.notebookTemplateName),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.l10n.commonCancel)),
          FilledButton(
            key: const Key('tplSave'),
            onPressed: () => Navigator.pop(ctx, ctl.text),
            child: Text(ctx.l10n.commonSave),
          ),
        ],
      ),
    );
  }

  Future<void> _renameSheet(int k) async {
    final m = doc!.sheets[k];
    final n = await askText(
      context,
      context.l10n.notebookSheetNameTitle(k + 1),
      initial: m.title,
      hint: context.l10n.notebookOptional,
    );
    if (n == null) return;
    m.title = n.trim();
    _metaChanged();
  }

  Future<void> _deleteSheet(int k) async {
    final d = doc!;
    if (d.sheetCount < 2) {
      snack(context, context.l10n.notebookLastSheet);
      return;
    }
    if (!await confirmDelete(
      context,
      context.l10n.notebookDeleteSheetTitle(k + 1),
      context.l10n.notebookDeleteSheetBody,
    )) {
      return;
    }
    // para poder restaurarla, la hoja tiene que estar en memoria: si no está cargada se lee de disco antes
    final id = d.sheets[k].id;
    try {
      await store.loadSheets(d, [id]);
    } catch (e) {
      if (mounted) snack(context, context.l10n.notebookSheetReadFailed(errText(context.l10n, e)));
      return;
    }
    final i = d.indexOfSheet(id);
    if (!mounted || i < 0 || !d.isLoadedAt(i)) return;
    _sheetOp((d) => [?SheetPresenceOp.delete(d, i)], goTo: i.clamp(0, d.sheetCount - 2));
  }

  /// Duplica la hoja [k]: si no está cargada se lee de disco antes (la copia se arma en memoria y se guarda).
  Future<void> _duplicateSheet(int k) async {
    final d = doc!, id = d.sheets[k].id;
    try {
      await store.loadSheets(d, [id]);
    } catch (e) {
      if (mounted) snack(context, context.l10n.notebookSheetReadFailed(errText(context.l10n, e)));
      return;
    }
    final i = d.indexOfSheet(id); // pudo moverse mientras se leía
    if (!mounted || i < 0 || !d.isLoadedAt(i)) return;
    _sheetOp(
      (d) => [SheetPresenceOp.added(d, d.duplicateSheet(i, copyTitle: context.l10n.libraryCopySuffix))],
      goTo: i + 1,
    );
  }

  /// Lleva la hoja [from] a la posición [to] (menú del panel o arrastrando la miniatura).
  void _moveSheet(int from, int to) => _sheetOp((d) => [?SheetMoveOp.run(d, from, to)], goTo: to);

  void _toggleBookmark(int k, {String? title}) {
    final m = doc!.sheets[k];
    m.bookmark = !m.bookmark;
    if (m.bookmark && title != null) m.title = title.trim();
    HapticFeedback.selectionClick();
    _metaChanged();
  }

  /// Botón de arriba: marca o desmarca la hoja que se ve.
  Future<void> _bookmarkCurrent() => _bookmarkSheet(curSheet);

  /// Marca la hoja [k] (pidiendo un nombre opcional) o le quita el marcador.
  Future<void> _bookmarkSheet(int k) async {
    final d = doc;
    if (d == null || k >= d.sheetCount) return;
    if (d.sheets[k].bookmark) return _toggleBookmark(k);
    final ctl = TextEditingController(text: d.sheets[k].title);
    // null = cancelado; '' en el valor = "Sin nombre"
    final r = await showDialog<({String? name})>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.l10n.notebookBookmarkTitle),
        content: TextField(
          key: const Key('bookmarkName'),
          controller: ctl,
          autofocus: true,
          decoration: InputDecoration(hintText: ctx.l10n.notebookBookmarkHint),
          onSubmitted: (_) => Navigator.pop(ctx, (name: ctl.text)),
        ),
        actions: [
          TextButton(
            key: const Key('bookmarkNoName'),
            onPressed: () => Navigator.pop(ctx, (name: null)),
            child: Text(ctx.l10n.notebookBookmarkNoName),
          ),
          FilledButton(
            key: const Key('bookmarkSave'),
            onPressed: () => Navigator.pop(ctx, (name: ctl.text)),
            child: Text(ctx.l10n.commonSave),
          ),
        ],
      ),
    );
    // el controlador no se libera acá: el diálogo todavía se está cerrando y lo usa
    if (r == null || !mounted || k >= d.sheetCount || d.sheets[k].bookmark) return;
    _toggleBookmark(k, title: r.name);
  }

  void _sheetAction(int k, SheetAction a) {
    switch (a) {
      case SheetAction.rename:
        _renameSheet(k);
      case SheetAction.addAfter:
        _addSheetAfter(k);
      case SheetAction.addWithTemplate:
        _addSheetWithTemplate(k);
      case SheetAction.duplicate:
        _duplicateSheet(k);
      case SheetAction.saveTemplate:
        _saveTemplate(k);
      case SheetAction.moveUp:
        _moveSheet(k, k - 1);
      case SheetAction.moveDown:
        _moveSheet(k, k + 1);
      case SheetAction.delete:
        _deleteSheet(k);
    }
  }
}
