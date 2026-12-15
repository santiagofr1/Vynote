part of 'notebook_screen.dart';

/// Exportar el cuaderno (PDF, PNG, `.vynote`).
extension NotebookExportActions on NotebookScreenState {
  Future<void> _export() async {
    final d = doc;
    if (d == null) return;
    final k = curSheet, meta = d.sheets[k];
    final sheetName = meta.title.isEmpty
        ? context.l10n.sheetLabel(k + 1)
        : context.l10n.sheetLabelTitled(k + 1, meta.title);
    final v = await showExportSheet(context, store, widget.tools, sheetName: nb.canvas ? null : sheetName);
    if (v == null || !mounted) return;
    final l = context.l10n;
    switch (v) {
      case 'pdf':
        await ExportActions.pdf(context, store, nb, () async => d);
      case 'sheet':
        await exportPdfFlow(context, store, d, only: [k], name: context.l10n.notebookSheetFileName(nb.name, k + 1));
      case 'png':
        await ExportActions.png(context, store, nb, () async => d);
      case 'sheetpng':
        final ok = await saveSheetPng(
          store,
          d,
          k,
          l.notebookSheetFileName(nb.name, k + 1),
          background: await exportBackgroundPref(store),
          texts: exportTextsOf(l),
        );
        if (ok && mounted) snack(context, context.l10n.notebookImageSaved);
      case 'vynote':
        await ExportActions.vynote(
          context,
          store,
          nb,
          before: _flush,
          done: (l) => l.notebookSaved,
          failed: (l, e) => l.notebookExportFailed(e),
        );
    }
  }
}
