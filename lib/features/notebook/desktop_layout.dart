part of 'notebook_screen.dart';

/// La pantalla del cuaderno con la interfaz de escritorio (Linux, Windows, macOS): barra de título con menús y
/// buscador, cinta de herramientas, pestañas de sección, panel lateral a la derecha y barra de estado.
extension DesktopLayout on NotebookScreenState {
  /// Lo que le piden los menús y la cinta a esta pantalla.
  DeskActions get _desk => DeskActions(
    nb: nb,
    editor: () => editorKey.currentState,
    hasDoc: doc != null,
    bookmarked: () => doc != null && doc!.sheets[curSheet].bookmark,
    sideOpen: () => sideOpen,
    insert: (v) => unawaited(runInsert(v)),
    more: (v) => unawaited(runMore(v)),
    sections: (r) => unawaited(_sectionsList(r)),
    bookmark: () => unawaited(_bookmarkCurrent()),
    toggleSide: _toggleSide,
    newSection: () => unawaited(_newSection()),
    find: _findInNotebook,
    shortcuts: () => unawaited(showShortcutsDialog(context)),
    leave: () => unawaited(leave()),
  );

  void _toggleSide() => _set(() => sideOpen = !sideOpen);

  /// Ctrl+F / Editar > Buscar: abre la búsqueda y deja el cursor en el campo de la barra de título.
  void _findInNotebook() {
    if (fullscreen) return;
    _set(() => searching = true);
    searchFocus.requestFocus();
  }

  /// Todo lo de arriba de la hoja en escritorio: barra de título, cinta y aviso de cambios remotos.
  List<Widget> _desktopTop() {
    final a = _desk;
    return [
      if (!fullscreen)
        DesktopTitleBar(
          actions: a,
          reading: reading,
          title: NotebookTitle(
            nb: nb,
            doc: () => doc,
            curSheet: () => curSheet,
            refresh: Listenable.merge([sheetNotifier, _structure]),
            onRename: _renameNotebook,
            desktop: true,
          ),
          searchField: NotebookSearchField(
            controller: searchCtrl,
            nbName: nb.name,
            desktop: true,
            focusNode: searchFocus,
            onChanged: (q) {
              if (!searching) _set(() => searching = true);
              _search(q);
            },
            onClose: _closeSearch,
          ),
          exitReading: reading
              ? TextButton.icon(
                  key: const Key('exitReading'),
                  onPressed: () => _set(() => reading = false),
                  icon: const Icon(Symbols.menu_book, weight: 300, size: 18),
                  label: Text(context.l10n.menuMoreReadingExit),
                )
              : null,
        ),
      if (!fullscreen && !reading) DesktopRibbon(actions: a, refresh: Listenable.merge([sheetNotifier, _structure])),
      if (!fullscreen && widget.sync != null)
        RemoteBanner(sync: widget.sync!, nbId: nb.id, onRefresh: () => leave('refresh')),
    ];
  }

  /// El cuerpo de escritorio: pestañas de sección + hoja, el panel lateral y la barra de estado.
  List<Widget> _desktopBody(Widget editor) {
    return [
      Expanded(
        child: Row(
          children: [
            Expanded(
              child: Column(
                children: [
                  DesktopSectionTabs(
                    nb: nb,
                    onOpen: (id) => unawaited(_switchSection(id)),
                    onList: (r) => unawaited(_sectionsList(r)),
                    onNew: reading ? null : () => unawaited(_newSection()),
                  ),
                  Expanded(child: editor),
                ],
              ),
            ),
            // modo lectura: solo la hoja (sin panel lateral ni barra de estado)
            if (sideOpen && !fullscreen && !reading)
              DesktopSidePanel(
                nb: nb,
                tab: sideTab,
                onTab: (t) => _set(() => sideTab = t),
                index: () => _indexPanel(embedded: true),
                pages: () => _pagesPanel(embedded: true),
              ),
          ],
        ),
      ),
      if (!fullscreen && !reading)
        DesktopStatusBar(
          nb: nb,
          doc: () => doc,
          curSheet: () => curSheet,
          refresh: Listenable.merge([sheetNotifier, _structure]),
          editor: () => editorKey.currentState,
          sync: widget.sync,
          onOpenSync: widget.onOpenSync,
        ),
    ];
  }

  /// El editor se arma después de la cinta en el mismo cuadro: cuando aparece (o cambia de sección) se pide un
  /// cuadro más para que la cinta lo encuentre.
  void _pokeRibbon() {
    if (doc == null || editorKey.currentState != null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && editorKey.currentState != null) _set(() {});
    });
  }
}
