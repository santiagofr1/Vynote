import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/glass_style.dart';
import '../../../../l10n/l10n.dart';
import '../../../../sync/remote_store.dart';
import '../../../../sync/sync_controller.dart';
import '../atoms/sync_ring.dart';

/// Lo que muestra la etiqueta para cada estado. [alert] pinta el título del color del anillo.
typedef _Look = ({Color color, SyncRingStyle ring, String title, String? help, bool spin, bool pulse, bool alert});

/// Estado de la sincronización al pie del panel lateral: un anillo y dos renglones. No muestra nada si la
/// sincronización no está configurada; tocarla abre la hoja de Sincronización ([onTap]).
class SyncLabel extends StatelessWidget {
  const SyncLabel({super.key, required this.sync, required this.onTap});
  final SyncController sync;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: sync,
    builder: (context, _) {
      if (sync.status == SyncStatus.off) return const SizedBox.shrink();
      final g = GlassStyle.from(context);
      final look = _look(context, g);
      final detail = syncErrorText(context.l10n, sync.errorKind, sync.errorArg, sync.error ?? '');
      final radius = BorderRadius.circular(kGlassControlRadius);
      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Tooltip(
          message: detail.isEmpty ? look.title : detail,
          child: Material(
            color: g.selected.withValues(alpha: g.selected.a * .65),
            shape: RoundedRectangleBorder(borderRadius: radius, side: BorderSide(color: g.edge)),
            child: InkWell(
              key: const Key('deskSyncStatus'),
              borderRadius: radius,
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                child: Row(
                  children: [
                    SyncRing(color: look.color, style: look.ring, spin: look.spin, pulse: look.pulse),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            look.title,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: look.alert ? look.color : g.text,
                            ),
                          ),
                          if (look.help != null) Text(look.help!, style: TextStyle(fontSize: 11, color: g.muted)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );

  _Look _look(BuildContext context, GlassStyle g) {
    final l = context.l10n;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ok = dark ? const Color(0xFF4FD98A) : const Color(0xFF0F7A3D);
    final warn = dark ? const Color(0xFFFFB84D) : const Color(0xFFA35200);
    final err = dark ? const Color(0xFFFF7B70) : const Color(0xFFC4251B);
    final act = Theme.of(context).colorScheme.primary;
    _Look look(
      Color color,
      SyncRingStyle ring,
      String title,
      String? help, {
      bool spin = false,
      bool pulse = false,
      bool alert = false,
    }) => (color: color, ring: ring, title: title, help: help, spin: spin, pulse: pulse, alert: alert);

    if (sync.phase == SyncPhase.connecting) {
      return look(act, SyncRingStyle.arc, l.deskSyncConnecting, l.deskSyncConnectingHelp, spin: true);
    }
    return switch (sync.status) {
      SyncStatus.signedOut => look(g.muted, SyncRingStyle.dots, l.deskSyncSignedOut, l.deskSyncSignedOutHelp),
      SyncStatus.expired => look(warn, SyncRingStyle.dashed, l.deskSyncExpired, l.syncIndicatorExpired, alert: true),
      SyncStatus.synced => look(ok, SyncRingStyle.full, l.deskSyncSynced, _ago(l)),
      SyncStatus.syncing => look(act, SyncRingStyle.arc, l.deskSyncSyncing, l.deskSyncSyncingHelp, spin: true),
      SyncStatus.pending => look(act, SyncRingStyle.dots, l.deskSyncPending, l.deskSyncPendingHelp, pulse: true),
      SyncStatus.offline => look(g.muted, SyncRingStyle.dots, l.deskSyncOffline, l.deskSyncOfflineHelp),
      _ => switch (sync.errorKind) {
        SyncError.filesFailed => look(
          err,
          SyncRingStyle.dashed,
          l.deskSyncFiles(int.tryParse(sync.errorArg ?? '') ?? 1),
          l.deskSyncFilesHelp,
          alert: true,
        ),
        SyncError.cryptoLocked => look(warn, SyncRingStyle.dashed, l.deskSyncLocked, l.deskSyncLockedHelp, alert: true),
        _ => look(err, SyncRingStyle.dashed, l.deskSyncError, l.deskSyncErrorHelp, alert: true),
      },
    };
  }

  /// "Hace 2 min" desde la última pasada (null si todavía no hubo).
  String? _ago(L l) {
    final t = sync.lastSync;
    if (t == null) return null;
    final d = DateTime.now().difference(t);
    final s = d.inMinutes < 1
        ? l.syncAgoNow
        : d.inHours < 1
        ? l.syncAgoMinutes(d.inMinutes)
        : d.inDays < 1
        ? l.syncAgoHours(d.inHours)
        : l.syncAgoDays(d.inDays);
    return s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';
  }
}
