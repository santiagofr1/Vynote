part of 'library_screen.dart';

/// Biblioteca de escritorio (Linux, Windows y macOS): barra de arriba, árbol de carpetas a la izquierda, lista (o
/// portadas) en el centro y vista previa a la derecha. La tablet no pasa por acá (ver `desktopUi`).
extension _LibraryDesktop on _LibraryState {
  /// Lo que se ve en el centro: carpetas y cuadernos de la búsqueda, de Favoritos, de Recientes o de la carpeta actual.
  (List<Folder>, List<Notebook>) _deskItems(NotesIndex idx) {
    if (searching) {
      final h = idx.search(query);
      return (h.folders, _sorted(h.notebooks));
    }
    if (deskFilter == 'fav') return (<Folder>[], _sorted([...idx.notebooks.where((n) => n.favorite)]));
    if (deskFilter == 'recent') {
      final l = [...idx.notebooks]..sort((a, b) => b.updated.compareTo(a.updated));
      return (<Folder>[], l.take(20).toList());
    }
    return (idx.childrenOf(current), _sorted(idx.notebooksIn(current)));
  }

  Notebook? get _deskNb => deskSel == null ? null : index?.notebooks.where((n) => n.id == deskSel).firstOrNull;
  Folder? get _deskFolder => deskSel == null ? null : index?.folderById(deskSel);

  /// Migas de pan o título suelto de la zona central.
  List<(String, VoidCallback?)> _deskCrumbs(NotesIndex idx) {
    final l = context.l10n;
    if (searching) return [(l.deskLibResults(query.trim()), null)];
    if (deskFilter == 'fav') return [(l.deskLibFavorites, null)];
    if (deskFilter == 'recent') return [(l.deskLibRecent, null)];
    final path = idx.pathOf(current);
    return [
      (l.deskLibLibrary, path.isEmpty ? null : () => _goTo(null)),
      for (var i = 0; i < path.length; i++) (path[i].name, i == path.length - 1 ? null : () => _goTo(path[i].id)),
    ];
  }

  void _deskSelect(String id) {
    deskFocus.requestFocus();
    if (deskSel != id) _set(() => deskSel = id);
  }

  void _deskSetFilter(String f) => _set(() {
    deskFilter = f;
    current = null;
    deskSel = null;
    searchCtl.clear();
    query = '';
  });

  void _deskSetView(String v) {
    if (tools.libraryView == v) return;
    _set(() => tools.libraryView = v);
    unawaited(store.savePrefs(tools.toJson()));
  }

  void _deskClearQuery() {
    _set(() {
      searchCtl.clear();
      query = '';
    });
    deskFocus.requestFocus();
  }

  /// Backspace / Alt+←: sale de la búsqueda, del filtro o sube una carpeta.
  void _deskUp(NotesIndex idx) {
    if (searching) {
      _deskClearQuery();
    } else if (deskFilter != null) {
      _goTo(null);
    } else if (current != null) {
      _goTo(idx.folderById(current)?.parent);
    }
  }

  void _deskOpenSelected() {
    final nb = _deskNb, f = _deskFolder;
    if (nb != null) {
      unawaited(_open(nb));
    } else if (f != null) {
      _goTo(f.id);
    }
  }

  void _deskRenameSelected() {
    final nb = _deskNb, f = _deskFolder;
    if (nb != null) {
      unawaited(_rename(nb));
    } else if (f != null) {
      unawaited(_renameFolder(f));
    }
  }

  void _deskDeleteSelected() {
    final nb = _deskNb, f = _deskFolder;
    if (nb != null) {
      unawaited(_delete(nb));
    } else if (f != null) {
      unawaited(_deleteFolder(f));
    }
  }

