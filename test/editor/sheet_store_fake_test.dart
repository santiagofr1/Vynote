import 'dart:io';

import 'package:apuntes/core/domain/domain.dart';
import 'package:apuntes/core/domain/ports.dart';
import 'package:apuntes/features/editor/page_editor/page_editor.dart';
import 'package:apuntes/l10n/l10n.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Un [SheetStore] que guarda todo en memoria: prueba que el editor ya no depende de `Storage`.
class _MemorySheetStore implements SheetStore {
  _MemorySheetStore(this.dir);
  final Directory dir;
  final sheets = <String, SheetContent>{};
  final loaded = <String>[];

  @override
  File media(String name) => File('${dir.path}/$name');

  @override
  Future<String> addMedia(List<int> bytes, String ext) async {
    final name = 'm${dir.listSync().length}.$ext';
    await media(name).writeAsBytes(bytes);
    return name;
  }

  @override
  Future<List<String>> loadSheets(NotebookDoc doc, Iterable<String> ids, {Set<String>? meshFirst}) async {
    final done = <String>[];
    for (final id in ids.toSet()) {
      if (doc.isLoaded(id) || doc.indexOfSheet(id) < 0) continue;
      if (doc.attachSheet(id, sheets[id] ?? SheetContent())) done.add(id);
    }
    loaded.addAll(done);
    return done;
  }

  @override
  Future<({List<String> unloaded, List<String> healed})> unloadSheets(
    NotebookDoc doc,
    Iterable<String> ids, {
    bool Function(String id)? canUnload,
  }) async => (unloaded: <String>[], healed: <String>[]);

  @override
  Future<SheetContent> readSheetContent(Notebook nb, SheetMeta m) async => sheets[m.id] ?? SheetContent();
}

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('apuntes_fake_store'));
  tearDown(() => tmp.deleteSync(recursive: true));

  testWidgets('el editor arranca y carga las hojas visibles con un SheetStore en memoria', (t) async {
    final full = NotebookDoc(Notebook.create('T'));
    while (full.sheetCount < 3) {
      full.addSheet();
    }
    final doc = NotebookDoc.lazy(full.nb);
    final store = _MemorySheetStore(tmp);
    t.view.physicalSize = const Size(1600, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: L.supportedLocales,
        locale: const Locale('es'),
        home: Scaffold(
          body: PageEditor(doc: doc, tools: ToolState(), store: store, onChanged: () {}, onPrefsChanged: () {}),
        ),
      ),
    );
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(milliseconds: 300));
    expect(doc.isLoadedAt(0), isTrue);
    expect(store.loaded, contains(doc.sheets[0].id));
    expect(t.takeException(), isNull);
  });
}
