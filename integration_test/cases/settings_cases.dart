// Casos de integración: settings. Los registra app_test.dart (un solo arranque de la app para todos).

import 'dart:io';

import 'package:apuntes/data/font_library.dart';
import 'package:apuntes/data/storage.dart';
import 'package:apuntes/features/editor/panels/font_ui.dart';
import 'package:apuntes/l10n/l10n.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide testWidgets;
import 'package:material_ui/material_ui.dart';

import '../helpers.dart';
import '../tablet_sim.dart';

/// Registra los casos de settings.
void settingsTests() {
  testWidgets('ajustes: buscar actualizaciones a mano y el interruptor automático', (t) async {
    await start(t);
    await t.tap(find.byKey(const Key('libraryMenu')));
    await settle(t, 600);
    // las actualizaciones viven en Ajustes, no en el menú de la biblioteca
    expect(find.byKey(const Key('checkUpdates')), findsNothing);
    await t.tap(find.byKey(const Key('settingsMenu')));
    await settle(t, 600);
    expect(find.byKey(const Key('checkUpdates')), findsOneWidget);
    expect(t.widget<SwitchListTile>(find.byKey(const Key('autoUpdates'))).value, isTrue);
    await t.tap(find.byKey(const Key('autoUpdates')));
    await settle(t, 400);
    expect(t.widget<SwitchListTile>(find.byKey(const Key('autoUpdates'))).value, isFalse);
  });

  testWidgets('ajustes: importar una fuente y borrarla', (t) async {
    await start(t);
    addTearDown(() => debugPickFontBytes = null);
    debugPickFontBytes = () async => (await rootBundle.load('assets/fonts/Lora-Regular.ttf')).buffer.asUint8List();
    await openSettings(t);
    await t.ensureVisible(find.byKey(const Key('settingsFontImport')));
    await t.pump();
    await t.tap(find.byKey(const Key('settingsFontImport')));
    await settle(t, 800);
    final f = FontLibrary.instance.userFonts.single;
    expect(File('${root.path}/fonts/${f.fileName}').existsSync(), isTrue);
    expect(find.byKey(Key('settingsFont-${f.id}')), findsOneWidget);
    expect(find.text('Lora'), findsOneWidget);

    await t.ensureVisible(find.byKey(Key('settingsFontDelete-${f.id}')));
    await t.pump();
    await t.tap(find.byKey(Key('settingsFontDelete-${f.id}')));
    await settle(t, 400);
    await t.tap(find.byKey(const Key('confirmDelete')));
    await settle(t, 800);
    expect(find.byKey(Key('settingsFont-${f.id}')), findsNothing);
    expect(File('${root.path}/fonts/${f.fileName}').existsSync(), isFalse);
    expect(FontLibrary.instance.userFonts, isEmpty);
  });

  testWidgets('ajustes: cambiar el idioma de la app a inglés y volver, y la versión se ve', (t) async {
    await start(t);
    await openSettings(t);
    Locale appLocale() => Localizations.localeOf(t.element(find.byKey(const Key('settingsTitle'))));
    // arranca en el idioma del sistema (forzado a es_AR) y la versión se ve
    expect(appLocale().languageCode, 'es');
    expect(find.text('Ajustes'), findsWidgets);
    final version = t.widget<Text>(find.byKey(const Key('settingsVersion'))).data;
    expect(version, isNotNull);
    expect(version!.trim(), isNotEmpty);
    // a inglés: la app se redibuja sin reiniciar, y queda guardado
    await pickLanguage(t, 'settingsAppLanguage', 'appLang', 'en');
    expect(appLocale(), const Locale('en'));
    final en = lookupL(const Locale('en'));
    expect(t.widget<Text>(find.byKey(const Key('settingsTitle'))).data, en.settingsTitle);
    await Storage.settleWrites();
    expect(prefsOf()['appLanguage'], 'en');
    // y de vuelta a español
    await pickLanguage(t, 'settingsAppLanguage', 'appLang', 'es');
    expect(appLocale(), const Locale('es'));
    expect(t.widget<Text>(find.byKey(const Key('settingsTitle'))).data, 'Ajustes');
    await Storage.settleWrites();
    expect(prefsOf()['appLanguage'], 'es');
    // "como el sistema": vuelve al idioma del dispositivo
    await pickLanguage(t, 'settingsAppLanguage', 'appLang', 'system');
    expect(appLocale().languageCode, 'es');
    await Storage.settleWrites();
    expect(prefsOf()['appLanguage'], 'system');
    expect(t.takeException(), isNull);
  });

  testWidgets('ajustes: sin reconocedor de letra (F-Droid, PC) no aparece el idioma de la escritura', (t) async {
    await start(t, handwriting: () => null);
    await openSettings(t);
    expect(find.byKey(const Key('settingsAppLanguage')), findsOneWidget);
    expect(find.byKey(const Key('settingsInkLanguage')), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('ajustes: idioma de la escritura sigue al de la app y se puede elegir aparte', (t) async {
    final fake = FakeHandwriting('Introducción');
    await start(t, handwriting: () => fake); // el sistema está en es_AR
    expect(fake.tag, 'es-AR', reason: 'sigue a la app (español) y la región del dispositivo tiene modelo propio');
    await openSettings(t);
    // la app en inglés: la escritura la sigue (el dispositivo no está en inglés: modelo genérico) y se cambia de modelo
    await pickLanguage(t, 'settingsAppLanguage', 'appLang', 'en');
    expect(fake.tag, 'en');
    expect(fake.deleted, contains('en'), reason: 'al cambiar de modelo se borran los otros');
    // la escritura aparte: portugués (el dispositivo no está en portugués: genérico)
    await pickLanguage(t, 'settingsInkLanguage', 'inkLang', 'pt');
    expect(fake.tag, 'pt');
    // español con la app en inglés: el dispositivo sí está en es_AR
    await pickLanguage(t, 'settingsInkLanguage', 'inkLang', 'es');
    expect(fake.tag, 'es-AR');
    await Storage.settleWrites();
    expect(prefsOf()['inkLanguage'], 'es');
    // "igual que la app" otra vez: la app está en inglés
    await pickLanguage(t, 'settingsInkLanguage', 'inkLang', 'app');
    expect(fake.tag, 'en');
    // la app vuelve al idioma del sistema (es_AR)
    await pickLanguage(t, 'settingsAppLanguage', 'appLang', 'system');
    expect(fake.tag, 'es-AR');
    await Storage.settleWrites();
    expect(prefsOf(), containsPair('inkLanguage', 'app'));
    expect(t.takeException(), isNull);
  });
}
