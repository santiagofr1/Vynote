import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/domain.dart';
import '../../core/domain/version.dart';
import '../../core/log.dart';
import '../../core/theme/appearance.dart';
import '../../core/theme/metrics.dart';
import '../../data/font_library.dart';
import '../../data/storage.dart';
import '../../io/import_file.dart';
import '../../io/import_folder.dart';
import '../../io/media_import.dart';
import '../../io/thumbnails.dart';
import '../../l10n/l10n.dart';
import '../../l10n/language_settings.dart';
import '../../platform/updates.dart';
import '../../shared/dialogs/delayed_progress.dart';
import '../../shared/dialogs/dialogs.dart';
import '../../shared/dialogs/update_dialog.dart';
import '../../shared/format.dart';
import '../../shared/widgets/auto_scroller.dart';
import '../../sync/sync_backend.dart';
import '../../sync/sync_controller.dart';
import '../../sync/sync_setup.dart';
import '../export/export_actions.dart';
import '../export/pdf_progress.dart';
import '../notebook/menus.dart';
import '../notebook/notebook_screen.dart';
import '../settings/settings_dialog.dart';
import '../settings/settings_screen.dart';
import 'desktop/organisms/covers.dart';
import 'desktop/organisms/list.dart';
import 'desktop/organisms/preview.dart';
import 'desktop/organisms/side_panel.dart';
import 'desktop/organisms/title.dart';
import 'desktop/organisms/top_bar.dart';
import 'desktop/templates/library_layout.dart';
import 'folder_import_dialog.dart';
import 'library_drag.dart';
import 'library_grids.dart';
import 'library_header.dart';
import 'move_dialog.dart';
import 'options_menu.dart';
import 'sync_sheet.dart';
import 'trash_screen.dart';

part 'library_actions.dart';
part 'library_desktop.dart';
part 'library_export.dart';
part 'library_updates.dart';

/// Biblioteca: las carpetas y los cuadernos de la carpeta actual (con su miniatura),
/// o los resultados de la búsqueda en todas las carpetas.
class Library extends StatefulWidget {
  const Library({
    super.key,
    this.root,
    this.backend,
    this.syncPoll,
    this.syncDebounce,
    this.storageOptions = const StorageOptions(),
  });
  final Directory? root;

  /// Opciones del almacenamiento (los tests de widgets apagan los isolates).
  final StorageOptions storageOptions;

  /// Cómo se conecta la sincronización (los tests pasan uno falso; null = Google).
  final SyncBackend? backend;

  /// Cada cuánto consulta la nube con la app en primer plano, y cuánto espera tras el último guardado (null = por defecto).
  final Duration? syncPoll, syncDebounce;
  @override
  State<Library> createState() => _LibraryState();
}

class _LibraryState extends State<Library> with WidgetsBindingObserver {
  late final store = Storage(root: widget.root, options: widget.storageOptions);
  final tools = ToolState();
  NotesIndex? index;
  UpdatePrefs updPrefs = UpdatePrefs();
  final thumbs = <String, NotebookDoc>{}; // primera hoja de cada cuaderno
  String? pressed; // cuaderno o carpeta mantenido (resaltado)
  String? current; // carpeta abierta (null = inicio)
  final searchCtl = TextEditingController();
  final scroll = ScrollController();
  final _scrollKey = GlobalKey();
  late final auto = AutoScroller(scroll, _scrollKey); // scroll automático al arrastrar cerca de los bordes
  String query = '';

  // Biblioteca de escritorio (ver library_desktop.dart)
  String? deskFilter; // 'fav' | 'recent' | null: vista filtrada de todos los cuadernos
  String? deskSel; // id del cuaderno o carpeta seleccionado en la lista
  final deskExpanded = <String>{}; // carpetas desplegadas en el árbol
  var deskColumns = (1, 1); // columnas de carpetas y de cuadernos en portadas
  int deskTrash = 0; // cuadernos en la papelera
  final deskFocus = FocusNode(debugLabel: 'bibliotecaEscritorio'); // atajos de teclado
  final searchFocus = FocusNode(debugLabel: 'buscador');
  late final thumbnails = Thumbnails(store);
  late final syncSetup = SyncSetup(store, backend: widget.backend);
  late final SyncController sync =
      syncSetup.create(poll: widget.syncPoll, debounce: widget.syncDebounce)
        ..busyNotebooks = (() => {?_openId})
        ..onSynced = ((_) => _reloadAfterSync());
  String? _openId; // cuaderno abierto en el editor: la sincronización solo le sube lo guardado, no le escribe
  bool _staleAfterSync = false; // bajó algo mientras había un cuaderno abierto: al cerrarlo se vuelve a leer todo

