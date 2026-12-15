// Test OPCIONAL de la sincronización contra el Google Drive REAL (el resto de los tests usa FakeRemoteStore).
//
//   DRIVE=1 tool/run_tests.sh
//   (o a mano: flutter test integration_test/drive_real_test.dart -d <tablet> --dart-define-from-file=assets/config/google_oauth.json)
//
// Corre como build debug (app de test io.github.santiagofr1.vynote.test): ahí DriveRemoteStore.kDefaultRoot es
// 'Vynote Test', así que NUNCA toca la carpeta real 'Vynote'. Igual, lo primero que se verifica es eso.
// Si todavía no hay sesión de Google guardada, abre el navegador: elegí la cuenta, aceptá y volvé a la app a mano.
//
// ignore_for_file: avoid_print

import 'dart:convert';
import 'dart:io';

import 'package:apuntes/core/domain/domain.dart';
import 'package:apuntes/data/storage.dart';
import 'package:apuntes/data/sync_paths.dart';
import 'package:apuntes/sync/background_sync.dart';
import 'package:apuntes/sync/drive_remote_store.dart';
import 'package:apuntes/sync/google_auth.dart';
import 'package:apuntes/sync/remote_store.dart';
import 'package:apuntes/sync/sync_engine.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

const _kTestRoot = 'Vynote Test';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('sincronización contra Google Drive real (carpeta "Vynote Test")', (t) async {
    // 0) Seguro: solo con la carpeta de pruebas, y con las credenciales de Google compiladas.
    expect(
      DriveRemoteStore.kDefaultRoot,
      _kTestRoot,
      reason: 'este test solo corre en debug (carpeta "$_kTestRoot"); no toco la carpeta real',
    );
    final backend = GoogleBackend();
    expect(
      backend.configured,
      isTrue,
      reason: 'faltan las credenciales de Google (${backend.missingConfig}): --dart-define-from-file=assets/config/google_oauth.json',
    );

    final dirs = <Directory>[];
    Future<Storage> newDevice() async {
      final d = await Directory.systemTemp.createTemp('apuntes_drive_real');
      dirs.add(d);
      final s = Storage(root: d);
      await s.init();
      return s;
    }

    addTearDown(() async {
      for (final d in dirs) {
        if (await d.exists()) await d.delete(recursive: true);
      }
    });

    // Recién instalada, Android tarda unos segundos en darle red a la app de test (hasta 'localhost' falla).
    for (var i = 0; i < 30; i++) {
      try {
        await InternetAddress.lookup('localhost');
        break;
      } on SocketException {
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    }

    // 1) Sesión guardada, o login en el navegador.
    var session = await backend.restore();
    if (session == null) {
      print('>>> Elegí la cuenta en el navegador y volvé a la app (a mano) para seguir con el test.');
      session = await backend.signIn();
    }
    print('Cuenta de Google: ${session.account}');
    final account = session.account;

    /// Un cliente nuevo, sin nada en memoria: como si fuera otro dispositivo.
    Future<RemoteStore> freshStore() async {
      final s = await backend.restore();
      expect(s, isNotNull, reason: 'la sesión guardada tiene que servir');
      final store = s!.store;
      expect(store, isA<DriveRemoteStore>());
      expect((store as DriveRemoteStore).rootName, _kTestRoot);
      return store;
    }

    /// Lo que hay en Drive ahora, con unos reintentos por si el listado tarda en reflejar lo último subido.
    Future<Map<String, RemoteFile>> listRemote(bool Function(Map<String, RemoteFile>) ok, {String? why}) async {
      Map<String, RemoteFile> got = {};
      for (var i = 0; i < 10; i++) {
        final ch = await (await freshStore()).changes(null);
        expect(ch.full, isTrue);
        got = {for (final f in ch.files) f.path: f};
        if (ok(got)) return got;
        await Future<void>.delayed(const Duration(seconds: 3));
      }
      fail('Drive no llegó al estado esperado${why == null ? '' : ' ($why)'}; hay: ${got.keys.toList()}');
    }

    Future<void> purgeAll() async {
      final store = await freshStore();
      final ch = await store.changes(null);
      for (final f in ch.files) {
        await purgeOrDelete(store, f.path);
      }
    }

    // 2) Carpeta remota limpia. Limitación: se borran los archivos (definitivamente); las carpetas vacías quedan.
    await purgeAll();
    await listRemote((m) => m.isEmpty, why: 'carpeta de pruebas vacía');
    // Al final también se deja vacía (aunque el test falle).
    addTearDown(() async {
      try {
        await purgeAll();
      } catch (e) {
        print('Aviso: no se pudo limpiar "$_kTestRoot" al final: $e');
      }
    });

    // 3) Dispositivo A: un cuaderno con una hoja y un trazo.
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final name = 'Prueba Drive $stamp';
    final a = await newDevice();
    final nb = Notebook.create(name);
    final doc = NotebookDoc(nb);
    doc.strokes['s0'] = Stroke('s0', 'pen', '#22211e', 2, [10, 10, 1, 60, 40, 1, 120, 50, 1]);
    nb.touch();
    await a.saveNotebook(doc);
    await a.saveIndex(NotesIndex(notebooks: [nb]));
    final engineA = SyncEngine(a, (await backend.restore())!.store, account: account);
    var rep = await engineA.sync();
    expect(rep.errors, isEmpty, reason: rep.errors.join('\n'));
    expect(rep.uploaded, greaterThan(0));

    // 4) Un store nuevo (otro dispositivo) ve en Drive el índice y el cuaderno, con los mismos bytes.
    final nbJson = notebookJsonPath(nb.id);
    final sheetJson = sheetPath(nb.id, nb.sheets.first.id);
    final remote1 = await listRemote(
      (m) => m.containsKey('index.json') && m.containsKey(nbJson) && m.containsKey(sheetJson),
      why: 'índice, notebook.json y hoja',
    );
    final check = await freshStore();
    final remoteNb = await check.download(nbJson);
    final localNb = await a.syncFile(nbJson).readAsBytes();
    expect(remoteNb, localNb, reason: 'los bytes de notebook.json en Drive son los locales');
    expect(remote1[nbJson]!.md5, md5.convert(localNb).toString());
    final nbText = utf8.decode(remoteNb);
    // el id no va dentro de notebook.json: es el nombre de su carpeta (ya se comprobó con la ruta)
    expect(nbText, contains(name));
    expect(utf8.decode(await check.download('index.json')), contains(name));
    final localSheet = await a.syncFile(sheetJson).readAsBytes();
    expect(await check.download(sheetJson), localSheet, reason: 'la hoja con el trazo también coincide');

    // 5) Dispositivo B baja el cuaderno.
    final b = await newDevice();
    final engineB = SyncEngine(b, (await backend.restore())!.store, account: account);
    rep = await engineB.sync();
    expect(rep.errors, isEmpty, reason: rep.errors.join('\n'));
    var idxB = await b.loadIndex();
    expect(idxB.notebooks.map((n) => n.name), contains(name));
    final nbB = idxB.notebooks.firstWhere((n) => n.id == nb.id);
    expect((await b.loadNotebook(nbB)).strokes.length, 1, reason: 'B bajó el trazo');

    // 6) B renombra y sincroniza; A sincroniza y ve el cambio.
    final renamed = '$name (renombrado)';
    final docB = await b.loadNotebook(nbB);
    nbB.name = renamed;
    nbB.touch();
    await b.saveNotebook(docB);
    await b.saveIndex(idxB);
    rep = await engineB.sync();
    expect(rep.errors, isEmpty, reason: rep.errors.join('\n'));
    final afterRename = await (await freshStore()).download(nbJson);
    expect(utf8.decode(afterRename), contains(renamed));
    rep = await engineA.sync();
    expect(rep.errors, isEmpty, reason: rep.errors.join('\n'));
    expect((await a.loadIndex()).notebooks.map((n) => n.name), contains(renamed), reason: 'A ve el nombre nuevo');

    // 7) A borra el cuaderno: desaparece de Drive y B también lo pierde.
    final idxA = await a.loadIndex();
    await a.deleteNotebook(idxA, idxA.notebooks.firstWhere((n) => n.id == nb.id));
    rep = await engineA.sync();
    expect(rep.errors, isEmpty, reason: rep.errors.join('\n'));
    final remote2 = await listRemote(
      (m) => !m.keys.any((p) => p.startsWith('notebooks/${nb.id}/')),
      why: 'sin archivos del cuaderno borrado',
    );
    expect(remote2.keys.where((p) => p.contains(nb.id)), isEmpty);
    final indexAfterDelete = remote2.containsKey('index.json')
        ? utf8.decode(await (await freshStore()).download('index.json'))
        : '';
    expect(indexAfterDelete, isNot(contains(nb.id)), reason: 'el índice de Drive ya no lo tiene');
    rep = await engineB.sync();
    expect(rep.errors, isEmpty, reason: rep.errors.join('\n'));
    idxB = await b.loadIndex();
    expect(idxB.notebooks.any((n) => n.id == nb.id), isFalse, reason: 'B también lo perdió');

    // 8) Segundo plano: el refresh token guardado sirve sin pantalla, y una pasada de fondo sube un cambio.
    final bgSession = await backend.restoreInBackground();
    expect(bgSession, isNotNull, reason: 'restoreInBackground devuelve sesión sin interacción');
    expect((await bgSession!.store.changes(null)).full, isTrue);
    final c = await newDevice();
    final bgNb = Notebook.create('Fondo $stamp');
    final bgDoc = NotebookDoc(bgNb);
    bgDoc.strokes['s0'] = Stroke('s0', 'pen', '#22211e', 2, [5, 5, 1, 50, 50, 1]);
    bgNb.touch();
    await c.saveNotebook(bgDoc);
    await c.saveIndex(NotesIndex(notebooks: [bgNb]));
    final res = await runBackgroundPass(c, backend);
    expect(res.outcome, BackgroundOutcome.synced, reason: 'resultado: ${res.outcome} ${res.error}');
    expect(res.report!.errors, isEmpty);
    await listRemote((m) => m.containsKey(notebookJsonPath(bgNb.id)), why: 'el cuaderno de la pasada de fondo');

    // 9) La limpieza final (vaciar "Vynote Test") la hace el addTearDown de arriba.
  }, timeout: const Timeout(Duration(minutes: 10)));
}
