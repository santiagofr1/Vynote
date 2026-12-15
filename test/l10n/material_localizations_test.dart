import 'package:apuntes/l10n/l10n.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// Los textos propios de Material (Aceptar, Cancelar, menús de copiar y pegar) tienen que salir en el idioma de la app.
// Con los delegados de `flutter_localizations` (Material viejo) `material_ui` no los encuentra y quedan en inglés.
void main() {
  for (final (locale, ok, paste) in [
    (const Locale('es'), 'Aceptar', 'Pegar'),
    (const Locale('pt'), 'OK', 'Colar'),
    (const Locale('en'), 'OK', 'Paste'),
  ]) {
    testWidgets('Material en ${locale.languageCode}', (t) async {
      late MaterialLocalizations m;
      await t.pumpWidget(
        MaterialApp(
          locale: locale,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: L.supportedLocales,
          home: Builder(
            builder: (c) {
              m = MaterialLocalizations.of(c);
              return const SizedBox();
            },
          ),
        ),
      );
      expect(m.okButtonLabel.toLowerCase(), ok.toLowerCase());
      expect(m.pasteButtonLabel.toLowerCase(), paste.toLowerCase());
    });
  }
}
