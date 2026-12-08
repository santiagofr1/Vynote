part of 'library_screen.dart';

/// Exportar cuadernos y carpetas desde la biblioteca.
extension _LibraryExport on _LibraryState {
  /// "Exportar" de la biblioteca: la misma hoja que el cuaderno, sin "PDF de esta hoja".
  Future<void> _export(Notebook nb) async {
    if (!await _unlock(nb)) return;
    if (!mounted) return;
    final v = await showExportSheet(context, store, tools);
    if (v == null || !mounted) return;
    // solo una hoja queda cargada; las demás (y las de las otras secciones) se leen de disco de a una
    Future<NotebookDoc> doc() => store.openNotebook(nb, radius: 0);
    switch (v) {
      case 'pdf':
        await ExportActions.pdf(context, store, nb, doc);
      case 'png':
        await ExportActions.png(context, store, nb, doc);
      case 'vynote':
        await ExportActions.vynote(
          context,
          store,
          nb,
          done: (l) => l.libraryExportDone(nb.name),
          failed: (l, e) => l.libraryExportFailed(e),
        );
    }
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
