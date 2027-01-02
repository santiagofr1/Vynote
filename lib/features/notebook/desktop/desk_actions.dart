import 'package:material_ui/material_ui.dart';

import '../../../core/domain/domain.dart';
import '../../editor/page_editor/page_editor.dart';

/// Lo que la interfaz de escritorio (menú, panel de herramientas) le pide a la pantalla del cuaderno. [insert] y [more]
/// reciben los mismos valores que `runInsert` y `runMore`; así los widgets no conocen el estado de la pantalla.
class DeskActions {
  const DeskActions({
    required this.nb,
    required this.editor,
    required this.hasDoc,
    required this.bookmarked,
    required this.sideOpen,
    required this.insert,
    required this.more,
    required this.sections,
    required this.bookmark,
    required this.toggleSide,
    required this.find,
    required this.shortcuts,
    required this.spellCheck,
    required this.leave,
  });
  final Notebook nb;

  /// El editor de la hoja (null mientras carga el documento).
  final PageEditorState? Function() editor;
  final bool hasDoc;
  final bool Function() bookmarked, sideOpen;
  final void Function(String) insert, more;

  /// Lista de secciones anclada al botón (global).
  final void Function(Rect) sections;
  final ValueChanged<bool> spellCheck;
  final VoidCallback bookmark, toggleSide, find, shortcuts, leave;
}
