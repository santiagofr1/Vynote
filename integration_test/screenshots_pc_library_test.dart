// Captura de la biblioteca de la app de PC (Linux): la misma biblioteca de ejemplo, con la sincronización conectada
// (remoto y cuenta de mentira, nunca el Google real). Se corre con tool/screenshot_pc.sh (PCSHOT_TEST=<este archivo>):
// se queda en la biblioteca con "Física – Óptica" seleccionado (o en portadas con PCSHOT_VISTA=grid), imprime
// `PCSHOT READY` y se queda quieto 20 s para que el script capture la ventana.

import 'dart:io';

import 'package:apuntes/app/app.dart';
import 'package:apuntes/data/storage.dart';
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

  testWidgets('captura de la biblioteca de PC', (t) async {
    // la interfaz sale en el idioma del contenido de ejemplo
    forceLocale(t, shotLang == 'en' ? const Locale('en', 'US') : const Locale('es', 'AR'));
    await t.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final root = await Directory.systemTemp.createTemp('apuntes_capturas_pc');
    try {
      final s = Storage(root: root);
      await s.init();
      await seedLibrary(s);
      // PCSHOT_TEMA=light|dark: el tema de la captura (sin la variable, el del sistema)
      final theme = Platform.environment['PCSHOT_TEMA'];
      if (theme != null) await s.savePrefs({'uiTheme': theme});

      final backend = FakeBackend(FakeRemoteStore(), account: 'ana@example.com');
      await backend.signIn();
      await t.pumpWidget(VynoteApp(root: root, backend: backend));
      await settle(t, 3000);
      // PCSHOT_VISTA=grid: la vista de portadas en vez de la lista
      if (Platform.environment['PCSHOT_VISTA'] == 'grid') {
        await t.tap(find.byKey(const Key('deskLibViewGrid')));
        await settle(t, 1500);
        // la primera carpeta desplegada en el panel y un cuaderno elegido
        final toggles = find.byWidgetPredicate((w) => w.key.toString().contains('deskLibToggle-'));
        if (toggles.evaluate().isNotEmpty) await t.tap(toggles.first);
        await settle(t, 500);
        await t.tap(find.byKey(Key('nb-$nbPhysics')));
        await settle(t, 1500);
      } else {
        await t.tap(find.text(nbPhysics).first); // se selecciona (no se abre): queda la vista previa
        await settle(t, 1500);
      }
      for (var i = 0; i < 40 && find.byKey(const Key('deskSyncStatus')).evaluate().isEmpty; i++) {
        await settle(t, 100);
      }
      await settle(t, 3000); // que termine de sincronizar
      // ignore: avoid_print
      print('PCSHOT READY');
      // el reloj de pared (no el de los fotogramas) para que la ventana quede quieta y visible 20 s
      for (var i = 0; i < 200; i++) {
        await t.pump(const Duration(milliseconds: 100));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    } finally {
      if (await root.exists()) await root.delete(recursive: true);
    }
  });
}
