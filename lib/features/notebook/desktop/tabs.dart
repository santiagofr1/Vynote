import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/domain/domain.dart';

/// Pestañas de la columna izquierda.
enum SideTab {
  pages('sideTabPages', Symbols.content_copy),
  marked('deskTabMarked', Symbols.bookmark),
  toc('sideTabIndex', Symbols.format_list_bulleted),
  search('deskTabSearch', Symbols.search);

  const SideTab(this.keyName, this.icon);
  final String keyName;
  final IconData icon;

  /// En un lienzo infinito no hay hojas: solo el índice y la búsqueda.
  static List<SideTab> of(Notebook nb) => nb.canvas ? const [toc, search] : values;
}

/// Pestañas del panel de herramientas. [keyName] es el sufijo de la key `ribbon-tab-<keyName>`.
enum ToolTab {
  insert('insert', Symbols.add),
  text('home', Symbols.title),
  draw('draw', Symbols.stylus),
  view('page', Symbols.visibility);

  const ToolTab(this.keyName, this.icon);
  final String keyName;
  final IconData icon;

  /// La pestaña donde está la herramienta [t].
  static ToolTab of(Tool t) => t == Tool.text || t == Tool.title ? text : draw;
}
