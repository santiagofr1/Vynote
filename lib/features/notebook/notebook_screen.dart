import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/domain/domain.dart';
import '../../core/domain/ports.dart';
import '../../core/theme/metrics.dart';
import '../../io/export.dart';
import '../../io/media_import.dart';
import '../../io/templates.dart';
import '../../io/thumbnails.dart';
import '../../l10n/l10n.dart';
import '../../l10n/language_settings.dart';
import '../../platform/desktop_window.dart';
import '../../platform/link_open.dart';
import '../../platform/voice_recorder.dart';
import '../../shared/dialogs/delayed_progress.dart';
import '../../shared/dialogs/dialogs.dart';
import '../../shared/dialogs/shortcuts_dialog.dart';
import '../../shared/widgets/mind_map_export.dart';
import '../../sync/sync_controller.dart';
import '../editor/page_editor/page_editor.dart';
import '../editor/panels/toolbar_customize_dialog.dart';
import '../editor/tools/history.dart';
import '../export/export_actions.dart';
import '../export/pdf_progress.dart';
import '../export/share_desktop.dart';
import 'desktop/desk_actions.dart';
import 'desktop/molecules/section_tabs.dart';
import 'desktop/molecules/sheet_card.dart';
import 'desktop/molecules/sheet_context_menu.dart';
import 'desktop/organisms/index_tree.dart';
import 'desktop/organisms/search_tab.dart';
import 'desktop/organisms/sheets_list.dart';
import 'desktop/organisms/side_column.dart';
import 'desktop/organisms/status_bar.dart';
import 'desktop/organisms/tool_panel.dart';
import 'desktop/organisms/top_bar.dart';
import 'desktop/tabs.dart';
import 'desktop/templates/notebook_layout.dart';
import 'index_panel.dart';
import 'live_apply.dart';
import 'menus.dart';
import 'notebook_title.dart';
import 'notebook_top_bar.dart';
import 'pages_panel.dart';
import 'recording_indicator.dart';
import 'remote_banner.dart';
import 'search.dart';
import 'sections_menu.dart';
import 'style_dialog.dart';
import 'thumb_cache.dart';

part 'desktop_layout.dart';
part 'export_actions.dart';
part 'insert_actions.dart';
part 'menu_actions.dart';
part 'navigation_actions.dart';
part 'section_actions.dart';
part 'sheet_actions.dart';
part 'voice_actions.dart';

/// Un cuaderno abierto: barra de arriba, panel de hojas y el editor con toda la tira de hojas.
/// Guarda un rato después de cada cambio (solo las hojas que cambiaron), al salir y cuando la app pasa a segundo plano.
class NotebookScreen extends StatefulWidget {
  final NotebookStore store;
  final NotesIndex index;
  final Notebook nb;
  final ToolState tools;

  /// La sincronización (para el indicador y el aviso de cambios de otro dispositivo) y cómo abrir su hoja. Opcionales.
  final SyncController? sync;
  final VoidCallback? onOpenSync;

  /// Ajustes (engranaje de la barra de escritorio). Opcional.
  final VoidCallback? onOpenSettings;
  const NotebookScreen({
    super.key,
    required this.store,
    required this.index,
    required this.nb,
    required this.tools,
    this.sync,
    this.onOpenSync,
    this.onOpenSettings,
  });
  @override
  State<NotebookScreen> createState() => NotebookScreenState();
}

class NotebookScreenState extends State<NotebookScreen> with WidgetsBindingObserver, LiveNotebookOps {
  NotebookStore get store => widget.store;
  Notebook get nb => widget.nb;
  @override
  final editorKey = GlobalKey<PageEditorState>();
  NotebookDoc? doc; // null mientras se lee del disco
  Timer? _saveTimer, _prefsTimer;
  bool _dirty = false, _indexDirty = false, _deleted = false;

  /// La grabación de voz en curso: vive acá (no en un diálogo), así se puede seguir escribiendo mientras graba.
  late final recorder = VoiceRecorder(store);

  // vista
  bool panel = false; // panel de hojas
  bool indexOpen = false; // panel del índice (a la derecha)
  bool reading = false; // modo lectura
  bool fullscreen = false;
  bool onlyBookmarks = false;

