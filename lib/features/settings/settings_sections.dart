import 'dart:async';

import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/domain/ports.dart';
import '../../core/log.dart';
import '../../data/font_library.dart';
import '../../l10n/l10n.dart';
import '../../l10n/language_settings.dart';
import '../../platform/handwriting.dart';
import '../../platform/link_open.dart';
import '../../platform/updates.dart';
import '../../shared/dialogs/dialogs.dart';
import '../editor/panels/font_ui.dart';

const kSourceUrl = 'https://github.com/santiagofr1/Vynote';
const kPrivacyUrl = 'https://github.com/santiagofr1/Vynote/blob/main/PRIVACY.md';

/// Nombre de cada idioma, siempre en su propio idioma (no se traduce).
const kLanguageNames = {'es': 'Español', 'en': 'English', 'pt': 'Português'};

/// Las opciones de idioma y corrector (comparten pantalla y ventana de Ajustes).
class LanguageTiles extends StatelessWidget {
  const LanguageTiles({super.key, required this.store});
  final PrefsSink store;

  /// Diálogo con una opción por idioma (radio). Devuelve el valor elegido o null si se cierra sin elegir.
  Future<String?> _pick(
    BuildContext context,
    String title,
    String current,
    List<(String, String)> options,
    String keyPrefix,
  ) {
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        contentPadding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
        content: SizedBox(
          width: 360,
          child: RadioGroup<String>(
            groupValue: current,
            onChanged: (v) => Navigator.pop(ctx, v),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (value, label) in options)
                  RadioListTile<String>(key: Key('$keyPrefix-$value'), value: value, title: Text(label)),
              ],
            ),
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.l10n.commonCancel))],
      ),
    );
  }

  Future<void> _pickAppLanguage(BuildContext context) async {
    final lang = LanguageScope.of(context, listen: false);
    final v = await _pick(context, context.l10n.settingsAppLanguage, lang.appLanguage, [
      ('system', context.l10n.settingsLanguageSystem),
      for (final e in kLanguageNames.entries) (e.key, e.value),
    ], 'appLang');
    if (v == null) return;
    lang.appLanguage = v;
    await store.savePrefs({'appLanguage': v});
  }

  Future<void> _pickInkLanguage(BuildContext context) async {
    final lang = LanguageScope.of(context, listen: false);
    final v = await _pick(context, context.l10n.settingsInkLanguage, lang.inkLanguage, [
      ('app', context.l10n.settingsInkSameAsApp),
      for (final e in kLanguageNames.entries) (e.key, e.value),
    ], 'inkLang');
    if (v == null) return;
    lang.inkLanguage = v;
    await store.savePrefs({'inkLanguage': v});
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final lang = LanguageScope.of(context);
    final cs = Theme.of(context).colorScheme;
    final appName = lang.appLanguage == 'system' ? l.settingsLanguageSystem : kLanguageNames[lang.appLanguage]!;
    final inkName = lang.inkLanguage == 'app' ? l.settingsInkSameAsApp : kLanguageNames[lang.inkLanguage]!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          key: const Key('settingsAppLanguage'),
          leading: const Icon(Symbols.language, weight: 300),
          title: Text(l.settingsAppLanguage),
          subtitle: Text(appName),
          onTap: () => _pickAppLanguage(context),
        ),
        // sin reconocedor (F-Droid, PC) no hay letra a mano que leer
        if (HandwritingScope.of(context) != null) ...[
          ListTile(
            key: const Key('settingsInkLanguage'),
            leading: const Icon(Symbols.draw, weight: 300),
            title: Text(l.settingsInkLanguage),
            subtitle: Text(inkName),
            onTap: () => _pickInkLanguage(context),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(72, 0, 20, 4),
            child: Text(l.settingsInkHelp, style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
          ),
        ],
        SwitchListTile(
          key: const Key('settingsSpellCheck'),
          secondary: const Icon(Symbols.spellcheck, weight: 300),
          title: Text(l.settingsSpellCheck),
          subtitle: Text(l.settingsSpellCheckHelp),
          value: lang.spellCheck,
          onChanged: (v) {
            lang.spellCheck = v;
            store.savePrefs({'spellCheck': v});
          },
        ),
      ],
    );
  }
}

