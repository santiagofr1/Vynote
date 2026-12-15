import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:apuntes/core/domain/domain.dart';
import 'package:apuntes/data/storage.dart';
import 'package:apuntes/features/notebook/live_apply.dart';
import 'package:apuntes/sync/live_notebook.dart';
import 'package:apuntes/sync/sync_engine.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_remote_store.dart';

/// Sin isolates: Isolate.run no anda dentro del reloj falso de los tests de widgets.
const _opts = StorageOptions(isolates: false);

/// El editor de un cuaderno abierto, sin pantalla: hace lo mismo que NotebookScreen (Storage + NotebookDoc + las reglas de
/// `applyNotebookJsonNow`). [pinned] y [editing] simulan lo que el editor tiene en uso.
class _Live implements LiveNotebook {
  _Live(this.store, this.doc);
  final Storage store;
  final NotebookDoc doc;
  final pinned = <String>{};
  bool editing = false;
  int historyCleared = 0;

  @override
  String get id => doc.id;
  @override
  Set<String> get sheetIds => {for (final m in doc.nb.allSheets) m.id};
  @override
  Future<bool> replaceSheet(String sheetId, Uint8List bytes, String expectDiskMd5) =>
      store.replaceSheetLive(doc, sheetId, bytes, expectDiskMd5, canUnload: (i) => !pinned.contains(i));
  @override
  Future<bool> putNewSheetFile(String sheetId, Uint8List bytes) => store.writeNewSheetLive(doc.nb, sheetId, bytes);
  @override
  Future<bool> deleteSheetFile(String sheetId, String expectDiskMd5) =>
      store.deleteSheetLive(doc.nb, sheetId, expectDiskMd5);
  @override
  Future<bool> applyNotebookJson(String text, String expectDiskMd5) async {
    final (:result, :write) = applyNotebookJsonNow(
      store,
      doc,
      text,
      expectDiskMd5,
      pinned: pinned,
      editing: editing,
      saveBusy: false,
    );
    if (result == LiveApply.refused) return false;
    if (result == LiveApply.structure) historyCleared++;
    await write;
    return true;
  }
}