  // escritorio: columna izquierda y panel de herramientas; no se guardan
  bool sideOpen = true;
  late SideTab sideTab = nb.canvas ? SideTab.toc : SideTab.pages;
  final toolTab = ValueNotifier(ToolTab.text);
  final _collapsed = <String>{}; // títulos del índice plegados
  final searchFocus = FocusNode();

  // búsqueda
  bool searching = false;
  final searchCtrl = TextEditingController();
  List<SearchHit> hits = [];
  Timer? _searchTimer;
  int _searchGen = 0; // la búsqueda más nueva gana (leer de disco puede tardar)
  late final thumbs = SheetThumbCache(Thumbnails(store)); // miniaturas de las hojas sin cargar (panel)

  /// Hoja que se está viendo (la actualiza el editor al scrollear).
  @override
  final sheetNotifier = ValueNotifier(0);
  final _liveVersion = ValueNotifier(0); // cambió algo en la hoja abierta
  final _structure = ValueNotifier(0); // cambió el orden, la cantidad o el estilo de las hojas
  final _headings = ValueNotifier(0); // cambiaron los títulos del índice

  // ---- para la sincronización en vivo (ver [LiveNotebookOps]) ----
  @override
  NotebookDoc? get liveDoc => mounted && !_switching && !_deleted ? doc : null;

  @override
  bool get hasPendingSave => _dirty || _saveTimer?.isActive == true;

  @override
  void afterLiveApply() {
    thumbs.clear();
    _structure.value++;
    _headings.value++;
    _liveVersion.value++;
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    HardwareKeyboard.instance.addHandler(_shortcut);
    sheetNotifier.addListener(() {
      nb.last = sheetNotifier.value;
      _indexDirty = true;
    });
    widget.sync?.attachLive(this);
    // en escritorio se arranca con Texto (un clic en la hoja escribe); es solo el arranque, no se guarda en las prefs
    if (desktopUi) widget.tools.tool = Tool.text;
    _load();
  }

  Future<void> _load() async {
    // solo se leen las hojas cercanas a donde se estaba; el editor pide las demás al scrollear
    final d = await store.openNotebook(nb, around: nb.last);
    if (!mounted) return;
    sheetNotifier.value = nb.last.clamp(0, d.sheetCount - 1);
    setState(() => doc = d);
  }

  @override
  void dispose() {
    widget.sync?.detachLive(nb.id, only: this);
    WidgetsBinding.instance.removeObserver(this);
    HardwareKeyboard.instance.removeHandler(_shortcut);
    searchCtrl.dispose();
    searchFocus.dispose();
    toolTab.dispose();
    _searchTimer?.cancel();
    // un cambio de herramientas todavía sin guardar no se pierde al cerrar: se guarda ya
    if (_prefsTimer?.isActive == true) {
      _prefsTimer!.cancel();
      unawaited(store.savePrefs(widget.tools.toJson()));
    }
    if (fullscreen) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      if (desktopUi) unawaited(setDesktopFullScreen(false));
    }
    if (recorder.recording) {
      unawaited(_closeVoice()); // el cuaderno se cierra grabando: se para y se guarda lo grabado hasta ahí
    } else {
      recorder.dispose();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _flush(); // al salir de la app, guardar ya
    // en segundo plano (paused) se sigue grabando, como cualquier grabador; si la app se cierra, se para y se guarda
    if (state == AppLifecycleState.detached) unawaited(stopVoice());
  }

