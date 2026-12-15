import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../core/domain/domain.dart';
import '../../core/domain/ports.dart';
import '../../io/export.dart';
import '../../io/export_folder.dart';
import '../../l10n/l10n.dart';

/// Exporta con un diálogo de progreso; después el sistema pregunta carpeta y nombre.
/// [sections]: ids de las secciones a incluir (todas si es null).
Future<void> exportPdfFlow(
  BuildContext context,
  NotebookStore store,
  NotebookDoc doc, {
  List<int>? only,
  String? name,
  Set<String>? sections,
}) async {
  final nb = doc.nb;
  final bytes = await buildPdfWithProgress(context, store, doc, only: only, sections: sections);
  if (bytes == null || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  final l = context.l10n;
  final ok = await savePdf(bytes, name ?? nb.name, texts: exportTextsOf(l));
  if (ok) messenger.showSnackBar(SnackBar(content: Text(l.exportPdfSaved(name ?? nb.name)), width: 340));
}

/// Genera el PDF mostrando "Hoja n de total". Null si falló (ya se avisó).
Future<Uint8List?> buildPdfWithProgress(
  BuildContext context,
  NotebookStore store,
  NotebookDoc doc, {
  List<int>? only,
  Set<String>? sections,
}) async {
  final progress = ValueNotifier<(int, int)>((0, 1));
  final nav = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final l = context.l10n;
  unawaited(
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.l10n.exportPdfGenerating),
        content: SizedBox(
          width: 320, // ancho fijo: al subir el contador no cambia el diálogo
          child: ValueListenableBuilder(
            valueListenable: progress,
            builder: (ctx, v, _) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LinearProgressIndicator(value: v.$2 == 0 ? null : v.$1 / v.$2, borderRadius: BorderRadius.circular(4)),
                const SizedBox(height: 12),
                Text(
                  ctx.l10n.exportSheetProgress(v.$1, v.$2),
                  maxLines: 1,
                  style: TextStyle(color: Theme.of(ctx).colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  try {
    final bg = await exportBackgroundPref(store);
    final bytes = await buildNotebookPdf(
      store,
      doc,
      only: only,
      sections: sections,
      background: bg,
      onProgress: (a, b) => progress.value = (a, b),
    );
    nav.pop();
    return bytes;
  } catch (e) {
    nav.pop();
    messenger.showSnackBar(SnackBar(content: Text(l.exportPdfFailed(errText(l, e)))));
    return null;
  }
}

/// Exporta las hojas como PNG (un .zip, o un .png si hay una sola) con progreso cancelable; después el sistema
/// pregunta dónde guardar. [sections]: ids de las secciones a incluir (todas si es null).
Future<void> exportPngFlow(BuildContext context, NotebookStore store, NotebookDoc doc, {Set<String>? sections}) async {
  final progress = ValueNotifier<(int, int)>((0, 1));
  final nav = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final l = context.l10n;
  var cancel = false;
  unawaited(
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.l10n.exportImagesGenerating),
        content: SizedBox(
          width: 320, // ancho fijo: al subir el contador no cambia el diálogo
          child: ValueListenableBuilder(
            valueListenable: progress,
            builder: (ctx, v, _) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LinearProgressIndicator(value: v.$2 == 0 ? null : v.$1 / v.$2, borderRadius: BorderRadius.circular(4)),
                const SizedBox(height: 12),
                Text(
                  ctx.l10n.exportSheetProgress(v.$1, v.$2),
                  maxLines: 1,
                  style: TextStyle(color: Theme.of(ctx).colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(key: const Key('cancelPng'), onPressed: () => cancel = true, child: Text(ctx.l10n.commonCancel)),
        ],
      ),
    ),
  );
  ({Uint8List bytes, bool zip})? r;
  try {
    final bg = await exportBackgroundPref(store);
    r = await buildNotebookPngs(
      store,
      doc,
      sections: sections,
      background: bg,
      onProgress: (a, b) => progress.value = (a, b),
      cancelled: () => cancel,
      texts: exportTextsOf(l),
    );
  } catch (e) {
    nav.pop();
    messenger.showSnackBar(SnackBar(content: Text(l.exportImagesFailed(errText(l, e)))));
    return;
  }
  nav.pop();
  if (r == null || !context.mounted) return;
  final ok = await saveImages(r.bytes, doc.nb.name, r.zip, texts: exportTextsOf(l));
  if (ok) messenger.showSnackBar(SnackBar(content: Text(r.zip ? l.exportImagesSaved : l.exportImageSaved), width: 340));
}

/// Exporta una carpeta entera en un .zip con progreso cancelable ("Cuaderno n de total"); después el sistema
/// pregunta dónde guardar.
Future<void> exportFolderFlow(
  BuildContext context,
  NotebookStore store,
  NotesIndex idx,
  Folder f,
  FolderExportFormat fmt,
) async {
  final progress = ValueNotifier<(int, int, String)>((0, 1, ''));
  final nav = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final l = context.l10n;
  var cancel = false;
  unawaited(
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.l10n.exportFolderTitle),
        content: SizedBox(
          width: 320, // ancho fijo y renglón del nombre siempre reservado: el diálogo no cambia con el avance
          child: ValueListenableBuilder(
            valueListenable: progress,
            builder: (ctx, v, _) {
              final style = TextStyle(color: Theme.of(ctx).colorScheme.onSurfaceVariant);
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LinearProgressIndicator(
                    value: v.$2 == 0 ? null : v.$1 / v.$2,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  const SizedBox(height: 12),
                  Text(ctx.l10n.exportFolderProgress(v.$1 < v.$2 ? v.$1 + 1 : v.$2, v.$2), maxLines: 1, style: style),
                  Text(
                    v.$3.isEmpty ? ' ' : v.$3,
                    style: style.copyWith(fontSize: 12),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              );
            },
          ),
        ),
        actions: [
          TextButton(
            key: const Key('cancelFolderExport'),
            onPressed: () => cancel = true,
            child: Text(ctx.l10n.commonCancel),
          ),
        ],
      ),
    ),
  );
  File? file;
  try {
    file = await buildFolderZip(
      store,
      idx,
      f,
      fmt,
      onProgress: (a, b, n) => progress.value = (a, b, n),
      cancelled: () => cancel,
      texts: exportTextsOf(l),
    );
    nav.pop();
    if (file == null || !context.mounted) return;
    if (await saveFolderZip(file, f.name, texts: exportTextsOf(l))) {
      messenger.showSnackBar(SnackBar(content: Text(l.exportFolderDone), width: 340));
    }
  } catch (e) {
    if (nav.canPop()) nav.pop();
    messenger.showSnackBar(SnackBar(content: Text(l.exportFolderFailed(errText(l, e)))));
  } finally {
    try {
      if (file != null && await file.exists()) await file.delete();
    } catch (_) {
      // el temporal ya no estaba
    }
  }
}
