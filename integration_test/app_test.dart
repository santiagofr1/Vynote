// Tests de la app corriendo en la tablet.
// Cada test usa una carpeta temporal propia: NO toca los cuadernos reales.
//
//   flutter test integration_test/app_test.dart -d <id de la tablet>
//
// Los casos están en cases/<tema>_cases.dart (cada uno registra sus testWidgets) y las ayudas en helpers.dart. Es un
// solo punto de entrada a propósito: en Android cada archivo de integración es un build y un arranque aparte.

import 'dart:io';

import 'package:apuntes/data/storage.dart';
import 'package:flutter_test/flutter_test.dart' hide testWidgets;
import 'package:integration_test/integration_test.dart';

import 'cases/export_index_cases.dart';
import 'cases/library_cases.dart';
import 'cases/links_paste_cases.dart';
import 'cases/notebook_cases.dart';
import 'cases/pdf_cases.dart';
import 'cases/pen_tools_cases.dart';
import 'cases/robustness_cases.dart';
import 'cases/selection_cases.dart';
import 'cases/settings_cases.dart';
import 'cases/sheet_style_cases.dart';
import 'cases/sync_cases.dart';
import 'cases/text_cases.dart';
import 'cases/voice_cases.dart';
import 'cases/zoom_scroll_cases.dart';
import 'helpers.dart';
import 'tablet_sim.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  // en la PC (Linux) se simula la pantalla de la tablet; en la tablet no hace falta
  setUpAll(() async {
    if (!Platform.isAndroid) await loadRoboto();
  });
  setUp(() async => root = await Directory.systemTemp.createTemp('apuntes_test'));
  tearDown(() async {
    await Storage.settleWrites(); // que no llegue una escritura tardía a una carpeta ya borrada
    if (await root.exists()) await root.delete(recursive: true);
  });

  libraryTests();
  notebookTests();
  penToolsTests();
  textTests();
  sheetStyleTests();
  zoomScrollTests();
  pdfTests();
  selectionTests();
  voiceTests();
  syncTests();
  exportIndexTests();
  linksPasteTests();
  settingsTests();
  robustnessTests();
}
