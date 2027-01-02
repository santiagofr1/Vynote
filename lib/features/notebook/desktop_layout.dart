part of 'notebook_screen.dart';

/// La pantalla del cuaderno con la interfaz de escritorio (Linux, Windows, macOS): barra de arriba, columna de hojas e
/// índice, pestañas de sección sobre la hoja, panel de herramientas y barra de estado.
extension DesktopLayout on NotebookScreenState {
  /// Lo que le piden los menús y el panel a esta pantalla.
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
    find: _findInNotebook,
    shortcuts: () => unawaited(showShortcutsDialog(context)),
    spellCheck: _setSpellCheck,
    leave: () => unawaited(leave()),
  );

  void _toggleSide() => _set(() => sideOpen = !sideOpen);

  void _setSpellCheck(bool v) {
    LanguageScope.maybeOf(context)?.spellCheck = v;
    unawaited(store.savePrefs({'spellCheck': v}));
    _set(() {});
  }

  /// La pestaña Buscar de la columna está a la vista (ahí salen los resultados).
  bool get _columnSearch => sideOpen && !reading && !fullscreen && sideTab == SideTab.search;

  /// Ctrl+F / Vista > Buscar: abre la búsqueda y deja el cursor en el campo de la barra de arriba.
  void _findInNotebook() {
    if (fullscreen) return;
    _set(() => searching = true);
    searchFocus.requestFocus();
  }

  Widget _desktop(Widget editor) {
    final a = _desk;
    final chrome = !fullscreen && !reading;
    final (leftWidth, rightWidth) = NotebookLayout.widths(MediaQuery.sizeOf(context).width);
    final refresh = Listenable.merge([sheetNotifier, _structure]);
    return NotebookLayout(
      bare: fullscreen,
      top: fullscreen
          ? null
          : NotebookDeskTopBar(
              actions: a,
              reading: reading,
              onExitReading: () => _set(() => reading = false),
              onSettings: widget.onOpenSettings,
              title: NotebookTitle(
                nb: nb,
                doc: () => doc,
                curSheet: () => curSheet,
                refresh: refresh,
                onRename: _renameNotebook,
                desktop: true,
              ),
              searchField: NotebookSearchField(
                controller: searchCtrl,
                nbName: nb.name,
                desktop: true,
                focusNode: searchFocus,
                onChanged: (q) {
                  _set(() => searching = true);
                  _search(q);
                },
                onClose: _closeSearch,
              ),
            ),
      banner: !fullscreen && widget.sync != null
          ? RemoteBanner(sync: widget.sync!, nbId: nb.id, onRefresh: () => leave('refresh'))
          : null,
      // modo lectura y pantalla completa: sin columna, panel ni barra de estado
      left: chrome && sideOpen ? _sideColumn(leftWidth) : null,
      sections: DesktopSectionTabs(
        nb: nb,
        onOpen: (id) => unawaited(_switchSection(id)),
        onList: (r) => unawaited(_sectionsList(r)),
        onNew: reading ? null : () => unawaited(_newSection()),
      ),
      editor: editor,
      right: chrome ? ToolPanel(actions: a, tab: toolTab, refresh: refresh, width: rightWidth) : null,
      status: chrome
          ? DesktopStatusBar(
              nb: nb,
              doc: () => doc,
              curSheet: () => curSheet,
              refresh: refresh,
              editor: () => editorKey.currentState,
              sync: widget.sync,
              onOpenSync: widget.onOpenSync,
              onSections: (r) => unawaited(_sectionsList(r)),
            )
          : null,
    );
  }

  Widget _sideColumn(double width) {
    final tab = SideTab.of(nb).contains(sideTab) ? sideTab : SideTab.toc;
    final outline = Listenable.merge([_headings, _structure]);
    return ListenableBuilder(
      listenable: outline,
      builder: (context, _) => DesktopSidePanel(
        nb: nb,
        tab: tab,
        width: width,
        onTab: (t) => _set(() => sideTab = t),
        onNewSheet: nb.canvas || doc == null ? null : () => _addSheetAfter(curSheet),
        onMindMap: tab == SideTab.toc && buildOutline(nb).isNotEmpty ? () => exportMindMapFlow(context, nb) : null,
        // (mientras se cambia de sección no hay documento: la columna queda vacía)
        body: doc == null ? const SizedBox.shrink() : _sideBody(tab, outline),
      ),
    );
  }

  Widget _sideBody(SideTab tab, Listenable outline) => switch (tab) {
    SideTab.pages || SideTab.marked => KeyedSubtree(
      key: const Key('pagesPanel'),
      child: SheetsList(
        key: ValueKey(tab),
        doc: doc!,
        thumbs: thumbs,
        current: sheetNotifier,
        structure: _structure,
        liveVersion: _liveVersion,
        onlyBookmarks: tab == SideTab.marked,
        onOpen: _goTo,
        onToggleBookmark: (k) => unawaited(_bookmarkSheet(k)),
        onAction: _sheetAction,
        onMove: _moveSheet,
      ),
    ),
    SideTab.toc => KeyedSubtree(
      key: const Key('indexPanel'),
      child: IndexTree(
        nb: nb,
        refresh: outline,
        editor: () => editorKey.currentState,
        collapsed: _collapsed,
        onOpen: _openEntry,
        onAction: _entryAction,
      ),
    ),
    SideTab.search => SearchTab(
      nb: nb,
      controller: searchCtrl,
      hits: hits,
      sheetCount: doc!.sheetCount,
      sheetCard: _searchSheetCard,
      onChanged: (q) {
        _set(() {}); // el número de hoja y los títulos se resuelven al instante
        _search(q);
      },
      onHit: _goHit,
      onOpenEntry: _openEntry,
      onOpenSheet: _goTo,
    ),
  };

  /// La miniatura de la hoja pedida por número en la pestaña Buscar.
  Widget _searchSheetCard(int k) => Builder(
    builder: (context) => SheetCard(
      doc: doc!,
      sheet: k,
      current: k == curSheet,
      thumbs: thumbs,
      liveVersion: _liveVersion,
      version: _structure.value * 1000003,
      onOpen: () => _goTo(k),
      onToggleBookmark: () => unawaited(_bookmarkSheet(k)),
      onMenu: (at) async {
        final v = await showSheetContextMenu(context, at, k: k, count: doc!.sheetCount);
        if (v != null && mounted) _sheetAction(k, v);
      },
    ),
  );

  /// El editor se arma después del panel en el mismo cuadro: cuando aparece (o cambia de sección) se pide un
  /// cuadro más para que el panel lo encuentre.
  void _pokeEditor() {
    if (doc == null || editorKey.currentState != null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && editorKey.currentState != null) _set(() {});
    });
  }
}
