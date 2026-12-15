import 'package:apuntes/l10n/l10n.dart';
import 'package:material_ui/material_ui.dart';

/// Un `MaterialApp` en español con las localizaciones de la app, para los tests de widgets sueltos.
Widget l10nApp(Widget child, {Locale locale = const Locale('es')}) => MaterialApp(
  localizationsDelegates: appLocalizationsDelegates,
  supportedLocales: L.supportedLocales,
  locale: locale,
  home: child,
);
