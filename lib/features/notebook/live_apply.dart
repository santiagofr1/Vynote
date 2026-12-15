import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../core/domain/domain.dart';
import '../../core/domain/ports.dart';
import '../../core/log.dart';
import '../../sync/live_notebook.dart';
import '../editor/page_editor/page_editor.dart';
import 'notebook_screen.dart';

/// Qué pasó al aplicar en vivo un `notebook.json` de la nube (ver [applyRemoteNotebook]).
enum LiveApply {
  /// No se pudo sin riesgo: no se tocó nada.
  refused,

  /// Solo cambiaron datos (títulos, fondos, marcadores, secciones...): las hojas siguen en el mismo orden.
  data,

  /// Se borraron, agregaron o movieron hojas de la sección abierta.
  structure,
}

/// Aplica a [doc] (el cuaderno abierto) el `notebook.json` de la nube ya leído en [remote]. TODO es sincrónico (sin awaits
/// en el medio: nada se edita a la mitad) y no marca nada sucio: lo que se aplica ya es lo que hay en disco.
///
/// Se niega ([LiveApply.refused], sin tocar nada) si:
///  - la sección abierta ya no existe en la nube o quedó sin hojas;
///  - se borró una hoja que está sucia o fijada ([pinned]: selección, foco, trazo, historial...);
///  - llegó una hoja cuyo archivo todavía no está en disco ([fileExists]);
///  - cambia la estructura y alguien está editando ([editing]) o hay algo pasado del final de la última hoja;
///  - es un lienzo y cambió su estructura (en un lienzo hay una hoja por sección).
/// Las hojas que siguen conservan su objeto [SheetMeta] (solo se les copian los datos); las de las otras secciones y la
/// lista de secciones se reemplazan por las de la nube, conservando la sección abierta y la última hoja vista.
LiveApply applyRemoteNotebook(
  NotebookDoc doc,
  Notebook remote, {
  required Set<String> pinned,
  required bool Function(String sheetId) fileExists,
  required bool Function() editing,
}) {
  final nb = doc.nb;
  if (remote.sectionById(nb.active) == null) return LiveApply.refused;
  final tgt = [
    for (final m in remote.allSheets)
      if (m.section == nb.active) m,
  ];
  if (tgt.isEmpty) return LiveApply.refused;
  final cur = [for (final m in nb.sheets) m.id], tgtIds = [for (final m in tgt) m.id];
  final curSet = cur.toSet(), tgtSet = tgtIds.toSet();
  final gone = curSet.difference(tgtSet), fresh = tgtSet.difference(curSet);
  final reordered = gone.isEmpty && fresh.isEmpty && !_same(cur, tgtIds);
  final structural = gone.isNotEmpty || fresh.isNotEmpty || reordered;

  if (nb.canvas) {
    // en un lienzo la estructura es fija: una hoja por sección
    if (structural || !_same([for (final m in nb.allSheets) m.id], [for (final m in remote.allSheets) m.id])) {
      return LiveApply.refused;
    }
    if (!_same([for (final s in nb.sections) s.id], [for (final s in remote.sections) s.id])) return LiveApply.refused;
  }
  for (final id in gone) {
    if (doc.isSheetDirty(id) || pinned.contains(id)) return LiveApply.refused;
  }
  for (final id in fresh) {
    if (!fileExists(id)) return LiveApply.refused;
  }
  if (structural && (editing() || doc.hasOverflow)) return LiveApply.refused;

  // 1) las nuevas, al final sin cargar (así nunca se intenta borrar la última hoja que queda)
  final byId = {for (final m in tgt) m.id: m};
  for (final id in tgtIds) {
    if (fresh.contains(id)) doc.insertUnloadedSheet(doc.sheetCount, byId[id]!);
  }
  // 2) las que se fueron, de la última a la primera
  for (var i = doc.sheetCount - 1; i >= 0; i--) {
    if (gone.contains(doc.sheets[i].id)) doc.deleteSheet(i, markDirty: false);
  }
  // 3) el orden de la nube
  for (var i = 0; i < tgtIds.length; i++) {
    if (doc.sheets[i].id == tgtIds[i]) continue;
    doc.moveSheet(doc.indexOfSheet(tgtIds[i]), i, markDirty: false);
  }
  // 4) los datos de cada hoja (el mismo objeto, no se reemplaza)
  for (final m in doc.sheets) {
    final r = byId[m.id];
    if (r == null || identical(r, m)) continue;
    m
      ..title = r.title
      ..bookmark = r.bookmark
      ..bg = r.bg
      ..image = r.image
      ..paper = r.paper
      ..spacing = r.spacing
      ..size = r.size
      ..rev = r.rev
      ..updated = r.updated
      ..heads = r.heads;
  }
  // 5) secciones y hojas de las otras secciones
  nb.sections
    ..clear()
    ..addAll(remote.sections);
  nb.otherSheets
    ..clear()
    ..addAll([
      for (final m in remote.allSheets)
        if (m.section != nb.active) m,
    ]);
  nb.last = nb.last.clamp(0, nb.sheets.length - 1);
  return structural ? LiveApply.structure : LiveApply.data;
}

