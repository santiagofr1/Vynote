part of 'notebook_screen.dart';

/// Menú "+": imágenes, audio, hoja nueva y PDF.
extension InsertActions on NotebookScreenState {
  // ================= insertar (+) =================
  /// También lo usan los tests.
  Future<void> runInsert(String v) async {
    final ed = editorKey.currentState;
    try {
      switch (v) {
        case 'image' || 'camera':
          final it = await makeImageItem(store, camera: v == 'camera');
          if (it != null) ed?.insertItem(it);
        case 'sticky':
          if (ed != null && !reading) {
            ed.beginPlaceItem(makeSticky());
            // sin teclado no hay Esc: el aviso trae su Cancelar y dura mientras se está poniendo (#77)
            snack(
              context,
              context.l10n.stickyPlaceHint,
              duration: const Duration(seconds: 30),
              action: SnackBarAction(
                label: context.l10n.commonCancel,
                onPressed: () => editorKey.currentState?.cancelPlace(),
              ),
            );
          }
        case 'audio':
          final it = await makeAudioFileItem(
            store,
            name: nextAudioName(doc!.items.values, prefix: context.l10n.audioPrefix),
          );
          if (it != null) ed?.insertItem(it);
        case 'voice':
          await _startVoice();
        case 'sheet':
          _addSheetAfter(curSheet);
        case 'pdf':
          await _importPdf();
      }
    } catch (e) {
      if (mounted) snack(context, context.l10n.notebookInsertFailed(errText(context.l10n, e)));
    }
  }

  Future<void> _importPdf() async {
    if (!mounted) return;
    final sheets = await withDelayedProgress(
      context,
      context.l10n.notebookImportingPdf,
      (progress) => importPdf(store, onPage: (n) => progress.value = n),
    );
    if (sheets.isEmpty || !mounted) return;
    // la primera página entra EN la hoja que se está viendo; esa hoja y las siguientes se corren después del PDF
    final at = editorKey.currentState?.mostVisibleSheet ?? curSheet;
    _sheetOp(
      (d) => [
        for (var i = 0; i < sheets.length; i++)
          SheetPresenceOp.added(d, d.insertSheet(at + i, meta: sheets[i].$1, content: sheets[i].$2)),
      ],
      goTo: at,
    );
    if (mounted) snack(context, context.l10n.notebookSheetsImported(sheets.length));
  }
}
