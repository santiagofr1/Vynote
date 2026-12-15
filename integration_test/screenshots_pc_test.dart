// Captura de la app de PC (Linux) para el README: la misma biblioteca de ejemplo, con la sincronización conectada
// (remoto y cuenta de mentira, nunca el Google real). Se corre con tool/screenshot_pc.sh: abre el cuaderno
// "Física – Óptica", imprime `PCSHOT READY` y se queda quieto 20 s para que el script capture la ventana.

import 'dart:io';

import 'package:apuntes/app/app.dart';
import 'package:apuntes/data/storage.dart';
import 'package:apuntes/features/editor/page_editor/page_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/helpers/fake_backend.dart';
import '../test/helpers/fake_remote_store.dart';
import 'screenshots_data.dart';
import 'tablet_sim.dart' show forceLocale;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> settle(WidgetTester t, [int ms = 400]) async {
    for (var i = 0; i < ms ~/ 50; i++) {
      await t.pump(const Duration(milliseconds: 50));
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  testWidgets('captura de PC del README', (t) async {
    // la interfaz sale en el idioma del contenido de ejemplo
    forceLocale(t, shotLang == 'en' ? const Locale('en', 'US') : const Locale('es', 'AR'));
    await t.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final root = await Directory.systemTemp.createTemp('apuntes_capturas_pc');
    try {
      final s = Storage(root: root);
      await s.init();
      await seedLibrary(s);

      final backend = FakeBackend(FakeRemoteStore(), account: 'ana@example.com');
      await backend.signIn();
      await t.pumpWidget(ApuntesApp(root: root, backend: backend));
      await settle(t, 3000);
      if (find.byKey(Key('nb-$nbPhysics')).evaluate().isNotEmpty) {
        await t.tap(find.byKey(Key('nb-$nbPhysics')));
      } else {
        // biblioteca de escritorio en lista: doble clic en la fila abre el cuaderno
        await t.tap(find.text(nbPhysics).first);
        await t.pump(const Duration(milliseconds: 60));
        await t.tap(find.text(nbPhysics).first);
      }
      await settle(t, 3500);
      for (var i = 0; i < 40 && find.byKey(const Key('deskSyncStatus')).evaluate().isEmpty && find.byKey(const Key('syncIndicator')).evaluate().isEmpty; i++) {
        await settle(t, 100);
      }
      await settle(t, 3000); // que termine de sincronizar
      // PCSHOT_TEXTO=1: antes de la captura se toca un texto para que la cinta muestre el formato
      if (Platform.environment['PCSHOT_TEXTO'] == '1') {
        final paras = find.byWidgetPredicate((w) => w.key is Key && '${w.key}'.contains("'para-"));
        if (paras.evaluate().isNotEmpty) {
          await t.tap(paras.first);
        } else {
          await t.tapAt(t.getCenter(find.byType(PageEditor)) - const Offset(0, 150));
        }
        await settle(t, 1500);
      }
      // ignore: avoid_print
      print('PCSHOT READY');
      // el reloj de pared (no el de los fotogramas) para que la ventana quede quieta y visible 20 s
      for (var i = 0; i < 200; i++) {
        await t.pump(const Duration(milliseconds: 100));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      // vuelve a la biblioteca con la flecha de la barra de título
      if (find.byKey(const Key('back')).evaluate().isNotEmpty) {
        await t.tap(find.byKey(const Key('back')));
        await settle(t, 1200);
      }
    } finally {
      if (await root.exists()) await root.delete(recursive: true);
    }
  });
}
