import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../sync/sync_controller.dart';

/// Aviso discreto: otro dispositivo cambió este cuaderno y acá no se le escribe encima mientras está abierto.
/// "Actualizar" guarda, lo cierra, baja los cambios y lo vuelve a abrir.
class RemoteBanner extends StatelessWidget {
  const RemoteBanner({super.key, required this.sync, required this.nbId, required this.onRefresh});
  final SyncController sync;
  final String nbId;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) {
        if (!sync.remoteWaiting.contains(nbId)) return const SizedBox.shrink();
        return Container(
          key: const Key('remoteBanner'),
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          color: cs.secondaryContainer,
          child: Row(
            children: [
              Icon(Symbols.devices, size: 18, weight: 300, color: cs.onSecondaryContainer),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  context.l10n.notebookRemoteChanges,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, color: cs.onSecondaryContainer),
                ),
              ),
              TextButton(key: const Key('remoteRefresh'), onPressed: onRefresh, child: Text(context.l10n.commonUpdate)),
            ],
          ),
        );
      },
    );
  }
}
