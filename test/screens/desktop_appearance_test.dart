import 'dart:io';

import 'package:apuntes/app/app.dart';
import 'package:apuntes/core/theme/appearance.dart';
import 'package:apuntes/core/theme/glass_style.dart';
import 'package:apuntes/data/storage.dart';
import 'package:apuntes/features/settings/settings_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _opts = StorageOptions(isolates: false);

/// Apariencia y ventana de Ajustes de escritorio; con android sigue la pantalla de siempre.
void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('apuntes_appearance');
  });
  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    await Storage.settleWrites();
    if (await root.exists()) await root.delete(recursive: true);
  });

  test('las preferencias se leen y se guardan; lo inválido vuelve a lo de fábrica', () {
    final a = Appearance()..load(null);
    expect(a.toJson(), {'uiTheme': 'system', 'uiPalette': 'calma', 'uiGlass': .7, 'uiMotion': false});
    a.load({'uiTheme': 'dark', 'uiPalette': 'cambiante', 'uiGlass': .25, 'uiMotion': true});
    expect(a.themeMode, ThemeMode.dark);
    expect((Appearance()..load(a.toJson())).toJson(), a.toJson());
    a.load({'uiTheme': 3, 'uiPalette': 'rosa', 'uiGlass': 'mucho', 'uiMotion': 'si'});
    expect(a.toJson(), Appearance().toJson());
    a.load({'uiGlass': 7});
    expect(a.transparency, 1);
  });

  Future<void> settle(WidgetTester t, [int ms = 600]) async {
    for (var i = 0; i < ms ~/ 100; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Finder k(String key) => find.byKey(Key(key));

  Future<void> open(WidgetTester t, TargetPlatform platform) async {
    debugDefaultTargetPlatformOverride = platform;
    t.view.physicalSize = const Size(1440, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(VynoteApp(root: root, storageOptions: _opts));
    for (var i = 0; i < 100 && k('deskLibMenu').evaluate().isEmpty && k('new').evaluate().isEmpty; i++) {
      await settle(t, 100);
    }
    await settle(t, 400);
    if (platform != TargetPlatform.android) {
      await t.tap(k('deskLibMenu'));
      await settle(t, 400);
    }
  }

  testWidgets('en linux el menú abre la ventana, el tema se aplica y se guarda, y Esc la cierra', (t) async {
    try {
      await open(t, TargetPlatform.linux);
      expect(find.byType(SettingsScreen), findsNothing);
      expect(k('settingsTitle'), findsOneWidget);
      await t.tap(k('appearanceTheme-dark'));
      await settle(t, 600);
      final theme = Theme.of(t.element(k('settingsTitle')));
      expect(theme.brightness, Brightness.dark);
      expect(theme.extension<GlassStyle>(), isNotNull);
      await t.tap(k('appearancePalette-mar'));
      await settle(t, 300);
      await t.tap(k('appearanceMotion'));
      await settle(t, 300);
      final appearance = AppearanceScope.maybeOf(t.element(k('settingsTitle')))!;
      expect(appearance.motion, isTrue);
      await t.tap(k('appearanceMotion'));
      await settle(t, 300);
      expect(appearance.motion, isFalse);
      // el guardado avanza con el reloj: se bombea hasta que llegue al disco
      final s = Storage(root: root, options: _opts);
      await t.runAsync(s.init);
      Map? prefs;
      for (var i = 0; i < 50 && (prefs?['uiMotion'] != false || prefs?['uiPalette'] != 'mar'); i++) {
        await settle(t, 100);
        prefs = await t.runAsync<Map?>(s.loadPrefs);
      }
      expect(prefs?['uiTheme'], 'dark');
      expect(prefs?['uiPalette'], 'mar');
      expect(prefs?['uiMotion'], false);
      await t.tap(k('settingsNav-language'));
      await settle(t, 300);
      expect(k('settingsAppLanguage'), findsOneWidget);
      expect(k('settingsSpellCheck'), findsOneWidget);
      await t.tap(k('settingsNav-fonts'));
      await settle(t, 300);
      expect(k('settingsFontImport'), findsOneWidget);
      await t.tap(k('settingsNav-about'));
      await settle(t, 300);
      for (final key in ['settingsVersion', 'settingsSource', 'settingsLicense', 'settingsPrivacy']) {
        expect(k(key), findsOneWidget);
      }
      await t.tap(k('settingsNav-sync'));
      await settle(t, 300);
      expect(k('settingsSync'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(t, 600);
      expect(k('settingsTitle'), findsNothing);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('en android siguen la pantalla y el tema de siempre', (t) async {
    try {
      await t.runAsync(() async {
        final s = Storage(root: root, options: _opts);
        await s.init();
        await s.savePrefs({'uiTheme': 'dark'});
      });
      await open(t, TargetPlatform.android);
      expect(Theme.of(t.element(k('new'))).brightness, Brightness.light);
      expect(Theme.of(t.element(k('new'))).extension<GlassStyle>(), isNull);
      await t.tap(k('libraryMenu'));
      await settle(t, 400);
      await t.tap(k('settingsMenu'));
      await settle(t, 600);
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(k('settingsNav-appearance'), findsNothing);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