  bool get searching => query.trim().isNotEmpty;

  @override
  void dispose() {
    _menu.close();
    WidgetsBinding.instance.removeObserver(this);
    store.onSaved = null;
    sync.dispose();
    searchCtl.dispose();
    deskFocus.dispose();
    searchFocus.dispose();
    auto.stop();
    scroll.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  // primer plano: sincroniza ya y consulta cada tanto; segundo plano: sin consultas (ver SyncController)
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      sync.setForeground(SyncController.isForegroundState(state, desktop: !Platform.isAndroid && !Platform.isIOS));

  Future<void> _load() async {
    await store.init();
    try {
      await FontLibrary.instance.init(store.dir);
    } catch (e, st) {
      Log.w('fuentes', 'no se pudo abrir la biblioteca de fuentes', e, st); // la app sigue con las de fábrica
    }
    store.onSaved = (_) => sync.notifySaved();
    final prefs = await store.loadPrefs();
    if (mounted) {
      final lang = LanguageScope.maybeOf(context);
      lang?.persist = store.savePrefs; // la lista de palabras ignoradas del corrector se guarda sola
      lang?.load(prefs);
      AppearanceScope.maybeOf(context)?.load(prefs);
    }
    syncSetup.setupBackground(sync, prefs, onChanged: () => unawaited(_reloadAfterSync()));
    try {
      tools.load(prefs);
    } catch (_) {
      // ajustes ilegibles: se queda con los de fábrica, la biblioteca tiene que cargar igual
    }
    updPrefs = UpdatePrefs.from(prefs);
    final idx = await store.loadIndex(
      sampleName: mounted ? context.l10n.librarySampleNotebook : 'Mi cuaderno',
      recoveredName: mounted ? context.l10n.libraryRecoveredNotebook : null,
    );
    setState(() => index = idx);
    unawaited(
      store.purgeTrash().then((_) => _countTrash(), onError: (Object e) => Log.w('trash', 'no se pudo purgar la papelera', e)),
    );
    unawaited(sync.init());
    WidgetsBinding.instance.addPostFrameCallback((_) => _autoUpdateCheck());
    for (final nb in [...idx.notebooks]) {
      final t = await store.loadSheetDoc(nb, 0);
      if (!mounted) return;
      if (t != null) setState(() => thumbs[nb.id] = t);
    }
  }

  /// Cuenta la papelera para el panel lateral de escritorio.
  Future<void> _countTrash() async {
    if (!desktopUi) return;
    try {
      final n = (await store.listTrash()).length;
      if (mounted && n != deskTrash) setState(() => deskTrash = n);
    } catch (e) {
      Log.w('trash', 'no se pudo leer la papelera', e);
    }
  }

  /// La sincronización bajó cosas: se vuelve a leer el índice (si no hay un cuaderno abierto, que lo tiene en memoria).
  Future<void> _reloadAfterSync() async {
    if (!mounted) return;
    try {
      await FontLibrary.instance.refresh(); // pueden haber bajado fuentes nuevas
    } catch (e, st) {
      Log.w('fuentes', 'no se pudo actualizar la biblioteca de fuentes', e, st);
    }
    if (_openId != null) {
      _staleAfterSync = true;
      return;
    }
    _staleAfterSync = false;
    unawaited(_countTrash());
    if (!mounted) return;
    final idx = await store.loadIndex(recoveredName: context.l10n.libraryRecoveredNotebook);
    if (!mounted || _openId != null) return;
    setState(() {
      index = idx;
      thumbs.removeWhere((id, _) => !idx.notebooks.any((n) => n.id == id));
    });
    for (final nb in [...idx.notebooks]) {
      final t = await store.loadSheetDoc(nb, 0);
      if (!mounted) return;
      if (t != null) setState(() => thumbs[nb.id] = t);
    }
  }

  /// Menú ⋮: sincronización con Google Drive y Ajustes. En escritorio abre directo la ventana de Ajustes (la papelera
  /// está en el árbol).
  Future<void> _settings() async {
    if (desktopUi) {
      await showSettingsDialog(
        context,
        store: store,
        updates: updPrefs,
        onCheckUpdates: manualUpdateCheck,
        onSync: () => unawaited(_openSyncSheet()),
      );
      return;
    }
    final pick = await showSafeSheet<String>(
      context,
      (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              key: const Key('syncMenu'),
              leading: const Icon(Symbols.cloud_sync, weight: 300),
              title: Text(ctx.l10n.syncTitle),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              onTap: () => Navigator.pop(ctx, 'sync'),
            ),
            ListTile(
              key: const Key('trashMenu'),
              leading: const Icon(Symbols.delete, weight: 300),
              title: Text(ctx.l10n.trashTitle),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              onTap: () => Navigator.pop(ctx, 'trash'),
            ),
            ListTile(
              key: const Key('settingsMenu'),
              leading: const Icon(Symbols.settings, weight: 300),
              title: Text(ctx.l10n.settingsTitle),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              onTap: () => Navigator.pop(ctx, 'settings'),
            ),
          ],
        ),
      ),
    );
    if (pick == 'sync' && mounted) await _openSyncSheet();
    if (pick == 'trash' && mounted) await _openTrash();
    if (pick == 'settings' && mounted) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => SettingsScreen(store: store, updates: updPrefs, onCheckUpdates: manualUpdateCheck),
        ),
      );
    }
  }

  /// La papelera de cuadernos; al volver se relee el índice (se pudo restaurar alguno).
  Future<void> _openTrash() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => TrashScreen(store: store, index: index!)),
    );
    if (mounted) await _reloadAfterSync();
  }

  /// favoritos primero; después los más recientes
  List<Notebook> _sorted(List<Notebook> list) =>
      [...list]..sort((a, b) => a.favorite != b.favorite ? (a.favorite ? -1 : 1) : b.updated.compareTo(a.updated));

  Future<void> _openSyncSheet() => showSafeSheet<void>(
    context,
    (ctx) => SyncSheet(sync: sync, missing: syncSetup.missingConfig),
  );

  /// Pide el PIN de un cuaderno bloqueado (true si no tiene PIN o si se escribió bien). Todo lo que saca el contenido de un
  /// cuaderno bloqueado (abrir, duplicar, exportar) tiene que pasar por acá.
  Future<bool> _unlock(Notebook nb) async {
    if (nb.pin == null) return true;
    final p = await askPin(context, nb.name, subtitle: context.l10n.libraryLockedNotebook);
    if (p == null || !mounted) return false;
    if (hashPin(p) != nb.pin) {
      snack(context, context.l10n.libraryWrongPin);
      return false;
    }
    return true;
  }

  Future<void> _open(Notebook nb, {bool askedPin = false}) async {
    if (!askedPin && !await _unlock(nb)) return;
    if (!mounted) return;
    _openId = nb.id;
    final result = await Navigator.of(context).push<Object?>(
      PageRouteBuilder<Object?>(
        transitionDuration: const Duration(milliseconds: 320),
        reverseTransitionDuration: const Duration(milliseconds: 240),
        pageBuilder: (_, _, _) =>
            NotebookScreen(
              store: store,
              index: index!,
              nb: nb,
              tools: tools,
              sync: sync,
              onOpenSync: _openSyncSheet,
              onOpenSettings: desktopUi ? _settings : null,
            ),
        transitionsBuilder: (_, a, _, child) {
          final c = CurvedAnimation(parent: a, curve: Curves.easeOutQuart);
          return FadeTransition(
            opacity: c,
            child: ScaleTransition(scale: Tween(begin: .96, end: 1.0).animate(c), child: child),
          );
        },
      ),
    );
    // volvió: se guardó todo; refrescar miniatura y orden, y sincronizar el cuaderno que se cerró
    _openId = null;
    if (!mounted) return;
    if (result == 'refresh') {
      // "Actualizar" (aviso de cambios de otro dispositivo): ya está guardado y cerrado; se baja y se vuelve a abrir
      await sync.syncNow(
        manual: true,
      ); // una pasada con el cuaderno ya cerrado (no espera a que se acabe toda la racha)
      await _reloadAfterSync();
      final again = index?.notebooks.where((n) => n.id == nb.id).firstOrNull;
      if (mounted && again != null) {
        // vuelve a la misma hoja que se estaba viendo (el índice que bajó de la nube trae la última hoja del otro dispositivo)
        if (again.activeSection.id == nb.activeSection.id) again.last = nb.last;
        return _open(again, askedPin: true);
      }
      if (!mounted) return;
    }
    unawaited(sync.syncNow());
    if (_staleAfterSync) unawaited(_reloadAfterSync());
    if (!index!.notebooks.contains(nb)) {
      unawaited(_countTrash());
      setState(() => thumbs.remove(nb.id)); // lo borraron desde adentro
      snack(context, context.l10n.libraryNotebookDeleted);
      return;
    }
    setState(() {});
    final t = await store.loadSheetDoc(nb, 0);
    if (mounted && t != null) setState(() => thumbs[nb.id] = t);
    // un link llevó a otro cuaderno: se abre como si se hubiera tocado su tarjeta (con su PIN si está bloqueado)
    if (result is String && result.startsWith('open:') && mounted) {
      final id = result.substring(5);
      final target = index!.notebooks.where((n) => n.id == id).firstOrNull;
      if (target == null) {
        snack(context, context.l10n.libraryNotebookGone);
      } else {
        return _open(target);
      }
    }
  }

  /// "+": cuaderno o carpeta nuevos, en la carpeta actual
  Future<void> _new() async {
    final v = await showSafeSheet<String>(
      context,
      (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (key, icon, label) in [
                ('newNotebook', Symbols.note_add, ctx.l10n.libraryNewNotebook),
                ('newFolder', Symbols.create_new_folder, ctx.l10n.libraryNewFolder),
                ('importNotebook', Symbols.upload_file, ctx.l10n.libraryImportNotebook),
                ('importFolder', Symbols.folder_zip, ctx.l10n.libraryImportFolder),
              ])
                ListTile(
                  key: Key(key),
                  leading: Icon(icon, weight: 300),
                  title: Text(label),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  onTap: () => Navigator.pop(ctx, key),
                ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    if (v == 'newNotebook') await _createNotebook();
    if (v == 'newFolder') await _createFolder();
    if (v == 'importNotebook') await importFile();
    if (v == 'importFolder') await importFolder();
  }

  void _goTo(String? folder) => setState(() {
    current = folder;
    deskFilter = null;
    deskSel = null;
    deskExpanded.addAll([...?index?.pathOf(folder).map((f) => f.id)]); // el árbol se abre hasta la carpeta
    searchCtl.clear();
    query = '';
  });

  /// mantener apretada una carpeta: opciones
  Future<void> _folderOptions(BuildContext card, Folder f) async {
    unawaited(HapticFeedback.mediumImpact());
    setState(() => pressed = f.id);
    final v = await _optionsMenu(card, f.name, [
      (Symbols.edit, context.l10n.libraryOptRename, 'rename', null),
      (Symbols.drive_file_move, context.l10n.libraryOptMove, 'move', 'moveTo'),
      (Symbols.ios_share, context.l10n.libraryOptExport, 'export', 'exportFolder'),
      (Symbols.delete, context.l10n.libraryOptDelete, 'delete', null),
    ]);
    if (!mounted) return;
    setState(() => pressed = null);
    switch (v) {
      case 'export':
        unawaited(_exportFolder(f));
      case 'rename':
        unawaited(_renameFolder(f));
      case 'move':
        unawaited(_moveFolder(f));
      case 'delete':
        unawaited(_deleteFolder(f));
    }
  }

  final _menu = OptionsMenu();

  void _closeMenu() => _menu.close();

  Future<String?> _optionsMenu(BuildContext card, String title, List<MenuItem> items) {
    final r = _menu.show(context, card, title, items);
    setState(() {}); // el PopScope se entera de que hay menú
    return r;
  }

  /// mantener apretado un cuaderno: opciones
  Future<void> _options(BuildContext card, Notebook nb) async {
    unawaited(HapticFeedback.mediumImpact());
    setState(() => pressed = nb.id);
    final v = await _optionsMenu(card, nb.name, [
      (Symbols.open_in_new, context.l10n.libraryOptOpen, 'open', null),
      (Symbols.edit, context.l10n.libraryOptRename, 'rename', null),
      (
        Symbols.star,
        nb.favorite ? context.l10n.menuMoreFavoriteRemove : context.l10n.libraryOptFavoriteAdd,
        'fav',
        'favoriteToggle',
      ),
      (Symbols.drive_file_move, context.l10n.libraryOptMove, 'move', 'moveTo'),
      (Symbols.content_copy, context.l10n.libraryOptDuplicate, 'dup', null),
      (Symbols.ios_share, context.l10n.libraryOptExport, 'export', 'exportNotebook'),
      (Symbols.delete, context.l10n.libraryOptDelete, 'delete', null),
    ]);
    if (!mounted) return;
    setState(() => pressed = null);
    switch (v) {
      case 'export':
        unawaited(_export(nb));
      case 'open':
        unawaited(_open(nb));
      case 'fav':
        unawaited(_toggleFavorite(nb));
      case 'rename':
        unawaited(_rename(nb));
      case 'move':
        unawaited(_moveNotebook(nb));
      case 'dup':
        unawaited(_duplicate(nb));
      case 'delete':
        unawaited(_delete(nb));
    }
  }

  /// `setState` para las extensiones de los archivos `library_*.dart` (desde ahí `setState` está protegido).
  void _set(VoidCallback fn) => setState(fn);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final idx = index;
    final hits = idx != null && searching ? idx.search(query) : null;
    final folders = idx == null ? <Folder>[] : (hits?.folders ?? idx.childrenOf(current));
    final nbs = idx == null ? <Notebook>[] : _sorted(hits?.notebooks ?? idx.notebooksIn(current));
    return PopScope(
      // atrás: primero cierra la búsqueda, después sube una carpeta, y recién al final sale
      canPop: current == null && !searching && !_menu.isOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_menu.isOpen) {
          _closeMenu(); // atrás con el menú abierto: solo lo cierra
          setState(() {});
          return;
        }
        if (searching) {
          _goTo(current);
        } else {
          _goTo(idx?.folderById(current)?.parent);
        }
      },
      child: desktopUi && idx != null
          ? _desktopScaffold(idx)
          : Scaffold(
            backgroundColor: cs.surfaceContainerLow,
            floatingActionButton: idx == null
                ? null
                : FloatingActionButton.extended(
                    key: const Key('new'),
                    onPressed: _new,
                    icon: const Icon(Symbols.add, weight: 400),
                    label: Text(context.l10n.libraryNew),
                  ),
            body: idx == null
                ? const Center(child: CircularProgressIndicator())
                : CustomScrollView(
                    key: _scrollKey,
                    controller: scroll,
                    slivers: [
                      SliverSafeArea(
                        bottom: false,
                        sliver: SliverPadding(
                          padding: const EdgeInsets.fromLTRB(28, 20, 28, 8),
                          sliver: SliverToBoxAdapter(
                            child: LibraryHeader(
                              index: idx,
                              current: current,
                              searching: searching,
                              query: query,
                              searchCtl: searchCtl,
                              sync: sync,
                              onOpenSync: _openSyncSheet,
                              onMenu: _settings,
                              onGoTo: _goTo,
                              onQuery: (v) => setState(() => query = v),
                              onClearQuery: () => setState(() {
                                searchCtl.clear();
                                query = '';
                              }),
                              onDrop: _drop,
                            ),
                          ),
                        ),
                      ),
                      if (folders.isEmpty && nbs.isEmpty) LibraryEmpty(searching: searching, inFolder: current != null),
                      if (folders.isNotEmpty)
                        LibraryFolderGrid(
                          folders: folders,
                          index: idx,
                          searching: searching,
                          pressed: pressed,
                          auto: auto,
                          onOpen: _goTo,
                          onDrop: _drop,
                          onHold: _folderOptions,
                          onHoldCancel: _closeMenu,
                        ),
                      if (nbs.isNotEmpty)
                        LibraryNotebookGrid(
                          notebooks: nbs,
                          index: idx,
                          source: thumbnails,
                          thumbs: thumbs,
                          searching: searching,
                          pressed: pressed,
                          auto: auto,
                          onOpen: _open,
                          onHold: _options,
                          onHoldCancel: _closeMenu,
                        ),
                    ],
                  ),
          ),
    );
  }
}
