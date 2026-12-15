import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../core/domain/domain.dart';
import '../../io/export.dart';
import '../../io/mind_map_png.dart';
import '../../l10n/l10n.dart';

enum MindMapFormat { png, freemind }

/// Muestra el mapa conceptual del índice en una vista previa (con zoom y paneo) y deja guardarlo como imagen o como
/// `.mm` editable. La imagen que se ve es la misma que se guarda: se dibuja una sola vez.
Future<void> exportMindMapFlow(BuildContext context, Notebook nb) async {
  final l = context.l10n;
  final messenger = ScaffoldMessenger.of(context);
  final MindNode root;
  final Future<Uint8List> png;
  try {
    root = buildMindTree(nb, buildOutline(nb), l.mindMapUntitled);
    png = renderMindMapPng(root);
    png.ignore(); // el error, si lo hay, se muestra en la vista previa o al guardar
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(l.exportImagesFailed(errText(l, e)))));
    return;
  }
  final fmt = await showDialog<MindMapFormat>(
    context: context,
    builder: (ctx) => MindMapPreviewDialog(png: png),
  );
  if (fmt == null || !context.mounted) return;
  try {
    final texts = exportTextsOf(l);
    final safe = safeFileName(nb.name).trim();
    final base = '${safe.isEmpty ? texts.notebook : safe} - mapa';
    final bool ok;
    if (fmt == MindMapFormat.png) {
      ok = await saveMindMap(await png, '$base.png', 'image/png', texts: texts);
    } else {
      ok = await saveMindMap(
        Uint8List.fromList(utf8.encode(mindMapToFreeMind(root))),
        '$base.mm',
        'application/x-freemind',
        texts: texts,
      );
    }
    if (ok) messenger.showSnackBar(SnackBar(content: Text(l.mindMapSaved), width: 340));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(l.exportImagesFailed(errText(l, e)))));
  }
}

/// Diálogo grande con el mapa dentro de un [InteractiveViewer] que arranca ajustado para verse entero.
class MindMapPreviewDialog extends StatelessWidget {
  final Future<Uint8List> png;
  const MindMapPreviewDialog({super.key, required this.png});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      clipBehavior: Clip.antiAlias,
      child: FutureBuilder<Uint8List>(
        future: png,
        builder: (ctx, snap) {
          final Widget body;
          if (snap.hasError) {
            body = Center(child: Text(l.exportImagesFailed(errText(l, snap.error!))));
          } else if (!snap.hasData) {
            body = const Center(child: CircularProgressIndicator(key: Key('mindMapLoading')));
          } else {
            body = ColoredBox(
              color: Colors.white,
              child: InteractiveViewer(
                key: const Key('mindMapPreview'),
                minScale: 1,
                maxScale: 12,
                child: Image.memory(
                  snap.data!,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.high,
                  gaplessPlayback: true,
                ),
              ),
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 18, 24, 12),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(l.mindMapTitle, style: Theme.of(ctx).textTheme.titleLarge),
                ),
              ),
              Expanded(child: body),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    TextButton(
                      key: const Key('mindMapCancel'),
                      onPressed: () => Navigator.pop(ctx),
                      child: Text(l.commonCancel),
                    ),
                    OutlinedButton(
                      key: const Key('mindMapSaveMm'),
                      onPressed: () => Navigator.pop(ctx, MindMapFormat.freemind),
                      child: Text(l.mindMapFreemind),
                    ),
                    FilledButton(
                      key: const Key('mindMapSavePng'),
                      onPressed: snap.hasData ? () => Navigator.pop(ctx, MindMapFormat.png) : null,
                      child: Text(l.mindMapPng),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
