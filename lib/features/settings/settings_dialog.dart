import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/ports.dart';
import '../../core/theme/appearance.dart';
import '../../l10n/l10n.dart';
import '../../platform/updates.dart';
import '../../shared/ui/organisms/side_nav_window.dart';
import 'appearance_pane.dart';
import 'settings_sections.dart';

/// Ajustes en escritorio: una ventana sobre la biblioteca. Se cierra con la X, con Esc o tocando afuera.
Future<void> showSettingsDialog(
  BuildContext context, {
  required PrefsSink store,
  required UpdatePrefs updates,
  required Future<void> Function() onCheckUpdates,
  required VoidCallback onSync,
}) {
  final appearance = AppearanceScope.maybeOf(context);
  return showDialog<void>(
    context: context,
    barrierColor: const Color(0x4714161C),
    builder: (ctx) {
      final l = ctx.l10n;
      return SideNavWindow(
        title: l.settingsTitle,
        titleKey: const Key('settingsTitle'),
        navKeyPrefix: 'settingsNav',
        closeKey: const Key('settingsClose'),
        closeTooltip: l.commonClose,
        onClose: () => Navigator.pop(ctx),
        sections: [
          if (appearance != null)
            (
              id: 'appearance',
              icon: Symbols.contrast,
              label: l.settingsSectionAppearance,
              body: AppearancePane(store: store, appearance: appearance),
            ),
          (
            id: 'sync',
            icon: Symbols.sync,
            label: l.settingsSectionSync,
            body: ListTile(
              key: const Key('settingsSync'),
              leading: const Icon(Symbols.cloud_sync, weight: 300),
              title: Text(l.syncTitle),
              trailing: const Icon(Symbols.chevron_right, weight: 300),
              onTap: onSync,
            ),
          ),
          (id: 'language', icon: Symbols.language, label: l.settingsSectionLanguage, body: LanguageTiles(store: store)),
          (id: 'fonts', icon: Symbols.text_fields, label: l.settingsSectionFonts, body: const FontTiles()),
          if (Updates.platform() != null)
            (
              id: 'updates',
              icon: Symbols.download,
              label: l.settingsSectionUpdates,
              body: UpdateTiles(store: store, updates: updates, onCheckUpdates: onCheckUpdates),
            ),
          (id: 'about', icon: Symbols.info, label: l.settingsSectionAbout, body: const AboutTiles()),
        ],
      );
    },
  );
}
