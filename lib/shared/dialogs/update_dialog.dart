import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/version.dart';
import '../../l10n/l10n.dart';
import '../../platform/updates.dart';
import 'dialogs.dart';

enum UpdateChoice { later, skip, update }

/// "Hay una versión nueva de Vynote": versiones, novedades (con scroll) y tres botones.
Future<UpdateChoice?> showUpdateDialog(BuildContext context, UpdateInfo info, {AppVersion? installed}) {
  final notes = userNotes(info.notes);
  final theme = Theme.of(context);
  final small = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
  return showDialog<UpdateChoice>(
    context: context,
    builder: (ctx) => AlertDialog(
      scrollable: true,
      icon: const Icon(Symbols.new_releases, weight: 300),
      title: Text(ctx.l10n.updateAvailableTitle, textAlign: TextAlign.center),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              installed == null
                  ? ctx.l10n.updateNewVersion('${info.version}')
                  : ctx.l10n.updateVersions('$installed', '${info.version}'),
              key: const Key('updateVersions'),
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 16),
            Text(ctx.l10n.updateNotesTitle, style: theme.textTheme.labelLarge),
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: (MediaQuery.sizeOf(ctx).height * 0.25).clamp(80.0, 240.0)),
              child: Scrollbar(
                child: SingleChildScrollView(
                  key: const Key('updateNotes'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final n in notes.isEmpty ? [ctx.l10n.updateNotesDefault] : notes)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('•  '),
                              Expanded(child: Text(n)),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(ctx.l10n.updateSourceInfo, style: small),
          ],
        ),
      ),
      actionsOverflowDirection: VerticalDirection.down,
      actionsOverflowButtonSpacing: 4,
      actions: [
        TextButton(
          key: const Key('updateLater'),
          onPressed: () => Navigator.pop(ctx, UpdateChoice.later),
          child: Text(ctx.l10n.commonNotNow),
        ),
        TextButton(
          key: const Key('updateSkip'),
          onPressed: () => Navigator.pop(ctx, UpdateChoice.skip),
          child: Text(ctx.l10n.updateSkip),
        ),
        FilledButton(
          key: const Key('updateNow'),
          onPressed: () => Navigator.pop(ctx, UpdateChoice.update),
          child: Text(ctx.l10n.updateInstall),
        ),
      ],
    ),
  );
}

/// Ofrece la versión nueva y, si el usuario acepta, descarga e instala.
/// [onSkip] guarda que esa versión se omite.
Future<void> offerUpdate(
  BuildContext context,
  UpdateInfo info, {
  AppVersion? installed,
  required Future<void> Function() onSkip,
}) async {
  final choice = await showUpdateDialog(context, info, installed: installed);
  if (!context.mounted) return;
  switch (choice) {
    case UpdateChoice.skip:
      await onSkip();
    case UpdateChoice.update:
      await _downloadAndInstall(context, info);
    case UpdateChoice.later || null:
      break;
  }
}

/// Tamaño para el cartel de descarga: KB enteros si es menos de 1 MB; si no, MB con un decimal
/// (coma en español y portugués, punto en el resto).
String formatDownloadSize(int bytes, String languageCode) {
  if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
  final mb = (bytes / 1048576).toStringAsFixed(1);
  return '${languageCode == 'es' || languageCode == 'pt' ? mb.replaceAll('.', ',') : mb} MB';
}

String _progressText(BuildContext ctx, (int done, int total)? v) {
  if (v == null || (v.$2 <= 0 && v.$1 <= 0)) return ctx.l10n.updateConnecting;
  final loc = Localizations.localeOf(ctx).languageCode;
  final (done, total) = v;
  if (total <= 0) return formatDownloadSize(done, loc);
  final pct = (done * 100 / total).round();
  return '${ctx.l10n.updateDownloadedOf(formatDownloadSize(done, loc), formatDownloadSize(total, loc))}  ·  $pct %';
}

Future<void> _downloadAndInstall(BuildContext context, UpdateInfo info) async {
  final cancel = CancelFlag();
  final progress = ValueNotifier<(int done, int total)?>(null); // null = todavía conectando
  unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.l10n.updateDownloading),
        content: SizedBox(
          width: 360,
          child: ValueListenableBuilder<(int done, int total)?>(
            valueListenable: progress,
            builder: (_, v, _) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LinearProgressIndicator(
                  key: const Key('updateProgress'),
                  value: v != null && v.$2 > 0 ? v.$1 / v.$2 : null,
                ),
                const SizedBox(height: 8),
                Text(_progressText(ctx, v), key: const Key('updateProgressText')),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(key: const Key('updateCancel'), onPressed: cancel.cancel, child: Text(ctx.l10n.commonCancel)),
        ],
      ),
    ),
  );
  final nav = Navigator.of(context, rootNavigator: true);
  File? file;
  try {
    file = await Updates.download(info, (done, total) => progress.value = (done, total), cancel);
  } finally {
    if (nav.mounted) nav.pop(); // cierra el diálogo de progreso
    progress.dispose();
  }
  if (!context.mounted || cancel.cancelled) return;
  if (file == null) {
    snack(context, context.l10n.updateDownloadFailed);
    return;
  }
  final r = await Updates.install(file);
  if (!context.mounted) return;
  switch (r) {
    case InstallResult.launched:
      break;
    case InstallResult.needsPermission:
      final go = await confirmAction(
        context,
        title: context.l10n.updateStepTitle,
        body: context.l10n.updatePermissionBody,
        cancel: context.l10n.commonNotNow,
        ok: context.l10n.updateGoToSettings,
        okKey: const Key('updateOpenSettings'),
      );
      if (go) await Updates.openInstallSettings();
    case InstallResult.installed:
      final restart = await confirmAction(
        context,
        title: context.l10n.updateDoneTitle,
        body: context.l10n.updateDoneBody('${info.version}'),
        cancel: context.l10n.commonLater,
        ok: context.l10n.updateRestartNow,
        okKey: const Key('updateRestart'),
      );
      if (restart) await Updates.restart();
    case InstallResult.cancelled:
      snack(context, context.l10n.updateCancelled);
    case InstallResult.manual:
      final cmd = 'sudo apt install ${file.path}';
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(ctx.l10n.updateManualTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(ctx.l10n.updateManualBody),
              const SizedBox(height: 12),
              SelectableText(
                cmd,
                key: const Key('updateManualCmd'),
                style: const TextStyle(fontFamily: 'monospace'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: cmd));
                if (ctx.mounted) snack(ctx, ctx.l10n.updateCommandCopied);
              },
              child: Text(ctx.l10n.commonCopy),
            ),
            FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.l10n.commonDone)),
          ],
        ),
      );
    case InstallResult.failed:
      snack(
        context,
        Updates.platform() == UpdatePlatform.android
            ? context.l10n.updateInstallerFailed
            : context.l10n.updateInstallFailed,
      );
  }
}
