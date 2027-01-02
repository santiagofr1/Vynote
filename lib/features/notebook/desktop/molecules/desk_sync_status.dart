import 'package:material_ui/material_ui.dart';

import '../../../../l10n/l10n.dart';
import '../../../../sync/sync_controller.dart';

/// Estado de la sincronización para la barra de estado de escritorio: un anillo de 8 px y una palabra. Solo desaparece
/// si la sincronización no está configurada; sin cuenta o con la sesión vencida avisa. Tocarlo abre la hoja de Sincronización ([onTap]); el tooltip tiene el detalle.
class DeskSyncStatus extends StatelessWidget {
  const DeskSyncStatus({super.key, required this.sync, required this.onTap});
  final SyncController sync;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l = context.l10n;
    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) {
        final st = sync.status;
        if (st == SyncStatus.off) return const SizedBox.shrink();
        final detail = syncErrorText(l, sync.errorKind, sync.errorArg, sync.error ?? '');
        final errTip = detail.isEmpty ? l.syncIndicatorError : detail;
        final (Color color, String word, String tip) = switch (st) {
          SyncStatus.signedOut => (cs.outline, l.deskSyncSignedOut, l.syncIndicatorSignedOut),
          SyncStatus.expired => (cs.error, l.syncIndicatorExpired, errTip),
          SyncStatus.synced => (const Color(0xFF2E9E5B), l.deskSyncSynced, l.syncIndicatorSynced),
          SyncStatus.syncing => (cs.primary, l.deskSyncSyncing, l.syncIndicatorSyncing),
          SyncStatus.pending => (const Color(0xFFE07B00), l.deskSyncPending, l.syncIndicatorPending),
          SyncStatus.offline => (cs.outline, l.deskSyncOffline, l.syncIndicatorOffline),
          _ => (cs.error, l.deskSyncError, errTip),
        };
        final alert = st == SyncStatus.error || st == SyncStatus.expired;
        return Tooltip(
          message: tip,
          child: InkWell(
            key: const Key('deskSyncStatus'),
            borderRadius: BorderRadius.circular(4),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: color, width: 2)),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    word,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1,
                      color: alert ? cs.error : cs.onSurfaceVariant,
                      fontWeight: alert ? FontWeight.w600 : null,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
