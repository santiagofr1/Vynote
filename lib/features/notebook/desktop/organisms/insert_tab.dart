import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/l10n.dart';
import '../atoms/panel_row.dart';
import '../atoms/panel_section.dart';
import '../desk_actions.dart';

/// Pestaña Insertar: hoja nueva y plantilla, objetos y sonido.
class InsertTab extends StatelessWidget {
  const InsertTab({super.key, required this.a});
  final DeskActions a;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    Widget ins(String v, IconData icon, String name, {bool divider = true}) => PanelRow(
      key: ValueKey('ribbon-insert-$v'),
      icon: icon,
      label: name,
      divider: divider,
      onTap: a.hasDoc ? () => a.insert(v) : null,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PanelSection(
          title: l.deskHeadSheet,
          line: false,
          child: Column(
            children: [
              if (!a.nb.canvas) ins('sheet', Symbols.note_add, l.menuInsertSheet),
              PanelRow(
                key: const ValueKey('ribbon-template'),
                icon: Symbols.palette,
                label: l.deskTemplate,
                divider: false,
                onTap: a.hasDoc ? () => a.more('style') : null,
              ),
            ],
          ),
        ),
        PanelSection(
          title: l.deskHeadObjects,
          child: Column(
            children: [
              ins('sticky', Symbols.sticky_note_2, l.menuInsertSticky),
              ins('image', Symbols.image, l.menuInsertImage),
              ins('pdf', Symbols.picture_as_pdf, l.menuInsertPdf, divider: false),
            ],
          ),
        ),
        PanelSection(
          title: l.deskHeadSound,
          child: Column(
            children: [
              ins('audio', Symbols.music_note, l.menuInsertAudio),
              ins('voice', Symbols.mic, l.deskInsertVoice, divider: false),
            ],
          ),
        ),
      ],
    );
  }
}
