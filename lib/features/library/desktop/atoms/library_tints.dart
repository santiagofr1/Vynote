import 'package:material_ui/material_ui.dart';

import '../../../../core/domain/domain.dart';

/// Colores de los lomos de los cuadernos (no tienen color propio: sale del id, siempre el mismo).
const _covers = [
  Color(0xFF3B6EA8),
  Color(0xFFA0604F),
  Color(0xFF4D7F62),
  Color(0xFF7161A0),
  Color(0xFF9A7B35),
  Color(0xFF3F7F86),
];
const _folders = [
  Color(0xFF0F8FD6),
  Color(0xFFD9822B),
  Color(0xFF7161A0),
  Color(0xFF2E9E6B),
  Color(0xFFC4556B),
  Color(0xFF3F7F86),
];

int _hash(String id) => id.codeUnits.fold(0, (h, c) => (h * 31 + c) & 0x3fffffff);

Color notebookTint(String id) => _covers[_hash(id) % _covers.length];

/// El de la carpeta, o uno de la paleta si no tiene.
Color folderTint(Folder f) => f.color != null ? parseColor(f.color!) : _folders[_hash(f.id) % _folders.length];
