import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/l10n.dart';
import '../../../../shared/ui/atoms/glass_pill_button.dart';

/// "Nuevo": cuaderno, carpeta e importar, en un menú.
class NewButton extends StatelessWidget {
  const NewButton({
    super.key,
    required this.onNotebook,
    required this.onFolder,
    required this.onImport,
    required this.onImportFolder,
  });
  final VoidCallback onNotebook, onFolder, onImport, onImportFolder;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    Widget item(String key, IconData icon, String label, VoidCallback onTap, [String? shortcut]) => MenuItemButton(
      key: Key(key),
      leadingIcon: Icon(icon, size: 18, weight: 300),
      trailingIcon: shortcut == null ? null : Text(shortcut, style: const TextStyle(fontSize: 11)),
      onPressed: onTap,
      child: Text(label),
    );
    return MenuAnchor(
      menuChildren: [
        item('deskLibNewNotebook', Symbols.note_add, l.deskLibNewNotebook, onNotebook, 'Ctrl+N'),
        item('deskLibNewFolder', Symbols.create_new_folder, l.deskLibNewFolder, onFolder, 'Ctrl+Shift+N'),
        item('deskLibImport', Symbols.upload_file, l.libraryImportNotebook, onImport),
        item('deskLibImportFolder', Symbols.folder_zip, l.libraryImportFolder, onImportFolder),
      ],
      builder: (context, menu, _) => GlassPillButton(
        key: const Key('deskLibNew'),
        icon: Symbols.add,
        label: l.deskLibNew,
        onPressed: () => menu.isOpen ? menu.close() : menu.open(),
      ),
    );
  }
}
