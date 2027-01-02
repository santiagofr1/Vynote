import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/domain/ports.dart';
import '../../core/theme/appearance.dart';
import '../../l10n/l10n.dart';
import '../../shared/ui/atoms/glass_switch.dart';
import '../../shared/ui/molecules/glass_segmented.dart';
import '../../shared/ui/molecules/option_row.dart';

/// Sección "Apariencia" de la ventana de Ajustes (solo escritorio).
class AppearancePane extends StatelessWidget {
  const AppearancePane({super.key, required this.store, required this.appearance});
  final PrefsSink store;
  final Appearance appearance;

  void _save() => unawaited(store.savePrefs(appearance.toJson()));

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return ListenableBuilder(
      listenable: appearance,
      builder: (context, _) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OptionRow(
              title: l.appearanceTheme,
              control: GlassSegmented<ThemeMode>(
                keyPrefix: 'appearanceTheme',
                value: appearance.themeMode,
                options: [
                  (ThemeMode.system, l.appearanceThemeSystem),
                  (ThemeMode.light, l.appearanceThemeLight),
                  (ThemeMode.dark, l.appearanceThemeDark),
                ],
                onChanged: (v) {
                  appearance.themeMode = v;
                  _save();
                },
              ),
            ),
            OptionRow(
              title: l.appearanceBackground,
              control: GlassSegmented<String>(
                keyPrefix: 'appearancePalette',
                value: appearance.palette,
                options: [
                  ('calma', l.appearancePaletteCalm),
                  ('mar', l.appearancePaletteSea),
                  ('atardecer', l.appearancePaletteSunset),
                  ('bosque', l.appearancePaletteForest),
                  ('gris', l.appearancePaletteGray),
                  (kChangingPalette, l.appearancePaletteChanging),
                ],
                onChanged: (v) {
                  appearance.palette = v;
                  _save();
                },
              ),
            ),
            OptionRow(
              title: l.appearanceMotion,
              help: l.appearanceMotionHelp,
              control: GlassSwitch(
                key: const Key('appearanceMotion'),
                label: l.appearanceMotion,
                value: appearance.motion,
                onChanged: (v) {
                  appearance.motion = v;
                  _save();
                },
              ),
            ),
            OptionRow(
              title: l.appearanceTransparency,
              divider: false,
              control: SizedBox(
                width: 180,
                child: Slider(
                  key: const Key('appearanceGlass'),
                  value: appearance.transparency,
                  onChanged: (v) => appearance.transparency = v,
                  onChangeEnd: (_) => _save(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