/// Las opciones de actualización; quien las muestra revisa antes que `Updates.platform()` no sea null.
class UpdateTiles extends StatefulWidget {
  const UpdateTiles({super.key, required this.store, required this.updates, required this.onCheckUpdates});
  final PrefsSink store;
  final UpdatePrefs updates;
  final Future<void> Function() onCheckUpdates;

  @override
  State<UpdateTiles> createState() => _UpdateTilesState();
}

class _UpdateTilesState extends State<UpdateTiles> {
  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          key: const Key('autoUpdates'),
          secondary: const Icon(Symbols.update, weight: 300),
          title: Text(l.settingsAutoUpdates),
          value: widget.updates.auto,
          onChanged: (v) {
            setState(() => widget.updates.auto = v);
            widget.store.savePrefs(widget.updates.toJson());
          },
        ),
        ListTile(
          key: const Key('checkUpdates'),
          leading: const Icon(Symbols.system_update, weight: 300),
          title: Text(l.settingsCheckUpdates),
          onTap: () => unawaited(widget.onCheckUpdates()),
        ),
      ],
    );
  }
}

/// Las fuentes importadas: importar, ver y borrar.
class FontTiles extends StatelessWidget {
  const FontTiles({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: FontLibrary.instance,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
            child: Text(l.settingsFontsHint, style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
          ),
          ListTile(
            key: const Key('settingsFontImport'),
            leading: const Icon(Symbols.upload_file, weight: 300),
            title: Text(l.fontImport),
            onTap: () => unawaited(pickAndImportFont(context)),
          ),
          for (final f in FontLibrary.instance.userFonts)
            ListTile(
              key: Key('settingsFont-${f.id}'),
              title: Text(f.name, style: fontPreviewStyle(f.id)),
              trailing: IconButton(
                key: Key('settingsFontDelete-${f.id}'),
                icon: const Icon(Symbols.delete, weight: 300),
                onPressed: () async {
                  final ok = await confirmDelete(context, l.fontDeleteTitle(f.name), l.fontDeleteBody);
                  if (ok) await FontLibrary.instance.delete(f.id);
                },
              ),
            ),
        ],
      ),
    );
  }
}

/// "Acerca de": versión, código, licencia y privacidad.
class AboutTiles extends StatefulWidget {
  const AboutTiles({super.key});

  @override
  State<AboutTiles> createState() => _AboutTilesState();
}

class _AboutTilesState extends State<AboutTiles> {
  late final Future<String> _version = _loadVersion();

  Future<String> _loadVersion() async {
    try {
      final i = await PackageInfo.fromPlatform();
      return '${i.version} (${i.buildNumber})';
    } catch (_) {
      // sin versión legible se muestra "?"
      return '?';
    }
  }

  Future<void> _open(String url) async {
    try {
      await linkLauncher(Uri.parse(url));
    } catch (e, st) {
      Log.w('settings', 'no se pudo abrir $url', e, st);
    }
  }

  Future<void> _license(String version) async {
    showLicensePage(
      context: context,
      applicationName: 'Vynote',
      applicationVersion: version,
      applicationIcon: Padding(
        padding: const EdgeInsets.all(8),
        child: Icon(Symbols.edit_note, size: 48, weight: 300, color: Theme.of(context).colorScheme.primary),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FutureBuilder<String>(
          future: _version,
          builder: (context, snap) => ListTile(
            leading: const Icon(Symbols.info, weight: 300),
            title: Text(l.settingsVersion),
            subtitle: Text(snap.data ?? '', key: const Key('settingsVersion')),
          ),
        ),
        ListTile(
          key: const Key('settingsSource'),
          leading: const Icon(Symbols.code, weight: 300),
          title: Text(l.settingsSource),
          subtitle: const Text(kSourceUrl),
          onTap: () => _open(kSourceUrl),
        ),
        FutureBuilder<String>(
          future: _version,
          builder: (context, snap) => ListTile(
            key: const Key('settingsLicense'),
            leading: const Icon(Symbols.balance, weight: 300),
            title: Text(l.settingsLicense),
            subtitle: Text(l.settingsLicenseValue),
            onTap: () => _license(snap.data ?? ''),
          ),
        ),
        ListTile(
          key: const Key('settingsPrivacy'),
          leading: const Icon(Symbols.privacy_tip, weight: 300),
          title: Text(l.settingsPrivacy),
          onTap: () => _open(kPrivacyUrl),
        ),
      ],
    );
  }
}
