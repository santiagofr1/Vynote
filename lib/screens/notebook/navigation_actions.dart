part of 'notebook_screen.dart';

/// Ir a un link, a una hoja o a un título del índice, y editar los títulos desde el panel.
extension NavigationActions on NotebookScreenState {
  /// Abre el destino de un link: la web en el navegador, otra hoja (de esta o de otra sección) o otro cuaderno
  /// (se cierra este y la biblioteca abre el otro).
  Future<void> _openLink(LinkTarget t) async {
    switch (t) {
      case LinkWeb(:final uri):
        var ok = false;
        try {
          ok = await linkLauncher(uri);
        } catch (_) {
          // el aviso de abajo le dice al usuario que no abrió
        }
        if (!ok && mounted) snack(context, context.l10n.notebookLinkFailed);
      case LinkSheet(:final id):
        await _goToSheetId(id);
      case LinkNotebook(:final id):
        if (!widget.index.notebooks.any((n) => n.id == id)) {
          snack(context, context.l10n.libraryNotebookGone);
          return;
        }
        await leave('open:$id');
    }
  }

  /// Lleva la vista a la hoja de id [id], cambiando de sección si es de otra.
  Future<void> _goToSheetId(String id) async {
    final k = nb.sheets.indexWhere((m) => m.id == id);
    if (k >= 0) return _goTo(k);
    final other = nb.otherSheets.where((m) => m.id == id).firstOrNull;
    if (other == null) {
      snack(context, context.l10n.notebookSheetGone);
      return;
    }
    final sec = other.section.isEmpty ? nb.sections.first.id : other.section;
    await _switchSection(sec);
    if (!mounted || doc == null || nb.activeSection.id != sec) return;
    await WidgetsBinding.instance.endOfFrame; // que el editor nuevo ya esté armado
    if (!mounted) return;
    final j = nb.sheets.indexWhere((m) => m.id == id);
    if (j >= 0) _goTo(j);
  }

  /// Lleva la vista al título [e] (cambiando de sección si es de otra).
  Future<void> _openEntry(OutlineEntry e) async {
    if (e.sectionId != nb.activeSection.id) {
      await _switchSection(e.sectionId);
      if (!mounted || doc == null || nb.activeSection.id != e.sectionId) return;
      await WidgetsBinding.instance.endOfFrame; // que el editor nuevo ya esté armado
      if (!mounted) return;
    }
    sheetNotifier.value = e.sheet;
    editorKey.currentState?.scrollToSheetY(e.sheet, e.y);
    if (_compact && indexOpen) _set(() => indexOpen = false);
  }

  /// Renombrar, cambiar de nivel o quitar un título desde el panel (puede ser de cualquier sección).
  Future<void> _entryAction(OutlineEntry e, IndexAction a) async {
    final m = nb.sheetsOf(e.sectionId).where((x) => x.id == e.sheetId).firstOrNull;
    final h = m?.heads.where((x) => x.id == e.headingId).firstOrNull;
    if (m == null || h == null) return;
    switch (a) {
      case IndexAction.rename:
        final n = (await askText(context, context.l10n.indexRenameTitle, initial: h.title))?.trim();
        if (n == null || n.isEmpty || !mounted) return;
        h.title = n.length > 120 ? n.substring(0, 120) : n;
      case IndexAction.levelUp:
        h.level = (e.level - 1).clamp(1, 9); // sobre el nivel que se ve, no sobre el guardado
      case IndexAction.levelDown:
        h.level = (e.level + 1).clamp(1, 9);
      case IndexAction.remove:
        m.heads.remove(h);
    }
    m.updated = DateTime.now().millisecondsSinceEpoch;
    _headings.value++;
    _docChanged();
    editorKey.currentState?.headingsChanged();
    if (mounted) _set(() {});
  }
}
