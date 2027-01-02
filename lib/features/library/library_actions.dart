part of 'library_screen.dart';

/// Acciones de la biblioteca: crear, importar, renombrar, duplicar, mover y borrar cuadernos y carpetas.
extension _LibraryActions on _LibraryState {
  /// Elige un archivo (`.vynote`, PDF, PNG o JPG) y lo agrega como cuaderno nuevo (en la carpeta actual). También lo
  /// usan los tests.
  Future<void> importFile() async {
    String name = '';
    try {
      final l = context.l10n;
      final nb = await withDelayedProgress(context, l.libraryImporting, (progress) async {
        final picked = await Pickers.importFile();
        if (picked == null) return null;
        final (bytes, fileName) = picked;
        name = fileName;
        return importFileAsNotebook(
          store,
          bytes,
          fileName,
          taken: {for (final n in index!.notebooks) n.name},
          folder: current,
          onPage: (n) => progress.value = n,
        );
      });
      if (nb == null || !mounted) return;
      index!.notebooks.add(nb);
      await store.saveIndex(index!);
      final t = await store.loadSheetDoc(nb, 0);
      if (!mounted) return;
      _set(() {
        if (t != null) thumbs[nb.id] = t;
      });
      snack(context, context.l10n.libraryImportedAs(nb.name));
    } on UnsupportedImportException {
      if (mounted) snack(context, context.l10n.libraryImportUnsupported(name));
    } catch (e) {
      if (mounted) snack(context, context.l10n.libraryImportFailed(errText(context.l10n, e)));
    }
  }

