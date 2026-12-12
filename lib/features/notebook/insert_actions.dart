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
    final progress = ValueNotifier(0);
    var shown = false;
    // el diálogo aparece solo si tarda (elegir el archivo también cuenta); si termina antes, ni se ve
    final timer = Timer(const Duration(milliseconds: 400), () {
      if (!mounted) return;
      shown = true;
      unawaited(
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            title: Text(ctx.l10n.notebookImportingPdf),
            content: SizedBox(
              width: 320, // ancho fijo: el texto cambia de "Elegí el archivo" a "Hoja n" sin mover el diálogo
              child: ValueListenableBuilder(
                valueListenable: progress,
                builder: (_, n, _) => Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const LinearProgressIndicator(),
                    const SizedBox(height: 12),
                    Text(n == 0 ? ctx.l10n.notebookPickFile : ctx.l10n.sheetLabel(n), maxLines: 1),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    });
    final List<(SheetMeta, SheetContent)> sheets;
    try {
      sheets = await importPdf(store, onPage: (n) => progress.value = n);
    } finally {
      timer.cancel();
      if (shown && mounted) Navigator.of(context).pop();
    }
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
