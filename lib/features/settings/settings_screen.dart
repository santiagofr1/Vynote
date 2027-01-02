import 'package:material_ui/material_ui.dart';

import '../../core/domain/ports.dart';
import '../../l10n/l10n.dart';
import '../../platform/updates.dart';
import 'settings_sections.dart';

/// Ajustes: idiomas (de la app y de la escritura a mano), actualizaciones y "Acerca de". Se abre desde el menú ⋮ de la
/// biblioteca; nada de esto está dentro del cuaderno. En escritorio las mismas secciones van en `showSettingsDialog`.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.store, required this.updates, required this.onCheckUpdates});

  /// Donde se guardan las preferencias (prefs.json).
  final PrefsSink store;

  /// Las preferencias de actualización (el interruptor las cambia y las guarda).
  final UpdatePrefs updates;

  /// "Buscar actualizaciones" a mano.
  final Future<void> Function() onCheckUpdates;

  Widget _section(BuildContext context, String title) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 20, 20, 6),
    child: Text(
      title,
      style: Theme.of(context).textTheme.titleSmall?.copyWith(color: Theme.of(context).colorScheme.primary),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l.settingsTitle, key: const Key('settingsTitle'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          _section(context, l.settingsSectionLanguage),
          LanguageTiles(store: store),
          if (Updates.platform() != null) ...[
            _section(context, l.settingsSectionUpdates),
            UpdateTiles(store: store, updates: updates, onCheckUpdates: onCheckUpdates),
          ],
          _section(context, l.settingsSectionFonts),
          const FontTiles(),
          _section(context, l.settingsSectionAbout),
          const AboutTiles(),
        ],
      ),
    );
  }
}
