// Casos de integración: sync. Los registra app_test.dart (un solo arranque de la app para todos).

import 'dart:convert';
import 'dart:io';

import 'package:apuntes/app/app.dart';
import 'package:apuntes/core/domain/domain.dart';
import 'package:apuntes/data/sheet_codec.dart';
import 'package:apuntes/data/storage.dart';
import 'package:apuntes/features/editor/page_editor/page_editor.dart';
import 'package:apuntes/rendering/text_flow.dart';
import 'package:apuntes/sync/remote_store.dart';
import 'package:apuntes/sync/sync_engine.dart';
import 'package:flutter_test/flutter_test.dart' hide testWidgets;
import 'package:material_ui/material_ui.dart';

import '../../test/helpers/fake_backend.dart';
import '../../test/helpers/fake_remote_store.dart';
import '../helpers.dart';
import '../tablet_sim.dart';

/// Registra los casos de sync.
void syncTests() {
  testWidgets('sincronización: "Sincronizar ahora" sube un cuaderno y otro dispositivo lo baja (remoto falso)', (
    t,
  ) async {
    final remote = FakeRemoteStore();
    sim(t);
    await t.pumpWidget(VynoteApp(root: root, backend: FakeBackend(remote)));
    await settle(t, 1500);
    await createNotebook(t, 'Para nube');
    await t.tap(find.byKey(const Key('back')));
    await settle(t, 1200);
    await t.tap(find.byKey(const Key('libraryMenu')));
    await settle(t);
    await t.tap(find.byKey(const Key('syncMenu')));
    await settle(t, 600);
    expect(find.byKey(const Key('syncConnect')), findsOneWidget);
    await t.tap(find.byKey(const Key('syncConnect')));
    for (var i = 0; i < 60 && find.byKey(const Key('syncNow')).evaluate().isEmpty; i++) {
      await settle(t, 100);
    }
    await t.tap(find.byKey(const Key('syncNow')));
    for (var i = 0; i < 200 && !remote.has('index.json'); i++) {
      await settle(t, 100);
    }
    await settle(t, 1500);
    expect(remote.has('index.json'), isTrue);
    // (no es el único: la app crea "Mi cuaderno" de ejemplo al arrancar y, con la nube vacía, también sube)
    expect(remote.paths.where((p) => p.endsWith('/notebook.json')), isNotEmpty);

    // otro "dispositivo" (otra carpeta) baja lo subido
    final other = await Directory.systemTemp.createTemp('apuntes_test_otro');
    addTearDown(() => other.delete(recursive: true));
    final s2 = Storage(root: other);
    await s2.init();
    await SyncEngine(s2, remote, account: 'x').sync();
    expect((await s2.loadIndex()).notebooks.map((n) => n.name), contains('Para nube'));
    expect(t.takeException(), isNull);
  });

  testWidgets('sincronización: el indicador avisa si no hay cuenta o si la sesión venció, y reconectar lo saca', (
    t,
  ) async {
    final remote = FakeRemoteStore();
    sim(t);
    await t.pumpWidget(VynoteApp(root: root, backend: FakeBackend(remote)));
    await settle(t, 1500);
    expect(find.byKey(const Key('syncIndicator')), findsOneWidget, reason: 'sin conectar también se ve');
    await t.tap(find.byKey(const Key('libraryMenu')));
    await settle(t);
    await t.tap(find.byKey(const Key('syncMenu')));
    await settle(t, 600);
    await t.tap(find.byKey(const Key('syncConnect')));
    for (var i = 0; i < 60 && find.byKey(const Key('syncNow')).evaluate().isEmpty; i++) {
      await settle(t, 100);
    }
    // se espera a que termine la pasada que arranca al conectar (mientras tanto el botón está deshabilitado y un toque
    // no hace nada)
    bool idle() => t.widget<ButtonStyleButton>(find.byKey(const Key('syncNow'))).onPressed != null;
    for (var i = 0; i < 100 && !idle(); i++) {
      await settle(t, 100);
    }
    expect(idle(), isTrue, reason: 'la primera pasada termina');
    // la sesión vence en la próxima pasada
    remote.failNext = const RemoteAuthException();
    await t.tap(find.byKey(const Key('syncNow')));
    await settle(t, 1500);
    await t.tapAt(const Offset(2, 2)); // cierra la hoja si sigue abierta
    await settle(t, 600);
    for (var i = 0; i < 60 && find.text('Volvé a conectar').evaluate().isEmpty; i++) {
      await settle(t, 100);
    }
    expect(find.text('Volvé a conectar'), findsWidgets);

    // tocar el indicador abre la hoja con el botón de conectar
    await t.tap(find.byKey(const Key('syncIndicator')).first);
    await settle(t, 600);
    expect(find.byKey(const Key('syncConnect')), findsOneWidget);
    await t.tap(find.byKey(const Key('syncConnect')));
    for (var i = 0; i < 60 && find.byKey(const Key('syncNow')).evaluate().isEmpty; i++) {
      await settle(t, 100);
    }
    expect(find.byKey(const Key('syncNow')), findsOneWidget);
    await settle(t, 1500);
    expect(find.text('Volvé a conectar'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('sincronización: borrar un cuaderno sincronizado lo borra de la nube (remoto falso)', (t) async {
    final remote = FakeRemoteStore();
    sim(t);
    await t.pumpWidget(VynoteApp(root: root, backend: FakeBackend(remote)));
    await settle(t, 1500);
    await createNotebook(t, 'Para borrar');
    await t.tap(find.byKey(const Key('back')));
    await settle(t, 1200);
    Future<void> syncNow() async {
      await t.tap(find.byKey(const Key('libraryMenu')));
      await settle(t);
      await t.tap(find.byKey(const Key('syncMenu')));
      await settle(t, 600);
      if (find.byKey(const Key('syncConnect')).evaluate().isNotEmpty) {
        await t.tap(find.byKey(const Key('syncConnect')));
        for (var i = 0; i < 60 && find.byKey(const Key('syncNow')).evaluate().isEmpty; i++) {
          await settle(t, 100);
        }
      }
      await t.tap(find.byKey(const Key('syncNow')));
      await settle(t, 3000);
      await t.tapAt(const Offset(5, 5)); // cierra la hoja de sincronización
      await settle(t, 600);
    }

    await syncNow();
    expect(remote.paths.where((p) => p.endsWith('/notebook.json')), isNotEmpty);
    final before = remote.paths.where((p) => p.endsWith('/notebook.json')).length;
    expect(utf8.decode(remote.bytesOf('index.json')!), contains('Para borrar'));

    // mantener apretado el cuaderno → Borrar → confirmar → sincronizar
    await holdOn(t, find.byKey(const Key('nb-Para borrar')));
    await settle(t);
    await t.tap(find.text('Borrar'));
    await settle(t);
    await t.tap(find.byKey(const Key('confirmDelete')));
    await settle(t, 800);
    expect(find.byKey(const Key('nb-Para borrar')), findsNothing);
    await syncNow();
    expect(
      utf8.decode(remote.bytesOf('index.json')!),
      isNot(contains('Para borrar')),
      reason: 'el índice de la nube ya no lo tiene',
    );
    expect(
      remote.paths.where((p) => p.endsWith('/notebook.json')).length,
      before - 1,
      reason: 'sus archivos se borraron de la nube',
    );
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'sincronización en segundo plano: el interruptor aparece (solo en Android), viene encendido y se guarda',
    (t) async {
      sim(t);
      await t.pumpWidget(VynoteApp(root: root, backend: FakeBackend(FakeRemoteStore())));
      await settle(t, 1500);
      await t.tap(find.byKey(const Key('libraryMenu')));
      await settle(t);
      await t.tap(find.byKey(const Key('syncMenu')));
      await settle(t, 600);
      if (!Platform.isAndroid) {
        expect(find.byKey(const Key('syncBackground')), findsNothing, reason: 'fuera de Android no hay interruptor');
        return;
      }
      expect(
        t.widget<SwitchListTile>(find.byKey(const Key('syncBackground'))).value,
        isTrue,
        reason: 'por defecto encendido',
      );
      await t.tap(find.byKey(const Key('syncBackground')));
      await settle(t, 600);
      expect(t.widget<SwitchListTile>(find.byKey(const Key('syncBackground'))).value, isFalse);
      expect(
        File('${root.path}/prefs.json').readAsStringSync(),
        matches(RegExp(r'"bgSync"\s*:\s*false')),
        reason: 'se guarda en prefs.json',
      );
      await t.tap(find.byKey(const Key('syncBackground')));
      await settle(t, 600);
      expect(t.widget<SwitchListTile>(find.byKey(const Key('syncBackground'))).value, isTrue);
    },
  );

  testWidgets(
    'sincronización automática: lo escrito en un cuaderno abierto llega a la nube solo, y un cambio de la nube avisa',
    (t) async {
      final remote = FakeRemoteStore();
      final backend = FakeBackend(remote);
      await backend.signIn(); // ya conectado: la app retoma la sesión al abrir
      sim(t);
      await t.pumpWidget(
        VynoteApp(
          root: root,
          backend: backend,
          syncPoll: const Duration(seconds: 4),
          syncDebounce: const Duration(seconds: 2),
        ),
      );
      await settle(t, 1500);
      await createNotebook(t, 'Auto');
      expect(find.byKey(const Key('syncIndicator')), findsOneWidget, reason: 'indicador en el editor');

      // 1) un trazo con el cuaderno ABIERTO; sin tocar "Sincronizar ahora" llega a la nube en pocos segundos
      final c = sheetCenter(t);
      await stylusLine(t, c - const Offset(120, 40), c + const Offset(120, 40));
      int strokesInRemote() {
        var n = 0;
        for (final p in remote.paths.where((p) => p.endsWith('.sheet'))) {
          n += decodeSheet(remote.bytesOf(p)!).strokes.length;
        }
        return n;
      }

      var waited = 0;
      while (strokesInRemote() == 0 && waited < 20) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
        await settle(t, 250);
        waited++;
      }
      expect(strokesInRemote(), 1, reason: 'subido solo, con el cuaderno abierto (esperó ~${waited / 2} s)');
      expect(find.byKey(const Key('remoteBanner')), findsNothing);

      // 2) otro dispositivo cambia la misma hoja: el cuaderno abierto no se pisa; aparece el aviso
      final other = await Directory.systemTemp.createTemp('apuntes_test_otro2');
      addTearDown(() => other.delete(recursive: true));
      final s2 = Storage(root: other);
      await s2.init();
      await SyncEngine(s2, remote, account: 'otro').sync();
      final idx2 = await s2.loadIndex();
      final d2 = await s2.loadNotebook(idx2.notebooks.firstWhere((n) => n.name == 'Auto'));
      d2.texts['t'] = TextBlock('t', flowLeft('a4'), 44, flowWidth('a4'), 'desde la otra tablet');
      d2.markDirtyAt(44);
      await s2.saveNotebook(d2);
      await s2.saveIndex(idx2);
      await SyncEngine(s2, remote, account: 'otro').sync();
      waited = 0;
      while (find.byKey(const Key('remoteBanner')).evaluate().isEmpty && waited < 40) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
        await settle(t, 250);
        waited++;
      }
      expect(find.byKey(const Key('remoteBanner')), findsOneWidget);
      expect(editor(t).doc.strokes, hasLength(1), reason: 'lo local sigue intacto');

      // 3) "Actualizar": se cierra, baja y se vuelve a abrir con el cambio y el trazo
      await t.tap(find.byKey(const Key('remoteRefresh')));
      waited = 0;
      while ((find.byKey(const Key('remoteBanner')).evaluate().isNotEmpty ||
              find.byType(PageEditor).evaluate().isEmpty) &&
          waited < 60) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
        await settle(t, 250);
        waited++;
      }
      await settle(t, 1000);
      expect(find.byKey(const Key('remoteBanner')), findsNothing);
      expect(editor(t).doc.texts.values.map((x) => x.text), contains('desde la otra tablet'));
      expect(editor(t).doc.strokes, hasLength(1));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('sincronización: sección Cifrado y el diálogo de frase valida que coincidan', (t) async {
    final remote = FakeRemoteStore();
    sim(t);
    await t.pumpWidget(VynoteApp(root: root, backend: FakeBackend(remote)));
    await settle(t, 1500);
    await t.tap(find.byKey(const Key('libraryMenu')));
    await settle(t);
    await t.tap(find.byKey(const Key('syncMenu')));
    await settle(t, 600);
    expect(find.byKey(const Key('cryptoStatus')), findsNothing, reason: 'sin conectar no hay sección Cifrado');
    await t.tap(find.byKey(const Key('syncConnect')));
    for (var i = 0; i < 60 && find.byKey(const Key('cryptoEnable')).evaluate().isEmpty; i++) {
      await settle(t, 100);
    }
    expect(find.text('Cifrado'), findsOneWidget);
    expect(find.byKey(const Key('cryptoStatus')), findsOneWidget);
    expect(find.textContaining('Si olvidás la frase'), findsOneWidget);

    await tapV(
      t,
      find.byKey(const Key('cryptoEnable')),
    ); // en horizontal queda abajo en la hoja: hay que llevarlo a la vista
    await settle(t, 600);
    await t.enterText(find.byKey(const Key('cryptoPass1')), 'una frase larga');
    await t.enterText(find.byKey(const Key('cryptoPass2')), 'otra frase larga');
    await t.tap(find.byKey(const Key('cryptoDialogOk')));
    await settle(t, 400);
    expect(find.textContaining('no coinciden'), findsOneWidget);
    expect(find.byKey(const Key('cryptoPass1')), findsOneWidget, reason: 'el diálogo sigue abierto');
    expect(remote.has('crypto.json'), isFalse, reason: 'no se activó nada');
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'sincronización en vivo: otro dispositivo cambia una hoja con el cuaderno abierto y se ve sin salir ni aviso',
    (t) async {
      // dos dispositivos con el mismo remoto falso; esta tablet (root) tiene el cuaderno "Vivo" abierto
      final r = FakeRemoteStore();
      final b = FakeBackend(r);
      await b.signIn();
      final mine = Storage(root: root);
      await mine.init();
      final nb = Notebook.create('Vivo');
      final d0 = NotebookDoc(nb);
      d0.texts['t'] = TextBlock('t', flowLeft('a4'), 44, flowWidth('a4'), 'texto original');
      await mine.saveNotebook(d0);
      await mine.saveIndex(NotesIndex(notebooks: [nb]));
      final other = await Directory.systemTemp.createTemp('apuntes_test_otro');
      addTearDown(() async {
        await Storage.settleWrites();
        if (await other.exists()) await other.delete(recursive: true);
      });
      final s2 = Storage(root: other);
      await s2.init();
      await SyncEngine(mine, r, account: b.account).sync();
      await SyncEngine(s2, r, account: 'otro').sync();

      sim(t);
      await t.pumpWidget(
        VynoteApp(
          root: root,
          backend: b,
          syncPoll: const Duration(milliseconds: 500),
          syncDebounce: const Duration(milliseconds: 200),
        ),
      );
      await settle(t, 1500);
      await t.tap(find.byKey(const Key('nb-Vivo')));
      await settle(t, 1500);
      expect(find.byKey(const Key('nbTitle')), findsOneWidget);
      expect(editor(t).doc.texts['t']!.text, 'texto original');

      // el otro dispositivo cambia el texto y lo sube
      final idx2 = await s2.loadIndex();
      final d2 = await s2.loadNotebook(idx2.notebooks.first);
      d2.texts['t'] = TextBlock('t', flowLeft('a4'), 44, flowWidth('a4'), 'cambiado en la otra tablet');
      d2.markDirtyAt(44);
      await s2.saveNotebook(d2);
      await SyncEngine(s2, r, account: 'otro').sync();

      // la consulta del cuaderno abierto baja la hoja y la aplica en vivo
      for (var i = 0; i < 120 && editor(t).doc.texts['t']?.text != 'cambiado en la otra tablet'; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(editor(t).doc.texts['t']!.text, 'cambiado en la otra tablet');
      expect(find.byKey(const Key('nbTitle')), findsOneWidget, reason: 'el cuaderno sigue abierto');
      expect(find.byKey(const Key('remoteBanner')), findsNothing, reason: 'sin aviso de cambios de otro dispositivo');
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('sincronización: "Quitar acceso en todos los dispositivos" pide confirmación y revoca recién al aceptar', (
    t,
  ) async {
    final backend = FakeBackend(FakeRemoteStore());
    sim(t);
    await t.pumpWidget(VynoteApp(root: root, backend: backend));
    await settle(t, 1500);
    await t.tap(find.byKey(const Key('libraryMenu')));
    await settle(t);
    await t.tap(find.byKey(const Key('syncMenu')));
    await settle(t, 600);
    await t.tap(find.byKey(const Key('syncConnect')));
    for (var i = 0; i < 60 && find.byKey(const Key('syncNow')).evaluate().isEmpty; i++) {
      await settle(t, 100);
    }
    expect(find.byKey(const Key('syncNow')), findsOneWidget);

    await tapV(t, find.byKey(const Key('syncDisconnectAll')));
    await settle(t, 600);
    expect(find.byKey(const Key('syncDisconnectAllOk')), findsOneWidget);
    await t.tap(find.byKey(const Key('syncDisconnectAllCancel')));
    await settle(t, 600);
    expect(find.byKey(const Key('syncNow')), findsOneWidget, reason: 'cancelar deja todo conectado');
    expect(backend.signOuts, 0);

    await tapV(t, find.byKey(const Key('syncDisconnectAll')));
    await settle(t, 600);
    await t.tap(find.byKey(const Key('syncDisconnectAllOk')));
    for (var i = 0; i < 60 && find.byKey(const Key('syncConnect')).evaluate().isEmpty; i++) {
      await settle(t, 100);
    }
    expect(find.byKey(const Key('syncConnect')), findsOneWidget);
    expect(backend.lastRevoke, isTrue);
    expect(t.takeException(), isNull);
  });
}
