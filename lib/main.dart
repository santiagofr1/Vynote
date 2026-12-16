import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'app/app.dart';

/// Licencias OFL de las fuentes de fábrica: aparecen en la página de licencias de Ajustes.
void _registerFontLicenses() {
  const fonts = {
    'Atkinson Hyperlegible': 'assets/fonts/OFL-atkinsonhyperlegible.txt',
    'Lora': 'assets/fonts/OFL-lora.txt',
    'JetBrains Mono': 'assets/fonts/OFL-jetbrainsmono.txt',
    'Caveat': 'assets/fonts/OFL-caveat.txt',
  };
  for (final e in fonts.entries) {
    LicenseRegistry.addLicense(() async* {
      yield LicenseEntryWithLineBreaks([e.key], await rootBundle.loadString(e.value));
    });
  }
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  _registerFontLicenses();
  runApp(const VynoteApp());
}