  /// Flechas: mueve la selección por las filas (carpetas primero, como en la lista).
  void _deskMove(NotesIndex idx, int delta) {
    final (fs, ns) = _deskItems(idx);
    final ids = [for (final f in fs) f.id, for (final n in ns) n.id];
    if (ids.isEmpty) return;
    final cur = deskSel == null ? -1 : ids.indexOf(deskSel!);
    final next = cur < 0 ? (delta > 0 ? 0 : ids.length - 1) : (cur + delta).clamp(0, ids.length - 1);
    _set(() => deskSel = ids[next]);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !scroll.hasClients) return;
      final p = scroll.position, top = next * kDeskLibRowHeight;
      if (top < p.pixels) {
        scroll.jumpTo(top);
      } else if (top + kDeskLibRowHeight > p.pixels + p.viewportDimension) {
        scroll.jumpTo(top + kDeskLibRowHeight - p.viewportDimension);
      }
    });
  }

  /// Atajos de la biblioteca. Con un campo de texto enfocado solo valen Ctrl+F y Esc.
  KeyEventResult _deskKey(NotesIndex idx, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    final hw = HardwareKeyboard.instance;
    final ctrl = hw.isControlPressed || hw.isMetaPressed;
    if (ctrl && k == LogicalKeyboardKey.keyF) {
      searchFocus.requestFocus();
      searchCtl.selection = TextSelection(baseOffset: 0, extentOffset: searchCtl.text.length);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.escape) {
      if (searching || searchCtl.text.isNotEmpty) {
        _deskClearQuery();
        return KeyEventResult.handled;
      }
      if (searchFocus.hasFocus) {
        deskFocus.requestFocus();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    final editing = FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EditableText>() != null;
    if (editing) return KeyEventResult.ignored;
    if (ctrl && k == LogicalKeyboardKey.keyN) {
      if (e is KeyRepeatEvent) return KeyEventResult.handled;
      unawaited(hw.isShiftPressed ? _createFolder() : _createNotebook());
      return KeyEventResult.handled;
    }
    if (e is KeyRepeatEvent && k != LogicalKeyboardKey.arrowUp && k != LogicalKeyboardKey.arrowDown) {
      return KeyEventResult.ignored;
    }
    if (k == LogicalKeyboardKey.arrowDown || k == LogicalKeyboardKey.arrowUp) {
      if (tools.libraryView == 'list') _deskMove(idx, k == LogicalKeyboardKey.arrowDown ? 1 : -1);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) {
      _deskOpenSelected();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.f2) {
      _deskRenameSelected();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.delete) {
      _deskDeleteSelected();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.backspace || (hw.isAltPressed && k == LogicalKeyboardKey.arrowLeft)) {
      _deskUp(idx);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Widget _desktopScaffold(NotesIndex idx) {
    final cs = Theme.of(context).colorScheme;
    final (folders, nbs) = _deskItems(idx);
    final list = tools.libraryView != 'grid';
    final selNb = _deskNb, selFolder = selNb == null ? _deskFolder : null;
    return Scaffold(
      backgroundColor: cs.surface,
      body: Focus(
        focusNode: deskFocus,
        autofocus: true,
        onKeyEvent: (_, e) => _deskKey(idx, e),
        child: Column(
          children: [
            DeskLibTopBar(
              searchCtl: searchCtl,
              searchFocus: searchFocus,
              view: list ? 'list' : 'grid',
              onNewNotebook: () => unawaited(_createNotebook()),
              onNewFolder: () => unawaited(_createFolder()),
              onImport: () => unawaited(importVynote()),
              onImportFolder: () => unawaited(importFolder()),
              onQuery: (v) => _set(() => query = v),
              onClearQuery: _deskClearQuery,
              onView: _deskSetView,
              onMenu: _settings,
            ),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DeskLibTree(
                    index: idx,
                    current: searching ? null : current,
                    filter: searching ? null : deskFilter,
                    expanded: deskExpanded,
                    onHome: () => _goTo(null),
                    onFilter: _deskSetFilter,
                    onFolder: _goTo,
                    onToggle: (id) =>
                        _set(() => deskExpanded.contains(id) ? deskExpanded.remove(id) : deskExpanded.add(id)),
                    onFolderMenu: _folderOptions,
                    onDrop: _drop,
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        DeskLibTitle(crumbs: _deskCrumbs(idx)),
                        Expanded(child: _deskCenter(idx, folders, nbs, list)),
                      ],
                    ),
                  ),
                  if (list) _deskPreview(idx, selNb, selFolder),
                ],
              ),
            ),
            DeskLibStatusBar(notebooks: nbs.length, folders: folders.length, sync: sync, onOpenSync: _openSyncSheet),
          ],
        ),
      ),
    );
  }

  Widget _deskCenter(NotesIndex idx, List<Folder> folders, List<Notebook> nbs, bool list) {
    if (folders.isEmpty && nbs.isEmpty) {
      return CustomScrollView(
        slivers: [
          LibraryEmpty(searching: searching, inFolder: current != null, favorites: !searching && deskFilter == 'fav'),
        ],
      );
    }
    if (list) {
      return DeskLibList(
        folders: folders,
        notebooks: nbs,
        index: idx,
        thumbs: thumbs,
        source: thumbnails,
        selected: deskSel,
        searching: searching,
        scroll: scroll,
        scrollKey: _scrollKey,
        auto: auto,
        onSelect: _deskSelect,
        onOpenFolder: (f) => _goTo(f.id),
        onOpenNotebook: (nb) => unawaited(_open(nb)),
        onFolderMenu: _folderOptions,
        onNotebookMenu: _options,
        onHoldCancel: _closeMenu,
        onDrop: _drop,
      );
    }
    return CustomScrollView(
      key: _scrollKey,
      controller: scroll,
      slivers: [
        if (folders.isNotEmpty)
          LibraryFolderGrid(
            folders: folders,
            index: idx,
            searching: searching,
            pressed: pressed,
            auto: auto,
            onOpen: _goTo,
            onDrop: _drop,
            onHold: _folderOptions,
            onHoldCancel: _closeMenu,
          ),
        if (nbs.isNotEmpty)
          LibraryNotebookGrid(
            notebooks: nbs,
            index: idx,
            source: thumbnails,
            thumbs: thumbs,
            searching: searching,
            pressed: pressed,
            auto: auto,
            onOpen: _open,
            onHold: _options,
            onHoldCancel: _closeMenu,
          ),
      ],
    );
  }

  Widget _deskPreview(NotesIndex idx, Notebook? nb, Folder? f) => DeskLibPreview(
    nb: nb,
    folder: f,
    index: idx,
    source: thumbnails,
    thumb: nb == null ? null : thumbs[nb.id],
    onOpen: () => nb != null ? unawaited(_open(nb)) : _goTo(f!.id),
    onExport: () => nb != null ? unawaited(_export(nb)) : unawaited(_exportFolder(f!)),
    onRename: () => nb != null ? unawaited(_rename(nb)) : unawaited(_renameFolder(f!)),
    onMove: () => nb != null ? unawaited(_moveNotebook(nb)) : unawaited(_moveFolder(f!)),
    onDuplicate: nb == null ? null : () => unawaited(_duplicate(nb)),
    onFavorite: nb == null ? null : () => unawaited(_toggleFavorite(nb)),
    onDelete: () => nb != null ? unawaited(_delete(nb)) : unawaited(_deleteFolder(f!)),
  );
}
