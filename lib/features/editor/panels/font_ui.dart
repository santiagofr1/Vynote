import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/domain/domain.dart';
import '../../../data/font_library.dart';
import '../../../l10n/l10n.dart';

/// Lo que usan las dos barras de formato (la de la tablet y la cinta de la PC) y Ajustes para las fuentes.

/// Reemplaza al selector de archivos en los tests: devuelve los bytes de la fuente (o null = se canceló).
Future<Uint8List?> Function()? debugPickFontBytes;

/// Nombre que se ve de la fuente [id]: null es la automática; una importada que no está cargada en este dispositivo
/// (llegó en un texto sincronizado, pero no su archivo) es "no disponible".
String fontLabel(BuildContext c, String? id) {
  if (id == null) return c.l10n.fontAuto;
  final b = builtinFont(id);
  if (b != null) return b.name;
  for (final f in FontLibrary.instance.userFonts) {
    if (f.id == id) return f.name;
  }
  return c.l10n.fontMissing;
}

/// Estilo para escribir el nombre de la fuente [id] con ella misma (null = el de siempre).
TextStyle? fontPreviewStyle(String? id) => id == null ? null : TextStyle(fontFamily: fontFamilyOf(id));

/// Deja elegir un archivo de fuente (TTF / OTF) y lo importa; devuelve su id, o null si se canceló o no sirvió (en ese
/// caso avisa con un SnackBar).
Future<String?> pickAndImportFont(BuildContext context) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final failed = context.l10n.fontImportError;
  final Uint8List? bytes;
  final pick = debugPickFontBytes;
  if (pick != null) {
    bytes = await pick();
  } else {
    final r = await FilePicker.pickFiles(type: FileType.any);
    final f = r.isEmpty ? null : r.first;
    if (f == null) return null;
    final p = f.path;
    bytes = p == null ? null : await File(p).readAsBytes();
  }
  if (bytes == null) return null;
  try {
    return (await FontLibrary.instance.importBytes(bytes)).id;
  } on FontImportException {
    messenger?.showSnackBar(SnackBar(content: Text(failed)));
    return null;
  }
}
