import 'package:material_ui/material_ui.dart';

import '../../core/domain/domain.dart';
import '../../core/domain/ports.dart';
import '../../io/export.dart';
import '../../io/vynote_file.dart';
import '../../l10n/l10n.dart';
import '../../shared/dialogs/dialogs.dart';
import '../notebook/sections_menu.dart';
import 'pdf_progress.dart';

/// El flujo de exportar un cuaderno que comparten la biblioteca y el cuaderno abierto: cada uno decide qué documento
/// se exporta ([doc]) y qué avisos se muestran.
class ExportActions {
  const ExportActions._();

  /// Exporta el cuaderno entero como `.vynote` (copia los archivos de disco: no carga nada). [before] corre primero (el
  /// cuaderno abierto guarda lo pendiente). [done] y [failed] arman el aviso del resultado.
  static Future<void> vynote(
    BuildContext context,
    NotebookStore store,
    Notebook nb, {
    Future<void> Function()? before,
    required String Function(L l) done,
    required String Function(L l, String error) failed,
  }) async {
    final texts = exportTextsOf(context.l10n);
    try {
      await before?.call();
      final bytes = await exportNotebookBytes(store, nb);
      final ok = await saveVynote(bytes, nb.name, texts: texts);
      if (ok && context.mounted) snack(context, done(context.l10n));
    } catch (e) {
      if (context.mounted) snack(context, failed(context.l10n, errText(context.l10n, e)));
    }
  }

  /// PDF del cuaderno; con varias secciones pregunta cuáles. [doc] da el documento a exportar (el de la pantalla, o uno
  /// con una sola hoja cargada: las demás se leen de disco de a una).
  static Future<void> pdf(BuildContext context, NotebookStore store, Notebook nb, Future<NotebookDoc> Function() doc) async {
    final secs = await askExportSections(context, nb);
    if (secs == null || !context.mounted) return;
    final d = await doc();
    if (context.mounted) await exportPdfFlow(context, store, d, sections: secs);
  }

  /// Lo mismo que [pdf], en imágenes PNG.
  static Future<void> png(BuildContext context, NotebookStore store, Notebook nb, Future<NotebookDoc> Function() doc) async {
    final secs = await askExportSections(context, nb);
    if (secs == null || !context.mounted) return;
    final d = await doc();
    if (context.mounted) await exportPngFlow(context, store, d, sections: secs);
  }
}
