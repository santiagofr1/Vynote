import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/domain/domain.dart';
import '../../../../data/font_library.dart';
import '../../../../l10n/l10n.dart';
import '../../../editor/panels/font_ui.dart';
import '../../../editor/tools/text_blocks.dart';
import '../atoms/drop_box.dart';
import '../atoms/menu_option.dart';
import 'format_menu.dart';

/// Fuente del bloque con foco: automática, las incluidas, las importadas e importar.
class FontMenu extends StatelessWidget {
  const FontMenu({super.key, required this.fields});
  final TextFields? fields;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ed = fields?.target;
    final cur = ed?.currentFont;
    return ListenableBuilder(
      listenable: FontLibrary.instance,
      builder: (context, _) => FormatMenu(
        button: (open) => DropBox(
          key: const ValueKey('ribbon-fmt-font'),
          text: ed != null && ed.mixedFont ? '' : fontLabel(context, cur),
          tooltip: l.formatFont,
          style: fontPreviewStyle(cur),
          onTap: ed == null ? null : open,
        ),
        items: (close) => [
          MenuOption(
            key: const Key('fmt-font-auto'),
            label: l.fontAuto,
            selected: cur == null,
            onTap: () {
              close();
              ed?.setFont(null);
            },
          ),
          for (final f in [
            ...kBuiltinFonts.map((b) => (b.id, b.name)),
            ...FontLibrary.instance.userFonts.map((u) => (u.id, u.name)),
          ])
            MenuOption(
              key: Key('fmt-font-${f.$1}'),
              label: f.$2,
              selected: cur == f.$1,
              style: fontPreviewStyle(f.$1),
              onTap: () {
                close();
                ed?.setFont(f.$1);
              },
            ),
          MenuOption(
            key: const Key('fmt-font-import'),
            label: l.fontImport,
            selected: false,
            icon: Symbols.upload_file,
            onTap: () async {
              close();
              final target = ed; // el editor puede cambiar mientras se elige el archivo
              final id = await pickAndImportFont(context);
              if (id != null && context.mounted && fields?.target == target) target?.setFont(id);
            },
          ),
        ],
      ),
    );
  }
}
