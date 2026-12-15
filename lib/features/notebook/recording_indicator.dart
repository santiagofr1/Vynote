import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/domain.dart';
import '../../l10n/l10n.dart';
import '../../shared/widgets/pulsing_dot.dart';
import '../editor/platform/voice_recorder.dart';

/// Indicador flotante mientras se graba: nombre, tiempo, parar y cancelar; tocar el cuerpo lleva a donde está el audio.
class RecordingIndicator extends StatelessWidget {
  const RecordingIndicator({
    super.key,
    required this.recorder,
    required this.doc,
    required this.onGoTo,
    required this.onStop,
    required this.onCancel,
  });
  final VoiceRecorder recorder;

  /// El documento abierto (para el nombre del audio); null mientras se cambia de sección.
  final NotebookDoc? Function() doc;
  final void Function(String itemId) onGoTo;
  final VoidCallback onStop, onCancel;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: recorder,
      builder: (_, _) {
        final id = recorder.itemId;
        if (id == null) return const SizedBox.shrink();
        final name = doc()?.items[id]?.text ?? '';
        final red = cs.error;
        return Material(
          key: const ValueKey('recIndicator'),
          color: cs.surfaceContainerHigh,
          elevation: 6,
          shape: StadiumBorder(side: BorderSide(color: red.withValues(alpha: .35), width: 1.5)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              InkWell(
                customBorder: const StadiumBorder(),
                onTap: () => onGoTo(id),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      PulsingDot(color: red),
                      const SizedBox(width: 10),
                      Text(
                        '${name.isEmpty ? context.l10n.notebookRecording : context.l10n.notebookRecordingNamed(name)}  ${fmtDuration(recorder.elapsedMs)}',
                        style: TextStyle(
                          fontSize: 15,
                          color: cs.onSurface,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('recIndicatorStop'),
                tooltip: context.l10n.notebookRecordingStop,
                onPressed: onStop,
                style: IconButton.styleFrom(backgroundColor: red, foregroundColor: Colors.white),
                icon: const Icon(Symbols.stop, size: 20, fill: 1),
              ),
              IconButton(
                key: const ValueKey('recIndicatorCancel'),
                tooltip: context.l10n.notebookRecordingCancel,
                onPressed: onCancel,
                icon: Icon(Symbols.close, size: 20, weight: 300, color: cs.onSurfaceVariant),
              ),
              const SizedBox(width: 4),
            ],
          ),
        );
      },
    );
  }
}
