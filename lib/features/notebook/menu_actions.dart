part of 'notebook_screen.dart';

/// Menú ⋮ del cuaderno: bloqueo, estilo, renombrar y el resto de las opciones.
extension MenuActions on NotebookScreenState {
  /// Renombra el cuaderno desde adentro (tocando el título o desde el menú ⋮).
  Future<void> _renameNotebook() async {
    final n = await askName(context, context.l10n.libraryRenameNotebook, initial: nb.name);
    if (n == null || n == nb.name || !mounted) return;
    _set(() => nb.name = n);
    await _saveIndex();
  }

  // ================= menú ⋮ =================
  /// Engranaje de la barra de herramientas: abre el diálogo para ordenar y esconder herramientas (global, en las preferencias).
  Future<void> customizeToolbar() async {
    if (await showToolbarCustomizeDialog(context, widget.tools) && mounted) {
      _set(() {});
      _prefsChanged();
    }
  }

  /// También lo usan los tests.
  Future<void> runMore(String v) async {
    switch (v) {
      case 'reading':
        _set(() => reading = !reading);
      case 'bookmark':
        if (doc != null) await _bookmarkCurrent();
      case 'fullscreen':
        unawaited(_toggleFullscreen());
      case 'rename':
        await _renameNotebook();
      case 'search':
        _set(() {
          searching = true;
          hits = [];
        });
      case 'style':
        await _styleDialog();
      case 'export':
        await _export();
      case 'shortcuts':
        await showShortcutsDialog(context);
      case 'fav':
        _set(() => nb.favorite = !nb.favorite);
        await _saveIndex();
        if (mounted) {
          snack(context, nb.favorite ? context.l10n.notebookFavoriteAdded : context.l10n.notebookFavoriteRemoved);
        }
      case 'lock':
        await _toggleLock();
      case 'share':
        final d = doc;
        if (d == null) return;
        final bytes = await buildPdfWithProgress(context, store, d);
        if (bytes == null || !mounted) return;
        // en Linux el compartir del sistema no manda archivos: correo, carpeta o guardar (#60)
        if (usesDesktopShare) return showDesktopShareDialog(context, bytes, nb.name);
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile.fromData(bytes, mimeType: 'application/pdf', name: '${safeFileName(nb.name)}.pdf')],
            fileNameOverrides: ['${safeFileName(nb.name)}.pdf'],
            title: nb.name,
          ),
        );
      case 'print':
        final d = doc;
        if (d == null) return;
        await Printing.layoutPdf(
          name: nb.name,
          onLayout: (_) async => buildNotebookPdf(store, d, background: await exportBackgroundPref(store)),
        );
      case 'delete':
        if (!await confirmDeleteNotebook(context, nb)) return;
        _deleted = true;
        _discardPending();
        await store.deleteNotebook(widget.index, nb);
        if (mounted) Navigator.of(context).pop('deleted');
    }
  }

  Future<void> _toggleLock() async {
    if (nb.pin != null) {
      final p = await askPin(context, context.l10n.notebookUnlockTitle, subtitle: context.l10n.notebookUnlockHint);
      if (p == null) return;
      if (hashPin(p) != nb.pin) {
        if (mounted) snack(context, context.l10n.libraryWrongPin);
        return;
      }
      _set(() => nb.pin = null);
      await _saveIndex();
      if (mounted) snack(context, context.l10n.notebookUnlocked);
      return;
    }
    final a = await askPin(context, context.l10n.notebookLockTitle, subtitle: context.l10n.notebookLockHint);
    if (a == null || !mounted) return;
    if (a.length < 4) {
      snack(context, context.l10n.notebookPinShort);
      return;
    }
    final b = await askPin(context, context.l10n.notebookPinRepeat);
    if (b == null || !mounted) return;
    if (a != b) {
      snack(context, context.l10n.notebookPinMismatch);
      return;
    }
    _set(() => nb.pin = hashPin(a));
    await _saveIndex();
    if (mounted) snack(context, context.l10n.notebookLocked);
  }

  /// Estilo de hoja: fondo, papel y espaciado de la hoja que se ve o de todo el cuaderno
  /// (en ese caso también de las hojas que se agreguen).
  Future<void> _styleDialog() async {
    final d = doc;
    if (d == null) return;
    final k = curSheet;
    final r = await showStyleDialog(context, d, store: store, sheet: k);
    if (r == null || !mounted) return;
    void apply(SheetMeta m) {
      m.bg = r.bg;
      m.image = r.bg == 'image' ? r.image : null;
      m.paper = r.paper;
      m.spacing = r.spacing;
      m.size = r.size;
    }

    if (nb.canvas) {
      // lienzo: solo el color del papel, en todas las franjas (y en las que se agreguen)
      nb.paper = r.paper;
      _indexDirty = true;
      for (final m in d.sheets) {
        m.paper = r.paper;
      }
    } else if (r.all) {
      nb.bg = r.bg;
      nb.image = r.bg == 'image' ? r.image : null;
      nb.paper = r.paper;
      nb.spacing = r.spacing;
      nb.size = r.size;
      _indexDirty = true;
      d.sheets.forEach(apply);
    } else {
      apply(d.sheets[k]);
    }
    _structure.value++;
    _docChanged();
    editorKey.currentState?.refresh();
    if (mounted) _set(() {});
  }
}