/// Dos "dispositivos" (A y B: dos Storage en carpetas temporales) contra el mismo remoto en memoria. En B el cuaderno está
/// abierto con un [_Live]; en A está cerrado.
void main() {

  final dirs = <Directory>[];
  tearDown(() async {
    await Storage.settleWrites();
    for (final d in dirs) {
      if (d.existsSync()) d.deleteSync(recursive: true);
    }
    dirs.clear();
  });

  Future<Storage> device() async {
    final d = await Directory.systemTemp.createTemp('apuntes_live');
    dirs.add(d);
    final s = Storage(root: d, options: _opts);
    await s.init();
    return s;
  }

  Future<SyncReport> sync(Storage s, FakeRemoteStore r, {_Live? open}) => SyncEngine(
    s,
    r,
    busy: () => {?open?.id},
    account: 'a@b.c',
    live: open == null ? null : (id) => id == open.id ? open : null,
  ).sync();

  Future<Notebook> create(Storage s, String name, {int n = 1, bool canvas = false}) async {
    final nb = Notebook.create(name, canvas: canvas);
    while (nb.sheets.length < n) {
      nb.sheets.add(nb.newSheet());
    }
    final d = NotebookDoc(nb);
    for (var k = 0; k < n; k++) {
      d.texts['t$k'] = TextBlock('t$k', 90, k * kSheetStep + 44, 800, '$name $k');
    }
    nb.touch();
    await s.saveNotebook(d);
    final idx = await s.indexFile.exists() ? await s.loadIndex() : NotesIndex();
    idx.notebooks.add(nb);
    await s.saveIndex(idx);
    return nb;
  }

  Future<Notebook> nbOf(Storage s, String id) async => (await s.loadIndex()).notebooks.firstWhere((n) => n.id == id);

  /// Cambia el texto t<k> de la hoja [k] de un cuaderno CERRADO y lo guarda.
  Future<void> edit(Storage s, String nbId, int k, String text) async {
    final nb = await nbOf(s, nbId);
    final d = await s.loadNotebook(nb);
    d.texts['t$k'] = TextBlock('t$k', 90, k * kSheetStep + 44, 800, text);
    d.markDirtyAt(k * kSheetStep + 44);
    nb.touch();
    await s.saveNotebook(d);
  }

  /// B abre el cuaderno (con [radius] hojas cargadas alrededor de la primera) y lo anota como abierto.
  Future<(NotebookDoc, _Live)> openOn(Storage s, String nbId, {int radius = 10}) async {
    final nb = await nbOf(s, nbId);
    final d = await s.openNotebook(nb, around: 0, radius: radius);
    return (d, _Live(s, d));
  }

  /// Dos dispositivos que ya tienen el cuaderno [name] de [n] hojas sincronizado.
  Future<({Storage a, Storage b, FakeRemoteStore r, Notebook nb})> pair(
    String name, {
    int n = 3,
    bool canvas = false,
  }) async {
    final a = await device(), b = await device(), r = FakeRemoteStore();
    final nb = await create(a, name, n: n, canvas: canvas);
    await sync(a, r);
    await sync(b, r);
    return (a: a, b: b, r: r, nb: nb);
  }

  Future<void> quiet(Storage a, Storage b, FakeRemoteStore r, _Live open) async {
    r.clearCounters();
    expect((await sync(a, r)).nothingToDo, isTrue);
    final rep = await sync(b, r, open: open);
    expect(rep.nothingToDo, isTrue, reason: rep.toString());
    expect(rep.remoteWaiting, isEmpty);
    expect((await sync(a, r)).nothingToDo, isTrue);
    expect(r.uploads, 0, reason: 'no hay ida y vuelta');
    expect(r.downloads, 0);
    expect(r.deletes, 0);
  }

  test('1. A cambia una hoja y B (abierto, hoja sin tocar) la ve en vivo, sin aviso y sin ida y vuelta', () async {
    final p = await pair('Fisica');
    final (d, live) = await openOn(p.b, p.nb.id);
    expect(d.texts['t1']!.text, 'Fisica 1');
    await edit(p.a, p.nb.id, 1, 'cambiado en A');
    await sync(p.a, p.r);

    final rep = await sync(p.b, p.r, open: live);
    expect(rep.errors, isEmpty);
    expect(rep.remoteWaiting, isEmpty);
    expect(rep.liveApplied, greaterThanOrEqualTo(1)); // la hoja y su notebook.json (cambió la revisión)
    expect(d.texts['t1']!.text, 'cambiado en A', reason: 'la hoja de B en memoria tiene el contenido nuevo');
    expect(d.texts['t0']!.text, 'Fisica 0');
    expect(d.hasDirty, isFalse);
    await quiet(p.a, p.b, p.r, live);
    // y guardar en B no escribe nada (no hay nada nuevo)
    var writes = 0;
    p.b.onSheetWrite = (_, _) => writes++;
    await p.b.saveNotebook(d);
    expect(writes, 0);
  });

  test('1b. una hoja que B no tiene cargada también se actualiza (y se carga nueva al verla)', () async {
    final p = await pair('Fisica', n: 6);
    final (d, live) = await openOn(p.b, p.nb.id, radius: 0); // solo la 0 cargada
    expect(d.isLoadedAt(4), isFalse);
    await edit(p.a, p.nb.id, 4, 'lejos');
    await sync(p.a, p.r);
    final rep = await sync(p.b, p.r, open: live);
    expect(rep.remoteWaiting, isEmpty);
    expect(rep.liveApplied, greaterThanOrEqualTo(1));
    await p.b.loadSheets(d, [d.sheets[4].id]);
    expect(d.texts['t4']!.text, 'lejos');
    await quiet(p.a, p.b, p.r, live);
  });

  test('2. hoja sucia o fijada en B: no se aplica, queda el aviso; al guardar y cerrar se resuelve con "(conflicto)" sin perder nada', () async {
    final p = await pair('Fisica');
    final (d, live) = await openOn(p.b, p.nb.id);
    // B escribió algo en la hoja 1 y todavía no se guardó
    d.texts['b1'] = TextBlock('b1', 90, kSheetStep + 200, 800, 'escrito en B');
    d.markDirtyAt(kSheetStep + 200);
    await edit(p.a, p.nb.id, 1, 'cambiado en A');
    await sync(p.a, p.r);

    var rep = await sync(p.b, p.r, open: live);
    expect(rep.remoteWaiting, {p.nb.id});
    expect(rep.liveApplied, 0);
    expect(d.texts['t1']!.text, 'Fisica 1', reason: 'no se tocó');
    expect(d.texts['b1']!.text, 'escrito en B');

    // B guarda (la misma hoja cambió en los dos lados) y sigue esperando
    await p.b.saveNotebook(d);
    rep = await sync(p.b, p.r, open: live);
    expect(rep.remoteWaiting, {p.nb.id});
    // B cierra el cuaderno: se resuelve como siempre
    rep = await sync(p.b, p.r);
    expect(rep.conflicts, 1);
    expect(rep.remoteWaiting, isEmpty);
    final nb = await nbOf(p.b, p.nb.id);
    expect(nb.sheets.any((m) => m.title.contains('(conflicto)')), isTrue);
    final all = [
      for (final m in nb.sheets)
        for (final t in await p.b.readSheetTexts(nb, m)) t.text,
    ];
    expect(all, containsAll(['escrito en B', 'cambiado en A', 'Fisica 1']));
  });

  test(
    '2b. hoja fijada por el editor (selección, foco...): no se aplica; cuando se suelta, la próxima pasada sí',
    () async {
      final p = await pair('Fisica');
      final (d, live) = await openOn(p.b, p.nb.id);
      live.pinned.add(d.sheets[1].id);
      await edit(p.a, p.nb.id, 1, 'cambiado en A');
      await sync(p.a, p.r);
      var rep = await sync(p.b, p.r, open: live);
      expect(rep.remoteWaiting, {p.nb.id});
      expect(d.texts['t1']!.text, 'Fisica 1');
      live.pinned.clear();
      rep = await sync(p.b, p.r, open: live);
      expect(rep.remoteWaiting, isEmpty);
      expect(d.texts['t1']!.text, 'cambiado en A');
      await quiet(p.a, p.b, p.r, live);
    },
  );

  test(
    '3. A agrega 2 hojas en el medio, borra 1 y reordena: la estructura de B queda igual y las coordenadas siguen bien',
    () async {
      final p = await pair('Fisica', n: 4);
      final (d, live) = await openOn(p.b, p.nb.id, radius: 1); // B solo tiene cargadas las hojas 0 y 1
      final oldIds = [for (final m in d.sheets) m.id];

      // A: cuaderno cerrado, lo edita entero
      final nbA = await nbOf(p.a, p.nb.id);
      final dA = await p.a.loadNotebook(nbA);
      dA.insertSheet(1, content: SheetContent(texts: [TextBlock('n1', 90, 44, 800, 'nueva 1')]));
      dA.insertSheet(3, content: SheetContent(texts: [TextBlock('n2', 90, 44, 800, 'nueva 2')]));
      dA.deleteSheet(dA.indexOfSheet(oldIds[2]));
      dA.moveSheet(0, dA.sheetCount - 1);
      nbA.touch();
      await p.a.saveNotebook(dA);
      await sync(p.a, p.r);
      final order = [for (final m in dA.sheets) m.id];

      final rep = await sync(p.b, p.r, open: live);
      expect(rep.errors, isEmpty);
      expect(rep.remoteWaiting, isEmpty, reason: rep.toString());
      expect([for (final m in d.sheets) m.id], order, reason: 'misma estructura que A');
      expect(live.historyCleared, 1, reason: 'cambió la estructura: se vacía el historial');
      expect(d.hasDirty, isFalse);
      expect(p.b.sheetFile(p.nb.id, oldIds[2]).existsSync(), isFalse, reason: 'el archivo de la borrada se fue');
      // las hojas nuevas todavía no están cargadas; al cargarlas traen su contenido
      final newIds = order.where((id) => !oldIds.contains(id)).toList();
      expect(newIds, hasLength(2));
      for (final id in newIds) {
        expect(d.isLoaded(id), isFalse);
      }
      await p.b.loadSheets(d, order);
      for (final t in dA.texts.values) {
        expect(d.texts[t.id]!.text, t.text);
        expect(d.texts[t.id]!.y, t.y, reason: '${t.text}: mismo lugar de la tira');
        expect(d.sheetIdOfElementId(t.id), dA.sheetIdOfElementId(t.id), reason: '${t.text} cae en la misma hoja');
      }
      expect(d.texts.length, dA.texts.length);
      await quiet(p.a, p.b, p.r, live);
      // guardar en B no cambia nada de lo que bajó
      var writes = 0;
      p.b.onSheetWrite = (_, _) => writes++;
      await p.b.saveNotebook(d);
      expect(writes, 0);
      // y todo sigue convergiendo
      await sync(p.b, p.r);
      expect((await sync(p.a, p.r)).nothingToDo, isTrue);
    },
  );

  test(
    '4. A borra la hoja que B tiene seleccionada: no se aplica, queda el aviso; con la hoja libre se aplica',
    () async {
      final p = await pair('Fisica', n: 3);
      final (d, live) = await openOn(p.b, p.nb.id);
      final victim = d.sheets[1].id;
      live.pinned.add(victim);
      final nbA = await nbOf(p.a, p.nb.id);
      final dA = await p.a.loadNotebook(nbA);
      dA.deleteSheet(1);
      nbA.touch();
      await p.a.saveNotebook(dA);
      await sync(p.a, p.r);

      var rep = await sync(p.b, p.r, open: live);
      expect(rep.remoteWaiting, {p.nb.id});
      expect(d.sheetCount, 3, reason: 'nada cambió en B');
      expect(p.b.sheetFile(p.nb.id, victim).existsSync(), isTrue);
      expect(d.texts['t1']!.text, 'Fisica 1');

      live.pinned.clear();
      rep = await sync(p.b, p.r, open: live);
      expect(rep.remoteWaiting, isEmpty, reason: rep.toString());
      expect(d.sheetCount, 2);
      expect(d.texts.containsKey('t1'), isFalse);
      expect(d.texts['t2']!.y, kSheetStep + 44);
      expect(p.b.sheetFile(p.nb.id, victim).existsSync(), isFalse);
      await quiet(p.a, p.b, p.r, live);
    },
  );

  test('5. A cambia el fondo y el título de una hoja: B lo ve sin vaciar su historial', () async {
    final p = await pair('Fisica');
    final (d, live) = await openOn(p.b, p.nb.id);
    final nbA = await nbOf(p.a, p.nb.id);
    final dA = await p.a.loadNotebook(nbA);
    dA.sheets[1]
      ..title = 'Cinemática'
      ..bg = 'grid'
      ..bookmark = true;
    dA.markDirtySheet(1);
    nbA.touch();
    await p.a.saveNotebook(dA);
    await sync(p.a, p.r);
    final rep = await sync(p.b, p.r, open: live);
    expect(rep.remoteWaiting, isEmpty);
    expect(rep.liveApplied, greaterThan(0));
    expect(d.sheets[1].title, 'Cinemática');
    expect(d.sheets[1].bg, 'grid');
    expect(d.sheets[1].bookmark, isTrue);
    expect(live.historyCleared, 0, reason: 'solo cambiaron datos: el historial de deshacer sigue');
    await quiet(p.a, p.b, p.r, live);
  });

  test('6. notebook.json cambiado en los dos lados: la fusión se aplica en vivo en B y se sube; A la recibe', () async {
    final p = await pair('Fisica', n: 2);
    final (d, live) = await openOn(p.b, p.nb.id);
    // A agrega una hoja con contenido
    final nbA = await nbOf(p.a, p.nb.id);
    final dA = await p.a.loadNotebook(nbA);
    dA.insertSheet(2, content: SheetContent(texts: [TextBlock('na', 90, 44, 800, 'hoja nueva de A')]));
    nbA.touch();
    await p.a.saveNotebook(dA);
    await sync(p.a, p.r);
    // B cambia el título de la hoja 0 y guarda
    d.sheets[0].title = 'titulo de B';
    d.markDirtySheet(0);
    await p.b.saveNotebook(d);

    final rep = await sync(p.b, p.r, open: live);
    expect(rep.errors, isEmpty);
    expect(rep.remoteWaiting, isEmpty, reason: rep.toString());
    expect(d.sheetCount, 3);
    expect(d.sheets[0].title, 'titulo de B');
    expect(d.sheets[2].id, dA.sheets[2].id);
    await p.b.loadSheets(d, [d.sheets[2].id]);
    expect(d.texts['na']!.text, 'hoja nueva de A');
    expect(d.hasDirty, isFalse);
    expect(rep.uploaded, greaterThan(0), reason: 'la fusión se subió');
    // A la recibe
    await sync(p.a, p.r);
    final nbA2 = await nbOf(p.a, p.nb.id);
    expect(nbA2.sheets[0].title, 'titulo de B');
    expect(nbA2.sheets, hasLength(3));
    await quiet(p.a, p.b, p.r, live);
  });

  test('7. carrera: B dibuja en la hoja justo mientras se reemplaza (suelta): el trazo no se pierde', () async {
    final p = await pair('Fisica');
    final (d, _) = await openOn(p.b, p.nb.id);
    final id = d.sheets[1].id;
    await edit(p.a, p.nb.id, 1, 'cambiado en A');
    await sync(p.a, p.r);
    final bytes = Uint8List.fromList(p.r.bytesOf('notebooks/${p.nb.id}/sheets/$id.sheet')!);
    final expectMd5 = await p.b.sheetFileMd5(p.nb.id, id);

    final fut = p.b.replaceSheetLive(d, id, bytes, expectMd5!);
    var sawUnloaded = false;
    for (var i = 0; i < 200 && !sawUnloaded; i++) {
      if (!d.isLoaded(id)) {
        sawUnloaded = true;
        // el usuario dibuja en la hoja mientras está suelta
        d.strokes['carrera'] = Stroke('carrera', 'pen', '#000000', 2, [
          100,
          kSheetStep + 300,
          .5,
          200,
          kSheetStep + 320,
          .5,
        ]);
      } else {
        await Future<void>.delayed(Duration.zero);
      }
    }
    expect(sawUnloaded, isTrue, reason: 'la hoja estuvo suelta un momento');
    expect(await fut, isTrue);
    expect(d.isLoaded(id), isTrue);
    expect(d.texts['t1']!.text, 'cambiado en A');
    expect(d.strokes.containsKey('carrera'), isTrue, reason: 'el trazo no se perdió');
    expect(d.isSheetDirty(id), isTrue, reason: 'la hoja quedó sucia: se guarda');
    await p.b.saveNotebook(d);
    final nb = await nbOf(p.b, p.nb.id);
    final onDisk = await p.b.readSheetContent(nb, nb.sheets[1]);
    expect(onDisk.strokes.map((s) => s.id), contains('carrera'));
    expect(onDisk.texts.map((t) => t.text), contains('cambiado en A'));
  });

  test('8. lienzo infinito: un cambio de contenido se aplica en vivo', () async {
    final p = await pair('Lienzo', n: 1, canvas: true);
    final (d, live) = await openOn(p.b, p.nb.id);
    expect(d.nb.canvas, isTrue);
    await edit(p.a, p.nb.id, 0, 'cambiado en A');
    await sync(p.a, p.r);
    final rep = await sync(p.b, p.r, open: live);
    expect(rep.remoteWaiting, isEmpty);
    expect(rep.liveApplied, greaterThanOrEqualTo(1));
    expect(d.texts['t0']!.text, 'cambiado en A');
    // un cambio de datos (fondo) también
    final nbA = await nbOf(p.a, p.nb.id);
    final dA = await p.a.loadNotebook(nbA);
    dA.sheets[0].title = 'titulo';
    nbA.touch();
    await p.a.saveNotebook(dA);
    await sync(p.a, p.r);
    final rep2 = await sync(p.b, p.r, open: live);
    expect(rep2.remoteWaiting, isEmpty);
    expect(d.sheets[0].title, 'titulo');
    await quiet(p.a, p.b, p.r, live);
  });

  test('un notebook.json con cambios sin guardar en B no se aplica (queda el aviso)', () async {
    final p = await pair('Fisica', n: 2);
    final (d, live) = await openOn(p.b, p.nb.id);
    d.sheets[0].title = 'sin guardar'; // cambio de datos en memoria que todavía no está en disco
    final nbA = await nbOf(p.a, p.nb.id);
    final dA = await p.a.loadNotebook(nbA);
    dA.sheets[1].title = 'de A';
    nbA.touch();
    await p.a.saveNotebook(dA);
    await sync(p.a, p.r);
    final rep = await sync(p.b, p.r, open: live);
    expect(rep.remoteWaiting, {p.nb.id});
    expect(d.sheets[0].title, 'sin guardar');
    expect(d.sheets[1].title, isNot('de A'));
  });

  test('algo seleccionado o en edición: no se mueven hojas de lugar (aviso)', () async {
    final p = await pair('Fisica', n: 3);
    final (d, live) = await openOn(p.b, p.nb.id);
    live.editing = true;
    final nbA = await nbOf(p.a, p.nb.id);
    final dA = await p.a.loadNotebook(nbA);
    dA.moveSheet(0, 2);
    nbA.touch();
    await p.a.saveNotebook(dA);
    await sync(p.a, p.r);
    var rep = await sync(p.b, p.r, open: live);
    expect(rep.remoteWaiting, {p.nb.id});
    expect(d.sheets.first.id, isNot(dA.sheets.first.id));
    live.editing = false;
    rep = await sync(p.b, p.r, open: live);
    expect(rep.remoteWaiting, isEmpty);
    expect([for (final m in d.sheets) m.id], [for (final m in dA.sheets) m.id]);
  });

  test('sin LiveNotebook (tarea de fondo) un cuaderno abierto sigue solo subiendo', () async {
    final p = await pair('Fisica');
    final (d, live) = await openOn(p.b, p.nb.id);
    await edit(p.a, p.nb.id, 1, 'cambiado en A');
    await sync(p.a, p.r);
    final rep = await SyncEngine(p.b, p.r, busy: () => {live.id}, account: 'a@b.c').sync();
    expect(rep.remoteWaiting, {p.nb.id});
    expect(rep.liveApplied, 0);
    expect(d.texts['t1']!.text, 'Fisica 1');
    expect(jsonDecode(await p.b.syncFile('notebooks/${p.nb.id}/notebook.json').readAsString()), isA<Map>());
  });
}
