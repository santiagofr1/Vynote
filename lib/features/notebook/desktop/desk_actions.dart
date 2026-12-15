import 'package:material_ui/material_ui.dart';

import '../../../core/domain/domain.dart';
import '../../editor/page_editor/page_editor.dart';

/// Lo que la interfaz de escritorio (menú, cinta) le pide a la pantalla del cuaderno. Son los mismos valores que
/// reciben `runInsert` y `runMore`; así los widgets no conocen el estado de la pantalla.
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
    required this.newSection,
    required this.find,
    required this.shortcuts,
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
  final VoidCallback bookmark, toggleSide, newSection, find, shortcuts, leave;
}
