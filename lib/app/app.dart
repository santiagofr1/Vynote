import 'dart:async';
import 'dart:io';

import 'package:dynamic_color/dynamic_color.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme/app_theme.dart';
import '../core/theme/appearance.dart';
import '../core/theme/colors.dart';
import '../core/theme/desktop_theme.dart';
import '../core/theme/glass_style.dart';
import '../core/theme/metrics.dart';
import '../data/storage.dart';
import '../features/library/library_screen.dart';
import '../l10n/l10n.dart';
import '../l10n/language_settings.dart';
import '../platform/handwriting.dart';
import '../platform/handwriting_mlkit.dart' show platformHandwriting;
import '../platform/ink_model_tag.dart';
import '../sync/sync_backend.dart';

class VynoteApp extends StatefulWidget {
  /// [root]: carpeta de datos propia (los tests usan una temporal)
  const VynoteApp({
    super.key,
    this.root,
    this.backend,
    this.syncPoll,
    this.syncDebounce,
    this.handwriting = platformHandwriting,
    this.storageOptions = const StorageOptions(),
  });
  final Directory? root;

  /// Crea el reconocedor de letra a mano (null donde no hay). Los tests pasan uno falso.
  final HandwritingRecognizer? Function() handwriting;

  /// Opciones del almacenamiento (los tests de widgets apagan los isolates).
  final StorageOptions storageOptions;

  /// Sincronización: los tests pasan una falsa (null = Google).
  final SyncBackend? backend;

  /// Tiempos de la sincronización (null = los de siempre; los tests de integración los acortan).
  final Duration? syncPoll, syncDebounce;

  @override
  State<VynoteApp> createState() => _VynoteAppState();
}

class _VynoteAppState extends State<VynoteApp> {
  /// Idioma de la app y de la escritura a mano. La biblioteca los carga de prefs.json al arrancar y la pantalla de
  /// Ajustes los cambia: al cambiar, la app se redibuja sin reiniciar.
  final LanguageSettings _lang = LanguageSettings();

  /// Tema y cristal de la interfaz de escritorio; se carga junto con los idiomas.
  final Appearance _appearance = Appearance();

  /// En escritorio el tema lleva además los colores del cristal; en la tablet queda como está.
  ThemeData _theme(ColorScheme cs) =>
      desktopUi ? desktopTheme(appTheme(cs), GlassStyle.of(cs.brightness, _appearance.transparency)) : appTheme(cs);

  /// El reconocedor de letra a mano de esta app (se crea una vez).
  late final HandwritingRecognizer? _hw = widget.handwriting();

  @override
  void initState() {
    super.initState();
    // baja el modelo de la letra en silencio, después del primer cuadro y sin competir con la carga inicial
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _modelTimer = Timer(const Duration(seconds: 3), () => unawaited(_hw?.ensureModel()));
    });
  }

  Timer? _modelTimer;

  @override
  void dispose() {
    _modelTimer?.cancel();
    _lang.dispose();
    _appearance.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => HandwritingScope(
    recognizer: _hw,
    child: AppearanceScope(
    appearance: _appearance,
    child: LanguageScope(
    settings: _lang,
    child: ListenableBuilder(
      listenable: Listenable.merge([_lang, _appearance]),
      builder: (context, _) => DynamicColorBuilder(
        // colores del sistema (Material You) y modo claro/oscuro del dispositivo
        builder: (light, dark) => MaterialApp(
          title: 'Vynote',
          debugShowCheckedModeBanner: false,
          themeMode: desktopUi ? _appearance.themeMode : ThemeMode.system,
          theme: _theme(ColorScheme.fromSeed(seedColor: light?.primary ?? kAccent)),
          darkTheme: _theme(
            ColorScheme.fromSeed(seedColor: dark?.primary ?? light?.primary ?? kAccent, brightness: Brightness.dark),
          ),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: L.supportedLocales,
          // null = el del sistema
          locale: _lang.locale,
          // el primer idioma del sistema que esté entre es / en / pt (sin mirar la región); si no, inglés
          localeListResolutionCallback: (locales, supported) => resolveAppLocale(locales),
          builder: (context, child) => _LanguageSync(settings: _lang, child: child ?? const SizedBox.shrink()),
          home: Library(
            root: widget.root,
            backend: widget.backend,
            syncPoll: widget.syncPoll,
            syncDebounce: widget.syncDebounce,
            storageOptions: widget.storageOptions,
          ),
        ),
      ),
    ),
    ),
    ),
  );
}

/// Lleva al resto de la app lo que depende del idioma elegido y no se dibuja en pantalla: el modelo de la escritura a
/// mano (con `handwriting`).
class _LanguageSync extends StatefulWidget {
  const _LanguageSync({required this.settings, required this.child});
  final LanguageSettings settings;
  final Widget child;

  @override
  State<_LanguageSync> createState() => _LanguageSyncState();
}

class _LanguageSyncState extends State<_LanguageSync> {
  String? _tag;
  bool _wasLoaded = false;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final hw = HandwritingScope.of(context);
    if (hw != null) {
      final device = WidgetsBinding.instance.platformDispatcher.locale;
      final tag = inkModelTag(widget.settings.effectiveInk(l.localeName), device);
      if (tag != hw.tag) {
        // el primer valor y el que sale de leer las preferencias guardadas no son cambios: no hay nada que borrar
        final changed = _tag != null && _wasLoaded;
        hw.tag = tag;
        if (changed) unawaited(_swapModel(hw, tag));
      }
      _tag = tag;
    }
    _wasLoaded = widget.settings.loaded;
    return widget.child;
  }

  /// Baja el modelo nuevo y, si se pudo, borra los de los otros idiomas (sin conexión se queda con el que había).
  Future<void> _swapModel(HandwritingRecognizer hw, String tag) async {
    if (await hw.ensureModel()) await hw.deleteUnusedModels(tag);
  }
}
