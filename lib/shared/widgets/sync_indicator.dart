import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../sync/sync_controller.dart';

/// Indicador del estado de la sincronización para las barras de arriba: al día, sincronizando, pendiente, sin conexión,
/// con error, sin cuenta conectada o con la sesión vencida. Tocarlo abre la hoja de Sincronización ([onTap]). Con error
/// o sesión vencida es una píldora con texto bien visible; con [compact] (barras sin lugar) queda el ícono solo. El
/// tooltip tiene el detalle. Solo desaparece si la sincronización no está configurada.
class SyncIndicator extends StatelessWidget {
  const SyncIndicator({super.key, required this.sync, required this.onTap, this.compact = false});
  final SyncController sync;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l = context.l10n;
    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) {
        final st = sync.status;
        if (st == SyncStatus.off) return const SizedBox.shrink();
        var detail = syncErrorText(l, sync.errorKind, sync.errorArg, sync.error ?? '');
        if (detail.isEmpty) detail = l.syncIndicatorError;
        if ((st == SyncStatus.error || st == SyncStatus.expired) && !compact) {
          final label = st == SyncStatus.expired ? l.syncIndicatorExpired : l.syncIndicatorErrorShort;
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Tooltip(
              message: detail,
              child: Material(
                color: cs.errorContainer,
                shape: const StadiumBorder(),
                child: InkWell(
                  key: const Key('syncIndicator'),
                  customBorder: const StadiumBorder(),
                  onTap: onTap,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Symbols.sync_problem, size: 18, weight: 400, color: cs.onErrorContainer),
                        const SizedBox(width: 6),
                        Text(
                          label,
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: cs.onErrorContainer),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        }
        final (IconData icon, Color color, String tip) = switch (st) {
          SyncStatus.signedOut => (Symbols.no_accounts, cs.outline, l.syncIndicatorSignedOut),
          SyncStatus.synced => (Symbols.cloud_done, cs.onSurfaceVariant, l.syncIndicatorSynced),
          SyncStatus.syncing => (Symbols.cloud_sync, cs.primary, l.syncIndicatorSyncing),
          SyncStatus.pending => (Symbols.cloud_upload, cs.primary, l.syncIndicatorPending),
          SyncStatus.offline => (Symbols.cloud_off, cs.outline, l.syncIndicatorOffline),
          _ => (Symbols.sync_problem, cs.error, detail),
        };
        return IconButton(
          key: const Key('syncIndicator'),
          tooltip: tip,
          onPressed: onTap,
          icon: Icon(icon, size: 22, weight: 300, color: color, semanticLabel: tip),
        );
      },
    );
  }
}