bool _same(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Aplica a [doc] y a su disco un `notebook.json` de la nube ([text], ya validado) que en disco tiene que seguir siendo el de md5
/// [expectDiskMd5]. Sincrónica (nada se cuela en el medio): decide, aplica a la memoria y deja encolada la escritura del
/// archivo en `write`, que quien llama espera. [saveBusy]: hay un guardado pendiente en el cuaderno (el temporizador del
/// editor). Ver [applyRemoteNotebook] y `Storage.adoptNotebookJsonLive`.
({LiveApply result, Future<void>? write}) applyNotebookJsonNow(
  NotebookStore store,
  NotebookDoc doc,
  String text,
  String expectDiskMd5, {
  required Set<String> pinned,
  required bool editing,
  required bool saveBusy,
}) {
  const refused = (result: LiveApply.refused, write: null);
  if (saveBusy || doc.hasDirty || store.isSaving(doc.id) || store.hasUnsavedMeta(doc)) return refused;
  if (store.notebookJsonMd5Sync(doc.id) != expectDiskMd5) return refused;
  final nb = doc.nb;
  final Notebook remote;
  try {
    remote = Notebook(
      nb.id,
      nb.name,
      bg: nb.bg,
      image: nb.image,
      paper: nb.paper,
      spacing: nb.spacing,
      size: nb.size,
      canvas: nb.canvas,
      canvasW: nb.canvasW,
    )..loadSheetsJson(jsonDecode(text) as Map);
  } catch (e, st) {
    Log.w('live', 'el cuaderno de la nube no se pudo leer: se rechaza', e, st);
    return refused;
  }
  final r = applyRemoteNotebook(
    doc,
    remote,
    pinned: pinned,
    fileExists: (id) => store.sheetFile(nb.id, id).existsSync(),
    editing: () => editing,
  );
  if (r == LiveApply.refused) return refused;
  return (result: r, write: store.adoptNotebookJsonLive(doc, Uint8List.fromList(utf8.encode(text))));
}

/// Lo que el motor de sincronización le pide a un cuaderno abierto (ver [LiveNotebook]). Cada método devuelve false si ahora
/// no se puede aplicar sin riesgo (el motor lo deja para después: aparece el aviso de siempre). Mientras el documento no está
/// cargado o se está cambiando de sección (el documento se reemplaza) siempre dan false.
mixin LiveNotebookOps on State<NotebookScreen> implements LiveNotebook {
  /// El documento abierto, o null si no se puede tocar ahora (cargando, cambiando de sección, borrado o desmontado).
  NotebookDoc? get liveDoc;

  GlobalKey<PageEditorState> get editorKey;
  int get curSheet;
  ValueNotifier<int> get sheetNotifier;

  /// Hay algo sin guardar (cambios pendientes o un guardado programado).
  bool get hasPendingSave;

  /// Se aplicó algo de la nube: refresca miniaturas, índice, paneles y la pantalla.
  void afterLiveApply();

  @override
  String get id => widget.nb.id;

  @override
  Set<String> get sheetIds => {for (final m in widget.nb.allSheets) m.id};

  @override
  Future<bool> replaceSheet(String sheetId, Uint8List bytes, String expectDiskMd5) async {
    final d = liveDoc;
    if (d == null) return false;
    try {
      // el editor repinta solo: soltar y volver a cargar la hoja avisa por los oyentes del documento
      return await widget.store.replaceSheetLive(
        d,
        sheetId,
        bytes,
        expectDiskMd5,
        canUnload: (id) => mounted && !(editorKey.currentState?.pinnedSheets().contains(id) ?? false),
      );
    } catch (e, st) {
      Log.w('live', 'no se pudo reemplazar la hoja de la nube', e, st);
      return false;
    }
  }

  @override
  Future<bool> putNewSheetFile(String sheetId, Uint8List bytes) async {
    if (liveDoc == null) return false;
    try {
      return await widget.store.writeNewSheetLive(widget.nb, sheetId, bytes);
    } catch (e, st) {
      Log.w('live', 'no se pudo escribir la hoja nueva de la nube', e, st);
      return false;
    }
  }

  @override
  Future<bool> deleteSheetFile(String sheetId, String expectDiskMd5) async {
    if (liveDoc == null) return false;
    try {
      return await widget.store.deleteSheetLive(widget.nb, sheetId, expectDiskMd5);
    } catch (e, st) {
      Log.w('live', 'no se pudo borrar la hoja de la nube', e, st);
      return false;
    }
  }

  @override
  Future<bool> applyNotebookJson(String text, String expectDiskMd5) async {
    // Todo lo que decide y aplica pasa en el mismo turno, sin awaits en el medio: no se puede colar una edición.
    final d = liveDoc;
    if (d == null) return false;
    final ed = editorKey.currentState;
    final seen = d.sheets.isEmpty ? null : d.sheets[curSheet].id;
    final (:result, :write) = applyNotebookJsonNow(
      widget.store,
      d,
      text,
      expectDiskMd5,
      pinned: ed?.pinnedSheets() ?? const {},
      editing: ed?.busyEditing ?? false,
      saveBusy: hasPendingSave,
    );
    if (result == LiveApply.refused) return false;
    if (result == LiveApply.structure) {
      ed?.clearHistory(); // las acciones del historial guardan índices de hoja: ya no valen
      final k = seen == null ? -1 : d.indexOfSheet(seen);
      final to = k >= 0 ? k : curSheet.clamp(0, d.sheetCount - 1); // si se borró la que se veía: el mismo lugar
      sheetNotifier.value = to;
      ed?.liveStructureChanged();
      WidgetsBinding.instance.addPostFrameCallback((_) => editorKey.currentState?.scrollToSheet(to, animate: false));
    } else {
      ed?.refresh();
    }
    afterLiveApply();
    try {
      await write;
    } catch (_) {
      // ya está aplicado en memoria; el próximo guardado reescribe el archivo
    }
    return true;
  }
}
