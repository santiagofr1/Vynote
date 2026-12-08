part of 'notebook_screen.dart';

/// Exportar el cuaderno (PDF, PNG, `.vynote`).
extension NotebookExportActions on NotebookScreenState {
  /// Exporta el cuaderno entero como `.vynote`: guarda lo pendiente y copia los archivos de disco.
  Future<void> _exportVynote() async {
    if (doc == null) return;
    try {
      await _flush();
      final bytes = await exportNotebookBytes(store, nb);
      final ok = await saveVynote(bytes, nb.name);
      if (ok && mounted) snack(context, context.l10n.notebookSaved);
    } catch (e) {
      if (mounted) snack(context, context.l10n.notebookExportFailed(errText(context.l10n, e)));
    }
  }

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
        final secs = await askExportSections(context, nb); // con varias secciones, cuáles
        if (secs != null && mounted) await exportPdfFlow(context, store, d, sections: secs);
      case 'sheet':
        await exportPdfFlow(context, store, d, only: [k], name: context.l10n.notebookSheetFileName(nb.name, k + 1));
      case 'png':
        final secs = await askExportSections(context, nb);
        if (secs != null && mounted) await exportPngFlow(context, store, d, sections: secs);
      case 'sheetpng':
        final ok = await saveSheetPng(
          store,
          d,
          k,
          l.notebookSheetFileName(nb.name, k + 1),
          background: await exportBackgroundPref(store),
        );
        if (ok && mounted) snack(context, context.l10n.notebookImageSaved);
      case 'vynote':
        await _exportVynote();
    }
  }
}
