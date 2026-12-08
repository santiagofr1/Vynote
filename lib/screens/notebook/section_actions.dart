part of 'notebook_screen.dart';

/// Secciones: cambiar, crear, renombrar, mover y borrar.
extension SectionActions on NotebookScreenState {
  // ================= secciones =================
  /// Despliega la lista de secciones debajo del botón del panel ([anchor], global) y ejecuta lo que se elija.
  Future<void> _sectionsList(Rect anchor) async {
    if (doc == null || _switching) return;
    final r = await showSectionsList(context, anchor, nb);
    if (r == null || !mounted) return;
    final id = r.id;
    switch (r.action) {
      case SectionAction.open:
        if (id != null) await _switchSection(id);
      case SectionAction.create:
        await _newSection();
      case SectionAction.rename:
        if (id != null) await _renameSection(id);
      case SectionAction.moveUp:
        if (id != null) await _moveSection(id, -1);
      case SectionAction.moveDown:
        if (id != null) await _moveSection(id, 1);
      case SectionAction.delete:
        if (id != null) await _deleteSection(id);
    }
  }

  /// Cambia a la sección [id]: guarda lo pendiente y espera el guardado, suelta el documento (es otro: el historial
  /// de deshacer se vacía), activa la sección y reabre en su última hoja vista.
  Future<void> _switchSection(String id) async {
    if (_switching || doc == null || id == nb.activeSection.id) return;
    _switching = true;
    try {
      await stopVoice(); // una grabación en curso es de la sección que se deja: se guarda antes
      await _flush();
      await store.settle(nb.id);
      if (!mounted) return;
      // el documento viejo ya no vale: las hojas de [nb] van a ser otras
      searching = false;
      hits = [];
      searchCtrl.clear();
      _set(() => doc = null);
      NotebookDoc d;
      try {
        d = await store.openSection(nb, id);
      } catch (e) {
        if (mounted) snack(context, context.l10n.notebookSectionOpenFailed(errText(context.l10n, e)));
        d = await store.openNotebook(nb, around: nb.last); // se vuelve a la que estaba
      }
      if (!mounted) return;
      _indexDirty = true;
      sheetNotifier.value = nb.last.clamp(0, d.sheetCount - 1);
      _structure.value++;
      _headings.value++;
      _liveVersion.value++;
      _set(() => doc = d);
      await _saveIndex();
    } finally {
      _switching = false;
    }
  }

  String _newSectionName() {
    var n = nb.sections.length + 1;
    while (nb.sections.any((s) => s.name == context.l10n.notebookSectionDefault(n))) {
      n++;
    }
    return context.l10n.notebookSectionDefault(n);
  }

  /// Nueva sección al final, con una hoja en blanco del estilo del cuaderno; se abre.
  Future<void> _newSection() async {
    final n = (await askText(
      context,
      context.l10n.sectionNew,
      initial: _newSectionName(),
      hint: context.l10n.notebookSectionHint,
      ok: context.l10n.commonCreate,
    ))?.trim();
    if (n == null || n.isEmpty || !mounted) return;
    final s = nb.addSection(n); // todavía solo en memoria: la hoja en blanco se escribe al abrirla
    await _switchSection(s.id);
  }

  Future<void> _renameSection(String id) async {
    final s = nb.sectionById(id);
    if (s == null) return;
    final n = (await askText(context, context.l10n.notebookSectionRename, initial: s.name))?.trim();
    if (n == null || n.isEmpty || !mounted) return;
    nb.renameSection(id, n);
    await _saveSections();
  }

  Future<void> _moveSection(String id, int delta) async {
    if (!nb.moveSection(id, delta)) return;
    await _saveSections();
  }

  /// Guarda `notebook.json` con los cambios de las secciones (nombre, orden) y refresca lo que las muestra.
  Future<void> _saveSections() async {
    final d = doc;
    if (d == null) return;
    nb.touch();
    _indexDirty = true;
    _structure.value++;
    if (mounted) _set(() {});
    await store.saveNotebook(d);
    await _saveIndex();
  }

  /// Borra la sección [id] con todas sus hojas (pide confirmación y dice cuántas son). Si es la abierta, se pasa antes a otra.
  Future<void> _deleteSection(String id) async {
    final s = nb.sectionById(id);
    if (s == null) return;
    if (nb.sections.length < 2) {
      snack(context, context.l10n.notebookLastSection);
      return;
    }
    final n = nb.sheetCountOf(id);
    if (!await confirmDelete(
      context,
      context.l10n.notebookDeleteSectionTitle(s.name),
      context.l10n.notebookDeleteSectionBody(n),
    )) {
      return;
    }
    if (!mounted) return;
    if (id == nb.activeSection.id) {
      // se pasa a la sección de al lado (la de abajo, o la de arriba si era la última)
      final i = nb.sections.indexWhere((x) => x.id == id);
      final next = nb.sections[i + 1 < nb.sections.length ? i + 1 : i - 1].id;
      await _switchSection(next);
      if (!mounted || doc == null) return;
    }
    // los archivos de sus hojas los borra el guardado: ya no figuran entre las hojas vivas del cuaderno
    if (nb.removeSection(id) == null) return;
    await _saveSections();
  }
}
