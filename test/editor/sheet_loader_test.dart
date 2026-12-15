import 'dart:async';
import 'dart:io';

import 'package:apuntes/core/domain/domain.dart';
import 'package:apuntes/core/domain/ports.dart';
import 'package:apuntes/features/editor/page_editor/sheet_loader.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

/// Un [SheetStore] en memoria que anota qué hojas se pidió cargar y soltar.
class _FakeStore implements SheetStore {
  final loaded = <String>[];
  final unloaded = <String>[];

  /// Si no es null, [loadSheets] espera a este completer antes de cargar.
  Completer<void>? gate;

  @override
  File media(String name) => File(name);

  @override
  Future<String> addMedia(List<int> bytes, String ext) async => 'm.$ext';

  @override
  Future<List<String>> loadSheets(NotebookDoc doc, Iterable<String> ids, {Set<String>? meshFirst}) async {
    final g = gate;
    if (g != null) await g.future;
    final done = <String>[];
    for (final id in ids.toSet()) {
      if (doc.isLoaded(id) || doc.indexOfSheet(id) < 0) continue;
      if (doc.attachSheet(id, SheetContent())) done.add(id);
    }
    loaded.addAll(done);
    return done;
  }

  @override
  Future<({List<String> unloaded, List<String> healed})> unloadSheets(
    NotebookDoc doc,
    Iterable<String> ids, {
    bool Function(String id)? canUnload,
  }) async {
    final out = <String>[];
    for (final id in ids) {
      if (canUnload != null && !canUnload(id)) continue;
      if (doc.detachSheet(id)) out.add(id);
    }
    unloaded.addAll(out);
    return (unloaded: out, healed: <String>[]);
  }

  @override
  Future<SheetContent> readSheetContent(Notebook nb, SheetMeta m) async => SheetContent();
}

NotebookDoc _lazyDoc(int n) {
  final full = NotebookDoc(Notebook.create('t'));
  while (full.sheetCount < n) {
    full.addSheet();
  }
  return NotebookDoc.lazy(full.nb);
}

void main() {
  late NotebookDoc doc;
  late _FakeStore store;
  late ({int first, int last}) range;
  late Set<String> pinned;

  SheetLoader make() => SheetLoader(
    store: () => store,
    doc: () => doc,
    range: () => range,
    pinned: () => pinned,
    trimHistory: (_) {},
    onHealed: () {},
    active: () => true,
    postFrame: (f) => f(),
  );

  setUp(() {
    doc = _lazyDoc(20);
    store = _FakeStore();
    range = (first: 5, last: 6);
    pinned = {};
  });

  test('request carga el rango y el margen de cada lado, y nada más', () {
    fakeAsync((async) {
      final loader = make()..request();
      async.flushMicrotasks();
      final want = {for (var k = 5 - kLoadMargin; k <= 6 + kLoadMargin; k++) doc.sheets[k].id};
      expect(store.loaded.toSet(), want);
      expect(doc.loadedSheets.toSet(), want);
      loader.dispose();
    });
  });

  test('al mover el rango, scheduleUnload suelta las hojas a más de kKeepMargin', () {
    fakeAsync((async) {
      final loader = make()..request();
      async.flushMicrotasks();
      range = (first: 15, last: 16);
      loader.scheduleUnload();
      async.elapse(const Duration(milliseconds: 1300));
      final far = [
        for (var k = 0; k < 20; k++)
          if (k < 15 - kKeepMargin || k > 16 + kKeepMargin) doc.sheets[k].id,
      ];
      expect(store.unloaded, isNotEmpty);
      expect(store.unloaded.toSet(), far.where((id) => store.loaded.contains(id)).toSet());
      expect(store.unloaded.every(far.contains), isTrue);
      loader.dispose();
    });
  });

  test('antes de que venza el timer no se suelta nada', () {
    fakeAsync((async) {
      final loader = make()..request();
      async.flushMicrotasks();
      range = (first: 15, last: 16);
      loader.scheduleUnload();
      async.elapse(const Duration(milliseconds: 1000));
      expect(store.unloaded, isEmpty);
      loader.dispose();
    });
  });

  test('una hoja fijada no se suelta', () {
    fakeAsync((async) {
      final loader = make()..request();
      async.flushMicrotasks();
      final keep = doc.sheets[4].id;
      pinned = {keep};
      range = (first: 15, last: 16);
      loader.scheduleUnload();
      async.elapse(const Duration(milliseconds: 1300));
      expect(store.unloaded, isNotEmpty);
      expect(store.unloaded, isNot(contains(keep)));
      expect(doc.isLoaded(keep), isTrue);
      loader.dispose();
    });
  });

  test('whenLoaded corre then recién después de que el store cargó la hoja', () {
    fakeAsync((async) {
      final loader = make();
      store.gate = Completer<void>();
      final id = doc.sheets[10].id;
      var ran = false;
      loader.whenLoaded([id], () => ran = true);
      async.flushMicrotasks();
      expect(ran, isFalse);
      store.gate!.complete();
      async.flushMicrotasks();
      expect(ran, isTrue);
      expect(doc.isLoaded(id), isTrue);
      loader.dispose();
    });
  });

  test('whenLoaded con la hoja ya cargada corre then enseguida', () {
    fakeAsync((async) {
      final loader = make();
      final id = doc.sheets[2].id;
      doc.attachSheet(id, SheetContent());
      var ran = false;
      loader.whenLoaded([id], () => ran = true);
      expect(ran, isTrue);
      loader.dispose();
    });
  });
}
