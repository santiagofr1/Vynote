import 'dart:io';

import 'package:apuntes/core/domain/domain.dart';
import 'package:apuntes/data/storage.dart';
import 'package:apuntes/data/sync_paths.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory root;
  late Storage store;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('apuntes_trash');
    store = Storage(root: root, options: const StorageOptions(isolates: false));
    await store.init();
  });
  tearDown(() async {
    await Storage.settleWrites();
    await root.delete(recursive: true);
  });

  /// Cuaderno de 2 hojas con un texto en cada una, dentro de la carpeta [folder] si se pasa; ya en el índice.
  Future<(NotesIndex, Notebook)> make({Folder? folder}) async {
    final nb = Notebook.create('Reciclable');
    nb.sheets.add(nb.newSheet());
    nb.folder = folder?.id;
    nb.updated = 1234567;
    final d = NotebookDoc(nb);
    for (var k = 0; k < 2; k++) {
      d.texts['t$k'] = TextBlock('t$k', 90, k * kSheetStep + 44, 800, 'hoja $k');
    }
    await store.saveNotebook(d);
    final idx = NotesIndex(notebooks: [nb], folders: [?folder]);
    await store.saveIndex(idx);
    return (idx, nb);
  }

  File trashJson(String id) => File('${root.path}/trash/$id/trash.json');

  test('trashNotebook: sale del índice y de notebooks/, y queda en la papelera', () async {
    final f = Folder.create('Facultad');
    final (idx, nb) = await make(folder: f);
    await store.trashNotebook(idx, nb);
    expect(idx.notebooks, isEmpty);
    expect((await store.loadIndex()).notebooks, isEmpty);
    expect(store.nbDir(nb.id).existsSync(), isFalse);
    expect(trashJson(nb.id).existsSync(), isTrue);
    final list = await store.listTrash();
    expect(list, hasLength(1));
    expect(list.single.name, 'Reciclable');
    expect(list.single.entry['folder'], f.id);
    expect(list.single.sheets, 2);
  });

  test('la papelera no es una ruta sincronizada', () {
    expect(isSyncPath('trash/n1/trash.json'), isFalse);
    expect(isSyncPath('trash/n1/notebook/notebook.json'), isFalse);
  });

  test('restoreFromTrash: vuelve igual, en su carpeta, y la papelera queda vacía', () async {
    final f = Folder.create('Facultad');
    final (idx, nb) = await make(folder: f);
    await store.trashNotebook(idx, nb);
    final back = await store.restoreFromTrash(idx, nb.id);
    expect(back, isNotNull);
    expect(back!.id, nb.id);
    expect(back.name, 'Reciclable');
    expect(back.updated, 1234567);
    expect(back.folder, f.id);
    expect(back.totalSheets, 2);
    final re = await store.loadIndex();
    expect(re.notebooks.single.id, nb.id);
    expect(re.notebooks.single.updated, 1234567);
    final doc = await store.openNotebook(re.notebooks.single);
    expect(doc.texts.values.map((t) => t.text).toSet(), {'hoja 0', 'hoja 1'});
    expect(await store.listTrash(), isEmpty);
    expect(Directory('${root.path}/trash/${nb.id}').existsSync(), isFalse);
  });

  test('restore con la carpeta borrada: va a Inicio', () async {
    final f = Folder.create('Facultad');
    final (idx, nb) = await make(folder: f);
    await store.trashNotebook(idx, nb);
    idx.folders.clear();
    final back = await store.restoreFromTrash(idx, nb.id);
    expect(back!.folder, isNull);
  });

  test('restore cuando el índice ya tiene ese id: devuelve null y borra la entrada', () async {
    final (idx, nb) = await make();
    await store.trashNotebook(idx, nb);
    idx.notebooks.add(Notebook(nb.id, 'Otro'));
    expect(await store.restoreFromTrash(idx, nb.id), isNull);
    expect(idx.notebooks.single.name, 'Otro');
    expect(await store.listTrash(), isEmpty);
  });

  test('purgeTrash: no borra a los 14 días y sí a los 16', () async {
    final (idx, nb) = await make();
    await store.trashNotebook(idx, nb);
    final at = DateTime.fromMillisecondsSinceEpoch((await store.listTrash()).single.deletedAt);
    expect(await store.purgeTrash(now: at.add(const Duration(days: 14))), 0);
    expect(await store.listTrash(), hasLength(1));
    expect(await store.purgeTrash(now: at.add(const Duration(days: 16))), 1);
    expect(await store.listTrash(), isEmpty);
  });

  test('deleteFromTrash y emptyTrash', () async {
    final (idx, a) = await make();
    final b = Notebook.create('Otro');
    idx.notebooks.add(b);
    await store.saveNotebook(NotebookDoc(b));
    await store.saveIndex(idx);
    await store.trashNotebook(idx, a);
    await store.trashNotebook(idx, b);
    expect(await store.listTrash(), hasLength(2));
    await store.deleteFromTrash(a.id);
    expect((await store.listTrash()).single.id, b.id);
    await store.emptyTrash();
    expect(await store.listTrash(), isEmpty);
  });

  test('daysLeft: 15 recién borrado, 1 a los 14,5 días', () {
    final t = DateTime(2026, 1, 1);
    final e = TrashEntry(id: 'n1', name: 'x', deletedAt: t.millisecondsSinceEpoch, sheets: 1, entry: {});
    expect(e.daysLeft(t), 15);
    expect(e.daysLeft(t.add(const Duration(days: 14, hours: 12))), 1);
    expect(e.expired(t.add(const Duration(days: 14))), isFalse);
    expect(e.expired(t.add(const Duration(days: 15))), isTrue);
  });
}
