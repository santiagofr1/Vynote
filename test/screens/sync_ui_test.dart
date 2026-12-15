import 'dart:io';

import 'package:apuntes/app/app.dart';
import 'package:apuntes/core/domain/domain.dart';
import 'package:apuntes/data/sheet_codec.dart';
import 'package:apuntes/data/storage.dart';
import 'package:apuntes/features/editor/page_editor/page_editor.dart';
import 'package:apuntes/features/notebook/notebook_screen.dart';
import 'package:apuntes/rendering/text_flow.dart';
import 'package:apuntes/sync/sync_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_backend.dart';
import '../helpers/fake_remote_store.dart';

/// Sin isolates: Isolate.run no anda dentro del reloj falso de los tests de widgets.
const _opts = StorageOptions(isolates: false);

/// Menú ⋮ de la biblioteca → "Sincronización con Google Drive".
void main() {
  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('apuntes_sync_ui');
    final nb = Notebook.create('Uno');
    nb.sheets.add(nb.newSheet());
    final s = Storage(root: root, options: _opts);
    await s.init();
    await s.saveNotebook(NotebookDoc(nb));
    await s.saveIndex(NotesIndex(notebooks: [nb]));
  });
  tearDown(() async {
    await Storage.settleWrites(); // escrituras en segundo plano de saveIndex
    await root.delete(recursive: true);
  });

  Future<void> settle(WidgetTester t, [int ms = 600]) async {
    for (var i = 0; i < ms ~/ 100; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  /// Espera (con tiempo real: hay archivos de por medio) a que se cumpla [cond].
  Future<void> until(WidgetTester t, bool Function() cond) async {
    for (var i = 0; i < 600 && !cond(); i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 20));
    }
  }

  Future<void> open(WidgetTester t, FakeBackend? b) async {
    t.view.physicalSize = const Size(1600, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(VynoteApp(root: root, backend: b, storageOptions: _opts));
    for (var i = 0; i < 50 && find.byKey(const Key('nb-Uno')).evaluate().isEmpty; i++) {
      await settle(t, 100);
    }
    await settle(t, 500);
    await t.tap(find.byKey(const Key('libraryMenu')));
    await settle(t);
    await t.tap(find.byKey(const Key('syncMenu')));
    await settle(t);
  }

  testWidgets('sin configurar: avisa qué falta y no hay botones de conexión', (t) async {
    await open(t, FakeBackend(FakeRemoteStore(), configured: false));
    expect(find.textContaining('falta'), findsOneWidget);
    expect(find.byKey(const Key('syncConnect')), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('sin pasar backend (Google sin datos del proyecto): mensaje claro y sin crash', (t) async {
    await open(t, null);
    expect(find.byKey(const Key('syncStatus')), findsOneWidget);
    expect(find.byKey(const Key('syncConnect')), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('conectar, sincronizar ahora sube el cuaderno y desconectar vuelve al inicio', (t) async {
    final r = FakeRemoteStore();
    await open(t, FakeBackend(r));
    await t.tap(find.byKey(const Key('syncConnect')));
    await until(t, () => r.has('index.json') && find.byKey(const Key('syncNow')).evaluate().isNotEmpty);
    expect(r.has('index.json'), isTrue);
    await until(t, () => find.byType(LinearProgressIndicator).evaluate().isEmpty);
    await t.tap(find.byKey(const Key('syncNow')));
    await settle(t, 600);
    await until(t, () => find.byType(LinearProgressIndicator).evaluate().isEmpty);
    await t.tap(find.byKey(const Key('syncDisconnect')));
    await until(t, () => find.byKey(const Key('syncConnect')).evaluate().isNotEmpty);
    expect(find.byKey(const Key('syncConnect')), findsOneWidget);
    expect(File('${root.path}/sync_state.json').existsSync(), isFalse);
  });

  testWidgets('indicador de estado en la biblioteca: aparece al conectar y abre la hoja de Sincronización', (t) async {
    final b = FakeBackend(FakeRemoteStore());
    await b.signIn();
    t.view.physicalSize = const Size(1600, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(VynoteApp(root: root, backend: b, storageOptions: _opts));
    await until(t, () => find.byKey(const Key('syncIndicator')).evaluate().isNotEmpty);
    expect(find.byKey(const Key('syncIndicator')), findsOneWidget);
    await until(t, () => find.byTooltip('Sincronizado').evaluate().isNotEmpty);
    await t.tap(find.byKey(const Key('syncIndicator')));
    await settle(t);
    expect(find.byKey(const Key('syncStatus')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  /// Prepara un cuaderno abierto en esta tablet y otra tablet ("otro") que ya subió su versión de la hoja. Devuelve lo necesario
  /// para provocar el cambio remoto después de abrir.
  Future<({FakeRemoteStore r, FakeBackend b, Storage mine, Storage s2})> twoDevices(WidgetTester t) async {
    final r = FakeRemoteStore();
    final b = FakeBackend(r);
    await b.signIn();
    final mine = Storage(root: root, options: _opts);
    final other = (await t.runAsync(() => Directory.systemTemp.createTemp('apuntes_sync_ui_otro')))!;
    addTearDown(() => other.delete(recursive: true));
    final s2 = Storage(root: other, options: _opts);
    // (archivos de verdad: dentro del reloj falso hace falta runAsync)
    await t.runAsync(() async {
      await mine.init();
      await SyncEngine(mine, r, account: b.account).sync();
      // el otro dispositivo baja el cuaderno
      await s2.init();
      await SyncEngine(s2, r, account: 'otro').sync();
    });
    return (r: r, b: b, mine: mine, s2: s2);
  }

  /// El otro dispositivo escribe [text] en la primera hoja y lo sube.
  Future<void> otherWrites(WidgetTester t, Storage s2, FakeRemoteStore r, String text) => t.runAsync(() async {
    final idx2 = await s2.loadIndex();
    final d2 = await s2.loadNotebook(idx2.notebooks.first);
    d2.texts['t'] = TextBlock('t', flowLeft('a4'), 44, flowWidth('a4'), text);
    d2.markDirtyAt(44);
    await s2.saveNotebook(d2);
    await s2.saveIndex(idx2);
    await SyncEngine(s2, r, account: 'otro').sync();
  }) as Future<void>;

  Future<void> openUno(WidgetTester t, FakeBackend b) async {
    t.view.physicalSize = const Size(1600, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      VynoteApp(
        root: root,
        backend: b,
        syncPoll: const Duration(milliseconds: 500),
        syncDebounce: const Duration(milliseconds: 200),
        storageOptions: _opts,
      ),
    );
    await until(t, () => find.byKey(const Key('nb-Uno')).evaluate().isNotEmpty);
    await settle(t, 800);
    await t.tap(find.byKey(const Key('nb-Uno')));
    await until(t, () => find.byKey(const Key('nbTitle')).evaluate().isNotEmpty);
  }

  Future<List<String>> textsOf(WidgetTester t, Storage mine) async => (await t.runAsync(() async {
    final nb = (await mine.loadIndex()).notebooks.first;
    return [
      for (final m in nb.allSheets)
        for (final x in await mine.readSheetTexts(nb, m)) x.text,
    ];
  }))!;

  testWidgets('cuaderno abierto: un cambio de otro dispositivo se aplica en vivo, sin aviso y sin salir', (t) async {
    final d = await twoDevices(t);
    await openUno(t, d.b);
    expect(find.byKey(const Key('syncIndicator')), findsWidgets, reason: 'también en el editor');
    await otherWrites(t, d.s2, d.r, 'escrito en la otra tablet');
    // la pasada de la sincronización aplica la hoja sin cerrar el cuaderno
    for (var i = 0; i < 40 && !(await textsOf(t, d.mine)).contains('escrito en la otra tablet'); i++) {
      await settle(t, 200);
    }
    expect(await textsOf(t, d.mine), ['escrito en la otra tablet']);
    expect(find.byKey(const Key('nbTitle')), findsOneWidget, reason: 'el cuaderno sigue abierto');
    expect(find.byKey(const Key('remoteBanner')), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('cuaderno abierto: un cambio que no se puede aplicar avisa y "Actualizar" lo baja y vuelve al cuaderno', (
    t,
  ) async {
    final d = await twoDevices(t);
    await openUno(t, d.b);
    // en esta tablet la hoja cambió en disco por otro lado (como si el guardado ya la hubiera escrito) y el editor no lo sabe:
    // la misma hoja cambia en los dos lados, no se puede aplicar en vivo
    await t.runAsync(() async {
      final nb = (await d.mine.loadIndex()).notebooks.first;
      final f = d.mine.sheetFile(nb.id, nb.sheets.first.id);
      await f.writeAsBytes(encodeSheet(SheetContent(texts: [TextBlock('l', flowLeft('a4'), 44, flowWidth('a4'), 'escrito acá')])));
    });
    await otherWrites(t, d.s2, d.r, 'escrito en la otra tablet');
    await until(t, () => find.byKey(const Key('remoteBanner')).evaluate().isNotEmpty);
    expect(find.text('Hay cambios de otro dispositivo'), findsOneWidget);
    expect(await textsOf(t, d.mine), ['escrito acá'], reason: 'el cuaderno abierto no se tocó');
    t.state<PageEditorState>(find.byType(PageEditor)).scrollToSheet(1, animate: false); // se estaba viendo la 2ª hoja
    await settle(t, 300);
    expect(t.state<NotebookScreenState>(find.byType(NotebookScreen)).sheetNotifier.value, 1);
    await t.tap(find.byKey(const Key('remoteRefresh')));
    // cierra, sincroniza y reabre el mismo cuaderno: no queda en la lista. Se espera con tiempo real (con la máquina cargada
    // la pasada tarda): lo que se mira es en qué pantalla termina, no cuánto tarda.
    final limit = DateTime.now().add(const Duration(seconds: 90));
    while (DateTime.now().isBefore(limit)) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await t.pump(const Duration(milliseconds: 50));
      if (find.byKey(const Key('nbTitle')).evaluate().isNotEmpty &&
          find.byKey(const Key('remoteBanner')).evaluate().isEmpty) {
        break;
      }
    }
    await settle(t, 800);
    expect(find.byKey(const Key('nbTitle')), findsOneWidget, reason: 'volvió al cuaderno, no a la lista');
    await until(t, () => find.byType(PageEditor).evaluate().isNotEmpty); // el documento terminó de cargar
    await settle(t, 300);
    expect(
      t.state<NotebookScreenState>(find.byType(NotebookScreen)).sheetNotifier.value,
      1,
      reason: 'en la misma hoja',
    );
    expect(find.byKey(const Key('remoteBanner')), findsNothing);
    final texts = await textsOf(t, d.mine);
    expect(texts, containsAll(['escrito acá', 'escrito en la otra tablet']));
    final names = (await t.runAsync(
      () async => [for (final m in (await d.mine.loadIndex()).notebooks.first.allSheets) m.title],
    ))!;
    expect(names.any((x) => x.contains('(conflicto)')), isTrue);
    expect(t.takeException(), isNull);
  });

  testWidgets('Cifrado: aparece con la sesión abierta y el diálogo de frase valida largo y coincidencia', (t) async {
    final r = FakeRemoteStore();
    await open(t, FakeBackend(r));
    expect(find.byKey(const Key('cryptoStatus')), findsNothing, reason: 'sin conectar no hay sección Cifrado');
    await t.tap(find.byKey(const Key('syncConnect')));
    await until(t, () => find.byKey(const Key('cryptoEnable')).evaluate().isNotEmpty);
    await until(t, () => find.byType(LinearProgressIndicator).evaluate().isEmpty);
    expect(find.text('Cifrado'), findsOneWidget);
    expect(find.textContaining('Si olvidás la frase'), findsOneWidget);
    await until(t, () => find.textContaining('Desactivado').evaluate().isNotEmpty);
    expect(find.byKey(const Key('cryptoStatus')), findsOneWidget);

    await t.tap(find.byKey(const Key('cryptoEnable')));
    await settle(t);
    expect(find.byKey(const Key('cryptoPass1')), findsOneWidget);
    expect(find.byKey(const Key('cryptoPass2')), findsOneWidget);
    // corta
    await t.enterText(find.byKey(const Key('cryptoPass1')), 'corta');
    await t.enterText(find.byKey(const Key('cryptoPass2')), 'corta');
    await t.tap(find.byKey(const Key('cryptoDialogOk')));
    await settle(t, 300);
    expect(find.byKey(const Key('cryptoDialogError')), findsOneWidget);
    expect(find.textContaining('al menos'), findsOneWidget);
    // no coinciden
    await t.enterText(find.byKey(const Key('cryptoPass1')), 'una frase larga');
    await t.enterText(find.byKey(const Key('cryptoPass2')), 'una frase larga distinta');
    await t.tap(find.byKey(const Key('cryptoDialogOk')));
    await settle(t, 300);
    expect(find.textContaining('no coinciden'), findsOneWidget);
    expect(find.byKey(const Key('cryptoPass1')), findsOneWidget, reason: 'el diálogo sigue abierto');
    expect(r.has('crypto.json'), isFalse);
    expect(t.takeException(), isNull);
  });
}
