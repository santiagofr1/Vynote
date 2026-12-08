part of 'library_screen.dart';

/// Exportar cuadernos y carpetas desde la biblioteca.
extension _LibraryExport on _LibraryState {
  /// Exporta el cuaderno entero como `.vynote` (copia los archivos de disco: no carga nada).
  Future<void> _exportVynote(Notebook nb) async {
    try {
      final bytes = await exportNotebookBytes(store, nb);
      final ok = await saveVynote(bytes, nb.name);
      if (ok && mounted) snack(context, context.l10n.libraryExportDone(nb.name));
    } catch (e) {
      if (mounted) snack(context, context.l10n.libraryExportFailed(errText(context.l10n, e)));
    }
  }

  /// "Exportar" de la biblioteca: la misma hoja que el cuaderno, sin "PDF de esta hoja".
  Future<void> _export(Notebook nb) async {
    if (!await _unlock(nb)) return;
    if (!mounted) return;
    final v = await showExportSheet(context, store, tools);
    if (v == null || !mounted) return;
    switch (v) {
      case 'pdf':
        await _exportPdf(nb);
      case 'png':
        final secs = await askExportSections(context, nb); // con varias secciones, cuáles
        if (secs == null || !mounted) return;
        // solo una hoja queda cargada; las demás (y las de las otras secciones) se leen de disco de a una
        final doc = await store.openNotebook(nb, radius: 0);
        if (mounted) await exportPngFlow(context, store, doc, sections: secs);
      case 'vynote':
        await _exportVynote(nb);
    }
  }

  Future<void> _exportPdf(Notebook nb) async {
    final secs = await askExportSections(context, nb); // con varias secciones, cuáles
    if (secs == null || !mounted) return;
    // solo una hoja queda cargada; el PDF lee las demás (y las de las otras secciones) de disco de a una
    final doc = await store.openNotebook(nb, radius: 0);
    if (mounted) await exportPdfFlow(context, store, doc, sections: secs);
  }

  /// "Exportar" de una carpeta: todos sus cuadernos (y los de las subcarpetas) en un .zip.
  Future<void> _exportFolder(Folder f) async {
    final idx = index!;
    if (idx.notebookCount(f.id) == 0) {
      snack(context, context.l10n.libraryFolderEmptyExport);
      return;
    }
    final fmt = await showFolderExportSheet(context);
    if (fmt == null || !mounted) return;
    await exportFolderFlow(context, store, idx, f, fmt);
  }
}