  // ================= guardado =================
  void _docChanged() {
    // se borró (o se deshizo) el elemento que está grabando: se para y se tira lo grabado
    final r = recorder, id = r.itemId;
    if (id != null && r.inserted && doc != null && !doc!.items.containsKey(id)) unawaited(r.discard());
    _dirty = true;
    _liveVersion.value++;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 600), _flush);
  }

  void _prefsChanged() {
    _prefsTimer?.cancel();
    _prefsTimer = Timer(const Duration(milliseconds: 500), () => store.savePrefs(widget.tools.toJson()));
  }

  Future<void> _flush() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    if (_deleted) return;
    final d = doc;
    if (d != null && _dirty) {
      _dirty = false;
      nb.touch();
      await store.saveNotebook(d); // en otro isolate; solo escribe lo que cambió
      await _saveIndex();
    } else if (_indexDirty) {
      await _saveIndex();
    }
  }

  /// Lo pendiente ya no se guarda (se está borrando el cuaderno).
  void _discardPending() {
    _saveTimer?.cancel();
    _dirty = false;
    _indexDirty = false;
  }

  Future<void> _saveIndex() {
    _indexDirty = false;
    return store.saveIndex(widget.index);
  }

  /// salir del cuaderno: guarda todo y vuelve a la biblioteca
  Future<void> leave([Object? result]) async {
    await stopVoice(); // si estaba grabando, se guarda lo grabado hasta ahora
    await _flush();
    _prefsTimer?.cancel();
    await store.savePrefs(widget.tools.toJson());
    await _saveIndex();
    if (fullscreen) {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      if (desktopUi) await setDesktopFullScreen(false);
    }
    if (mounted) Navigator.of(context).pop(result);
  }

  /// `setState` para las extensiones de los archivos `*_actions.dart` (desde ahí `setState` está protegido).
  void _set(VoidCallback fn) => setState(fn);

  /// Teléfono vertical: la barra de arriba se achica y los paneles van encima de la hoja.
  bool get _compact => MediaQuery.sizeOf(context).width < 640;

  // ================= hojas =================
  @override
  int get curSheet => doc == null ? 0 : sheetNotifier.value.clamp(0, doc!.sheetCount - 1);

  /// Lleva la vista a la hoja [k].
  void _goTo(int k) {
    sheetNotifier.value = k;
    editorKey.currentState?.scrollToSheet(k);
  }

  /// Aplica una operación que cambia las hojas de lugar (los elementos corren) y va a la hoja [goTo].
  /// [op] hace el cambio en el documento y devuelve lo que hay que poder deshacer (vacío = no cambió nada).
  void _sheetOp(List<SheetOp> Function(NotebookDoc d) op, {int? goTo}) {
    final d = doc!;
    final ops = op(d);
    if (ops.isEmpty) return;
    _structure.value++;
    editorKey.currentState?.sheetsChanged(EditAction(d, sheetOps: ops));
    _showSheet(goTo);
    setState(() {});
  }

  void _showSheet(int? goTo) {
    if (goTo == null) return;
    goTo = goTo.clamp(0, doc!.sheetCount - 1);
    sheetNotifier.value = goTo;
    // el scroll mide el nuevo largo recién después de este cuadro
    WidgetsBinding.instance.addPostFrameCallback((_) => editorKey.currentState?.scrollToSheet(goTo!));
  }

  /// El editor deshizo / rehizo una operación de hojas, o agregó una hoja al final.
  void _sheetsChangedByEditor(int? goTo) {
    _structure.value++;
    _showSheet(goTo);
    setState(() {});
  }

  /// Cambios que no mueven elementos (título, marcador): no tocan el deshacer.
  void _metaChanged() {
    _structure.value++;
    _docChanged();
    setState(() {});
  }

  bool _switching = false; // se está cambiando de sección (el documento no existe un momento)

  // ================= búsqueda =================
  void _search(String q) {
    _searchTimer?.cancel();
    _searchTimer = Timer(const Duration(milliseconds: 220), () async {
      final d = doc, gen = ++_searchGen;
      if (d == null || !mounted) return;
      // en TODAS las hojas: las no cargadas se leen de disco, de a una
      final r = await searchNotebookAll(store.readSheetTexts, d, q);
      if (mounted && gen == _searchGen) setState(() => hits = r);
    });
  }

  Future<void> _goHit(SearchHit h) async {
    setState(() => searching = false);
    if (h.id == null) {
      _goTo(h.sheet);
      return;
    }
    final d = doc!;
    if (!d.isLoaded(h.meta.id)) {
      // el texto está en una hoja sin cargar: se carga y recién ahí se va a él
      try {
        await store.loadSheets(d, [h.meta.id]);
      } catch (e) {
        if (mounted) snack(context, context.l10n.notebookSheetReadFailed(errText(context.l10n, e)));
        return;
      }
      if (!mounted) return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => editorKey.currentState?.reveal(h.id!));
  }

  void _closeSearch() => setState(() {
    _searchGen++;
    searching = false;
    searchCtrl.clear();
    hits = [];
    searchFocus.unfocus();
  });

  // ================= vista =================
  Future<void> _toggleFullscreen() async {
    setState(() => fullscreen = !fullscreen);
    await SystemChrome.setEnabledSystemUIMode(fullscreen ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
    if (desktopUi) await setDesktopFullScreen(fullscreen); // la ventana de verdad, no solo esconder la interfaz
  }

  /// Atajos de teclado sobre la hoja. Solo cuando esta pantalla está arriba (sin diálogos ni menús) y
  /// ningún campo de texto tiene el foco (ahí las teclas son para escribir).
  bool _shortcut(KeyEvent e) {
    if (e is! KeyDownEvent || !mounted || ModalRoute.of(context)?.isCurrent != true) return false;
    if (desktopUi && _desktopGlobalKey(e)) return true;
    final primary = FocusManager.instance.primaryFocus;
    if (primary?.context?.findAncestorWidgetOfExactType<EditableText>() != null) return false;
    final ed = editorKey.currentState;
    if (ed == null || ed.textFocused) return false;
    final hw = HardwareKeyboard.instance, k = e.logicalKey;
    final ctrl = hw.isControlPressed || hw.isMetaPressed;
    if (ctrl && !hw.isAltPressed) {
      if (k == LogicalKeyboardKey.slash) {
        unawaited(showShortcutsDialog(context));
        return true;
      }
      if (desktopUi && k == LogicalKeyboardKey.keyP) {
        unawaited(runMore('print'));
        return true;
      }
      if (desktopUi && k == LogicalKeyboardKey.keyW) {
        unawaited(leave());
        return true;
      }
      if (desktopUi && k == LogicalKeyboardKey.backslash) {
        _toggleSide();
        return true;
      }
      if (reading) return false;
      if (!hw.isShiftPressed && ed.textRangeKey(k, ctrl: true)) return true;
      if (k == LogicalKeyboardKey.keyZ) {
        hw.isShiftPressed ? ed.redo() : ed.undo();
        return true;
      }
      if (k == LogicalKeyboardKey.keyY && !hw.isShiftPressed) {
        ed.redo();
        return true;
      }
      if (k == LogicalKeyboardKey.keyV && !hw.isShiftPressed) {
        unawaited(ed.pasteFromKeyboard());
        return true;
      }
      return false;
    }
    if (reading || hw.isAltPressed || hw.isShiftPressed) return false;
    if (k == LogicalKeyboardKey.delete || k == LogicalKeyboardKey.backspace) return ed.deleteSelected() || ed.textRangeKey(k, ctrl: false);
    final t = k == LogicalKeyboardKey.keyP
        ? Tool.pen
        : k == LogicalKeyboardKey.keyH
        ? Tool.hl
        : k == LogicalKeyboardKey.keyF
        ? Tool.shape
        : k == LogicalKeyboardKey.keyT
        ? Tool.text
        : k == LogicalKeyboardKey.keyS
        ? Tool.select
        : k == LogicalKeyboardKey.keyL
        ? Tool.laser
        : k == LogicalKeyboardKey.keyE && desktopUi
        ? Tool.eraser
        : null;
    if (t == null) return false;
    ed.pickTool(t);
    if (desktopUi) toolTab.value = ToolTab.of(t);
    return true;
  }

  /// Teclas de escritorio que valen aunque un bloque de texto tenga el foco: Ctrl+F (buscar), F11 y Esc (pantalla completa).
  /// Dentro del campo de búsqueda o de otro campo de texto de la pantalla solo vale Ctrl+F.
  bool _desktopGlobalKey(KeyEvent e) {
    final hw = HardwareKeyboard.instance, k = e.logicalKey;
    final ctrl = hw.isControlPressed || hw.isMetaPressed;
    if (ctrl && !hw.isAltPressed && !hw.isShiftPressed && k == LogicalKeyboardKey.keyF) {
      _findInNotebook();
      return true;
    }
    if (ctrl || hw.isAltPressed) return false;
    final inField = FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EditableText>() != null;
    final inBlock = editorKey.currentState?.textFocused ?? false;
    if (k == LogicalKeyboardKey.escape && (editorKey.currentState?.cancelPlace() ?? false)) return true; // sale de "poner nota"
    if (k == LogicalKeyboardKey.f11 && (!inField || inBlock)) {
      unawaited(_toggleFullscreen());
      return true;
    }
    if (k == LogicalKeyboardKey.escape && fullscreen && (!inField || inBlock)) {
      unawaited(_toggleFullscreen());
      return true;
    }
    if (k == LogicalKeyboardKey.escape && reading && !inField) {
      setState(() => reading = false); // Esc sale del modo lectura
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (desktopUi) _pokeEditor();
    return PopScope(
      canPop: false,
      // atrás del sistema: primero cierra la búsqueda o la pantalla completa
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (editorKey.currentState?.cancelEyedropper() ?? false) return;
        if (searching) {
          setState(() => searching = false);
        } else if (fullscreen) {
          _toggleFullscreen();
        } else {
          leave();
        }
      },
      child: Scaffold(
        backgroundColor: cs.surfaceContainerLow,
        body: SafeArea(
          top: !fullscreen,
          bottom: !fullscreen,
          child: Stack(
            children: [
              desktopUi ? _desktop(_editorOrLoading()) : _tabletColumn(),
              // con la pestaña Buscar de la columna a la vista, los resultados salen ahí
              if (searching && !fullscreen && !(desktopUi && _columnSearch))
                Positioned(
                  top: desktopUi ? 66 : 64,
                  right: 12,
                  width: 420,
                  child: SearchResults(query: searchCtrl.text, hits: hits, onTap: _goHit),
                ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 16,
                child: Center(
                  child: RecordingIndicator(
                    recorder: recorder,
                    doc: () => doc,
                    onGoTo: (id) => editorKey.currentState?.scrollToItem(id),
                    onStop: stopVoice,
                    onCancel: cancelVoice,
                  ),
                ),
              ),
              if (fullscreen)
                Positioned(
                  top: 12,
                  right: 12,
                  child: Material(
                    color: cs.inverseSurface.withValues(alpha: .7),
                    shape: const CircleBorder(),
                    child: IconButton(
                      tooltip: context.l10n.notebookFullscreenExit,
                      onPressed: _toggleFullscreen,
                      icon: Icon(Symbols.close_fullscreen, weight: 300, color: cs.onInverseSurface),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// La columna de siempre (tablet y teléfono): barra de arriba, aviso remoto y la fila de paneles con el editor.
  Widget _tabletColumn() => Column(
        children: [
          if (!fullscreen) _topBar(),
          if (!fullscreen && widget.sync != null)
            RemoteBanner(sync: widget.sync!, nbId: nb.id, onRefresh: () => leave('refresh')),
          Expanded(
            child: _overPanels(
              Row(
                children: [
                  AnimatedSize(
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOutQuart,
                    child: !_compact && panel && !fullscreen && !nb.canvas
                        ? _pagesPanel()
                        : const SizedBox(width: 0),
                  ),
                  Expanded(
                    child: doc == null
                        ? const Center(child: CircularProgressIndicator())
                        : _pageEditor(),
                  ),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOutQuart,
                    child: !_compact && indexOpen && !fullscreen ? _indexPanel() : const SizedBox(width: 0),
                  ),
                ],
              ),
            ),
          ),
        ],
      );

  Widget _editorOrLoading() => doc == null ? const Center(child: CircularProgressIndicator()) : _pageEditor();

  Widget _pageEditor() => PageEditor(
    key: editorKey,
    doc: doc!,
    initialSheet: sheetNotifier.value,
    sheetNotifier: sheetNotifier,
    tools: widget.tools,
    store: store,
    readOnly: reading,
    externalToolbar: desktopUi,
    onChanged: _docChanged,
    onPrefsChanged: _prefsChanged,
    onCustomizeToolbar: customizeToolbar,
    onSheetsChanged: _sheetsChangedByEditor,
    onHeadingsChanged: () => _headings.value++,
    recorder: recorder,
    onStopRecording: stopVoice,
    onOpenLink: _openLink,
    linkNotebooks: [
      for (final n in widget.index.notebooks)
        if (n.id != nb.id) n,
    ],
  );

  /// En modo compacto los paneles de hojas e índice van encima de la hoja, con un fondo oscuro que los cierra al tocarlo.
  Widget _overPanels(Widget row) {
    if (!_compact) return row;
    final pages = panel && !fullscreen && !nb.canvas, index = indexOpen && !fullscreen;
    return Stack(
      children: [
        row,
        if (pages || index)
          Positioned.fill(
            child: GestureDetector(
              key: const Key('panelScrim'),
              onTap: () => setState(() {
                panel = false;
                indexOpen = false;
              }),
              child: const ColoredBox(color: Colors.black54),
            ),
          ),
        if (pages) Positioned(left: 0, top: 0, bottom: 0, child: Material(elevation: 8, child: _pagesPanel())),
        if (index) Positioned(right: 0, top: 0, bottom: 0, child: Material(elevation: 8, child: _indexPanel())),
      ],
    );
  }

  // (mientras se cambia de sección no hay documento: el panel deja su lugar vacío)
  Widget _pagesPanel() => doc == null
      ? const SizedBox(width: 300)
      : PagesPanel(
          doc: doc!,
          thumbs: thumbs,
          current: sheetNotifier,
          structure: _structure,
          liveVersion: _liveVersion,
          onlyBookmarks: onlyBookmarks,
          onToggleBookmarksFilter: () => setState(() => onlyBookmarks = !onlyBookmarks),
          onSearch: () => setState(() => searching = true),
          onAdd: () => _addSheetAfter(curSheet),
          onOpen: (k) {
            _goTo(k);
            if (_compact && panel) setState(() => panel = false);
          },
          onToggleBookmark: _toggleBookmark,
          onAction: _sheetAction,
          onMove: _moveSheet,
          onSections: _sectionsList,
        );

  // (mientras se cambia de sección no hay documento: el panel deja su lugar vacío)
  Widget _indexPanel() => doc == null
      ? const SizedBox(width: 300)
      : IndexPanel(
          nb: nb,
          refresh: Listenable.merge([_headings, _structure]),
          onOpen: _openEntry,
          onAction: _entryAction,
          onMindMap: () => exportMindMapFlow(context, nb),
        );

  Widget _topBar() => NotebookTopBar(
    nb: nb,
    sync: widget.sync,
    onOpenSync: widget.onOpenSync,
    searching: searching,
    compact: _compact,
    reading: reading,
    indexOpen: indexOpen,
    pagesOpen: panel,
    hasDoc: doc != null,
    bookmarkRefresh: Listenable.merge([sheetNotifier, _structure]),
    bookmarked: () => doc != null && doc!.sheets[curSheet].bookmark,
    title: NotebookTitle(
      nb: nb,
      doc: () => doc,
      curSheet: () => curSheet,
      refresh: Listenable.merge([sheetNotifier, _structure]),
      onRename: _renameNotebook,
    ),
    searchField: NotebookSearchField(controller: searchCtrl, nbName: nb.name, onChanged: _search),
    onBack: leave,
    onCloseSearch: _closeSearch,
    onToggleReading: () => setState(() => reading = !reading),
    onInsert: _openInsertMenu,
    onToggleIndex: () => setState(() {
      indexOpen = !indexOpen;
      if (_compact && indexOpen) panel = false;
    }),
    onTogglePages: () => setState(() {
      panel = !panel;
      if (_compact && panel) indexOpen = false;
    }),
    // sin panel de hojas: las secciones se abren desde el botón, con la lista pegada a él
    onSections: (at) => _sectionsList(Rect.fromLTWH(at.dx - 40, at.dy - 40, 40, 40)),
    onFullscreen: _toggleFullscreen,
    onBookmark: _bookmarkCurrent,
    onMore: _openMoreMenu,
  );

  Future<void> _openInsertMenu(Offset at) async {
    final v = await showInsertMenu(context, at, canvas: nb.canvas);
    if (v != null && mounted) await runInsert(v);
  }

  Future<void> _openMoreMenu(Offset at) async {
    final v = await showMoreMenu(
      context,
      at,
      nb,
      compact: _compact ? (reading: reading, bookmark: doc != null && doc!.sheets[curSheet].bookmark) : null,
    );
    if (v != null && mounted) await runMore(v);
  }
}
