import 'dart:io';
import 'dart:typed_data';

import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/glass_style.dart';
import '../../io/export.dart';
import '../../l10n/l10n.dart';

/// Compartir un PDF en Linux, donde el "compartir" del sistema no manda archivos (#60): se guarda en una carpeta
/// temporal y se ofrece mandarlo por correo, mostrarlo en su carpeta (para arrastrarlo a WhatsApp, Telegram…) o
/// guardarlo donde se elija. Las acciones con el sistema son variables para que los tests las reemplacen.
class DesktopShare {
  /// Abre el programa de correo con [file] adjunto. false si no se pudo.
  static Future<bool> Function(File file, String subject) email = _email;

  /// Abre el administrador de archivos con [file] marcado. false si no se pudo.
  static Future<bool> Function(File file) showInFolder = _showInFolder;

  /// Carpeta donde quedan los PDF para compartir.
  static Future<Directory> Function() folder = () async {
    final d = Directory('${Directory.systemTemp.path}/vynote-compartir');
    await d.create(recursive: true);
    return d;
  };
}

/// En esta plataforma se comparte con [showDesktopShareDialog] (Linux); en el resto, con el del sistema.
bool get usesDesktopShare => Platform.isLinux;

/// Escribe [bytes] como `<name>.pdf` en la carpeta de compartir y muestra las opciones.
Future<void> showDesktopShareDialog(BuildContext context, Uint8List bytes, String name) async {
  final safe = safeFileName(name).trim();
  final dir = await DesktopShare.folder();
  final file = File('${dir.path}/${safe.isEmpty ? 'Vynote' : safe}.pdf');
  await file.writeAsBytes(bytes, flush: true);
  if (!context.mounted) return;
  final l = context.l10n;
  final messenger = ScaffoldMessenger.of(context);
  void failed() => messenger.showSnackBar(SnackBar(content: Text(l.shareFailed), width: 340));
  final choice = await showDialog<String>(
    context: context,
    builder: (ctx) {
      final cs = Theme.of(ctx).colorScheme;
      Widget option(String key, IconData icon, String title, String hint) => ListTile(
        key: Key('share-$key'),
        leading: Icon(icon, weight: 300, color: cs.primary),
        title: Text(title),
        subtitle: Text(hint),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(desktopRadius(10))),
        onTap: () => Navigator.of(ctx).pop(key),
      );
      return AlertDialog(
        key: const Key('shareDialog'),
        title: Text(l.shareTitle(name)),
        contentPadding: const EdgeInsets.fromLTRB(12, 16, 12, 8),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              option('email', Symbols.mail, l.shareEmail, l.shareEmailHint),
              option('folder', Symbols.folder_open, l.shareShowFile, l.shareShowFileHint),
              option('save', Symbols.save, l.shareSaveAs, l.shareSaveAsHint),
            ],
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.of(ctx).pop(), child: Text(l.commonCancel))],
      );
    },
  );
  switch (choice) {
    case 'email':
      if (!await DesktopShare.email(file, name)) failed();
    case 'folder':
      if (!await DesktopShare.showInFolder(file)) failed();
    case 'save':
      if (await savePdf(bytes, name, texts: exportTextsOf(l))) messenger.showSnackBar(SnackBar(content: Text(l.exportPdfSaved(name)), width: 340));
  }
}

Future<bool> _email(File file, String subject) async {
  try {
    final r = await Process.run('xdg-email', ['--subject', subject, '--attach', file.path]);
    return r.exitCode == 0;
  } catch (_) {
    return false; // sin xdg-email (xdg-utils)
  }
}

Future<bool> _showInFolder(File file) async {
  try {
    // el administrador de archivos con el PDF marcado (Nautilus, Dolphin, Nemo… lo implementan)
    final r = await Process.run('dbus-send', [
      '--session',
      '--print-reply',
      '--dest=org.freedesktop.FileManager1',
      '--type=method_call',
      '/org/freedesktop/FileManager1',
      'org.freedesktop.FileManager1.ShowItems',
      'array:string:${file.uri}',
      'string:',
    ]);
    if (r.exitCode == 0) return true;
  } catch (_) {
    // sin dbus-send: se prueba abrir la carpeta
  }
  try {
    final r = await Process.run('xdg-open', [file.parent.path]);
    return r.exitCode == 0;
  } catch (_) {
    return false;
  }
}