  /// Elige el `.zip` de una carpeta exportada como Vynote y la recrea (con sus subcarpetas) en la carpeta actual,
  /// con progreso cancelable. También lo usan los tests.
  Future<void> importFolder() async {
    final bytes = await Pickers.folderZip();
    if (bytes == null || !mounted) return;
    final progress = ValueNotifier<(int, int, String)>((0, 1, ''));
    final nav = Navigator.of(context);
    var cancel = false;
    unawaited(
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => FolderImportDialog(progress: progress, onCancel: () => cancel = true),
      ),
    );
    try {
      final before = {for (final n in index!.notebooks) n.id};
      final r = await importFolderZip(
        store,
        index!,
        bytes,
        parent: current,
        onProgress: (a, b, n) => progress.value = (a, b, n),
        cancelled: () => cancel,
      );
      if (nav.canPop()) nav.pop();
      if (!mounted) return;
      if (cancel) {
        snack(context, context.l10n.libraryImportCancelled);
        return;
      }
      await store.saveIndex(index!);
      final loaded = <String, NotebookDoc>{};
      for (final nb in index!.notebooks.where((n) => !before.contains(n.id))) {
        final t = await store.loadSheetDoc(nb, 0);
        if (t != null) loaded[nb.id] = t;
      }
      if (!mounted) return;
      _set(() => thumbs.addAll(loaded));
      final l = context.l10n;
      final fail = r.failed.isEmpty ? '' : l.libraryImportUnreadable(r.failed.length);
      snack(
        context,
        r.folder == null
            ? l.libraryImportedMany(r.imported, fail)
            : l.libraryImportedFolder(r.folder!.name, r.imported, fail),
      );
    } catch (e) {
      if (nav.canPop()) nav.pop();
      if (mounted) snack(context, context.l10n.libraryImportFailed(errText(context.l10n, e)));
    }
  }

  Future<void> _createFolder() async {
    final l = context.l10n;
    // sin nombre se crea igual, como los cuadernos: "Carpeta nueva" (y un número si ya hay otra igual acá) (#74)
    final auto = uniqueName(l.libraryNewFolder, {
      for (final f in index!.folders)
        if (f.parent == current) f.name,
    });
    final typed = await askText(context, l.libraryNewFolder, hint: auto, ok: l.commonCreate);
    if (typed == null || !mounted) return;
    final name = typed.trim().isEmpty ? auto : typed.trim();
    _set(() => index!.folders.add(Folder.create(name, parent: current)));
    await store.saveIndex(index!);
  }

  Future<void> _createNotebook() async {
    final pick = await askNewNotebook(context);
    if (pick == null || !mounted) return;
    // sin nombre se crea igual, con "Mi cuaderno <fecha y hora>" (y un número si ya hay otro igual en ese minuto)
    var name = pick.name.trim();
    if (name.isEmpty) name = uniqueName(autoNotebookName(context.l10n), {for (final n in index!.notebooks) n.name});
    final nb = Notebook.create(name, canvas: pick.canvas)
      ..folder = current
      ..touch();
    final doc = NotebookDoc(nb);
    await store.saveNotebook(doc);
    index!.notebooks.add(nb);
    await store.saveIndex(index!);
    _set(() => thumbs[nb.id] = doc);
    await _open(nb);
  }

  Future<void> _rename(Notebook nb) async {
    final n = await askName(context, context.l10n.libraryRenameNotebook, initial: nb.name);
    if (n == null) return;
    _set(() => nb.name = n);
    await store.saveIndex(index!);
  }

  /// Marca o desmarca el cuaderno como favorito (sale o entra en la vista Favoritos).
  Future<void> _toggleFavorite(Notebook nb) async {
    _set(() => nb.favorite = !nb.favorite);
    await store.saveIndex(index!);
    if (mounted) snack(context, nb.favorite ? context.l10n.notebookFavoriteAdded : context.l10n.notebookFavoriteRemoved);
  }

  Future<void> _duplicate(Notebook nb) async {
    if (!await _unlock(nb)) return;
    if (!mounted) return;
    // se copian los archivos de las hojas: no se carga ni se decodifica nada del cuaderno
    final copy =
        Notebook(
            newId('n'),
            context.l10n.libraryCopySuffix(nb.name),
            bg: nb.bg,
            image: nb.image,
            paper: nb.paper,
            spacing: nb.spacing,
            size: nb.size,
            folder: nb.folder,
            canvas: nb.canvas,
            canvasW: nb.canvasW,
            pin: nb.pin,
          )
          ..copySectionsFrom(nb) // las secciones y las hojas de TODAS (los archivos se copian todos)
          ..touch();
    await store.copyNotebookFiles(nb, copy);
    final t = await store.loadSheetDoc(copy, 0);
    if (t != null) thumbs[copy.id] = t;
    index!.notebooks.add(copy);
    await store.saveIndex(index!);
    _set(() {});
    if (mounted) snack(context, context.l10n.libraryDuplicated);
  }

  Future<void> _delete(Notebook nb) async {
    if (!await confirmDeleteNotebook(context, nb)) return;
    await store.trashNotebook(index!, nb);
    _set(() => thumbs.remove(nb.id));
    unawaited(_countTrash());
  }

  Future<void> _moveNotebook(Notebook nb) async {
    final r = await askMoveTarget(context, index!, title: context.l10n.libraryMoveTitle(nb.name), current: nb.folder);
    if (r == null || !mounted) return;
    _set(() => index!.moveNotebook(nb, r.id));
    await store.saveIndex(index!);
    if (mounted) snack(context, context.l10n.libraryMovedTo(index!.pathLabel(r.id, home: context.l10n.libraryHome)));
  }

  /// Soltó un cuaderno o carpeta sobre una carpeta o miga de pan ([target]; null = Inicio).
  /// Avisa "Movido a X" con "Deshacer".
  Future<void> _drop(LibraryDrag d, String? target) async {
    final idx = index!;
    if (!d.canDropOn(idx, target)) return;
    final before = d.parent;
    final nb = d.nb, f = d.folder;
    if (nb != null) {
      idx.moveNotebook(nb, target);
    } else if (!idx.moveFolder(f!, target)) {
      return;
    }
    _set(() {});
    await store.saveIndex(idx);
    if (!mounted) return;
    snack(
      context,
      nb != null
          ? context.l10n.libraryMovedTo(idx.pathLabel(target, home: context.l10n.libraryHome))
          : context.l10n.libraryMovedFolderTo(idx.pathLabel(target, home: context.l10n.libraryHome)),
      action: SnackBarAction(
        label: context.l10n.libraryUndo,
        onPressed: () async {
          if (nb != null && idx.notebooks.contains(nb)) {
            idx.moveNotebook(nb, before);
          } else if (f != null && idx.folders.contains(f)) {
            f
              ..parent = before
              ..touch();
          } else {
            return; // lo borraron mientras tanto
          }
          if (mounted) _set(() {});
          await store.saveIndex(idx);
        },
      ),
    );
  }

  Future<void> _renameFolder(Folder f) async {
    final n = await askName(context, context.l10n.libraryRenameFolder, initial: f.name);
    if (n == null) return;
    _set(
      () => f
        ..name = n
        ..touch(),
    );
    await store.saveIndex(index!);
  }

  Future<void> _moveFolder(Folder f) async {
    final r = await askMoveTarget(
      context,
      index!,
      title: context.l10n.libraryMoveTitle(f.name),
      current: f.parent,
      exclude: {f.id, ...index!.descendantIds(f.id)},
    );
    if (r == null || !mounted) return;
    if (!index!.moveFolder(f, r.id)) return;
    _set(() {});
    await store.saveIndex(index!);
    if (mounted) {
      snack(context, context.l10n.libraryMovedFolderTo(index!.pathLabel(r.id, home: context.l10n.libraryHome)));
    }
  }

  Future<void> _deleteFolder(Folder f) async {
    final idx = index!;
    final empty = idx.notebooksIn(f.id).isEmpty && idx.childrenOf(f.id).isEmpty;
    FolderDelete? mode;
    if (empty) {
      if (!await confirmDelete(
        context,
        context.l10n.deleteNotebookTitle(f.name),
        context.l10n.libraryFolderEmptyBody,
      )) {
        return;
      }
      mode = FolderDelete.deleteContents;
    } else {
      mode = await _askFolderDelete(f);
      if (mode == null || !mounted) return;
      if (mode == FolderDelete.deleteContents) {
        final n = idx.notebookCount(f.id);
        final ok = await confirmDelete(
          context,
          context.l10n.libraryDeleteAllTitle,
          context.l10n.libraryDeleteAllBody(f.name, n),
        );
        if (!ok || !mounted) return;
      }
    }
    final inside = current == f.id || idx.descendantIds(f.id).contains(current);
    final gone = idx.deleteFolder(f, mode); // cuadernos que se fueron del índice
    _set(() {
      for (final nb in gone) {
        thumbs.remove(nb.id);
      }
      if (inside) current = f.parent;
    });
    await store.saveIndex(idx);
    for (final nb in gone) {
      await store.moveNotebookToTrash(nb);
    }
    unawaited(_countTrash());
  }

  Future<FolderDelete?> _askFolderDelete(Folder f) {
    final parent = index!.pathOf(f.parent).isEmpty ? context.l10n.libraryHome : index!.folderById(f.parent)!.name;
    return showDialog<FolderDelete>(
      context: context,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        return AlertDialog(
          scrollable: true,
          icon: Icon(Symbols.folder_delete, color: cs.error, weight: 300),
          title: Text(ctx.l10n.deleteNotebookTitle(f.name)),
          content: Text(ctx.l10n.libraryFolderWhatToDo, style: TextStyle(color: cs.onSurfaceVariant)),
          actionsOverflowDirection: VerticalDirection.down,
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.l10n.commonCancel)),
            FilledButton.tonal(
              key: const Key('folderKeep'),
              onPressed: () => Navigator.pop(ctx, FolderDelete.moveContentsToParent),
              child: Text(ctx.l10n.libraryFolderKeep(parent)),
            ),
            FilledButton(
              key: const Key('folderDeleteAll'),
              style: FilledButton.styleFrom(backgroundColor: cs.error, foregroundColor: cs.onError),
              onPressed: () => Navigator.pop(ctx, FolderDelete.deleteContents),
              child: Text(ctx.l10n.libraryDeleteAllTitle),
            ),
          ],
        );
      },
    );
  }
}
