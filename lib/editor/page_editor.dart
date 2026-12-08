import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:pdfrx/pdfrx.dart' show PdfLink;

import '../core/log.dart';
import '../core/trace.dart';
import '../data/export.dart' show decodeImage;
import '../data/storage.dart';
import '../data/system_clipboard.dart';
import '../data/updates.dart' show CancelFlag;
import '../domain/domain.dart';
import '../l10n/l10n.dart';
import '../rendering/ink_layers.dart';
import '../rendering/paper.dart';
import '../rendering/pdf_cover.dart';
import '../rendering/pdf_pages.dart';
import '../rendering/sheet_image_cache.dart';
import '../rendering/text_layout.dart';
import '../theme/colors.dart';
import '../theme/metrics.dart';
import '../widgets/auto_scroller.dart';
import '../widgets/dialogs.dart';
import 'context_menu.dart';
import 'dock_layout.dart';
import 'eyedropper.dart';
import 'fast_scroller.dart';
import 'format_bar.dart';
import 'handwriting.dart';
import 'heading_dialog.dart';
import 'history.dart';
import 'ink.dart';
import 'items_layer.dart';
import 'link_dialog.dart';
import 'live_layer.dart';
import 'pen_panel.dart';
import 'pull_to_add.dart';
import 'selection.dart';
import 'selection_handles.dart';
import 'selection_menu.dart';
import 'slop_drag.dart';
import 'text_blocks.dart';
import 'toolbar.dart';
import 'touch_gestures.dart';
import 'viewport.dart';
import 'voice_recorder.dart';
import 'wheel_zoom.dart';
import 'zoom_indicator.dart';

part 'page_editor/exact_shapes.dart';
part 'page_editor/eyedropper_actions.dart';
part 'page_editor/finger_gestures.dart';
part 'page_editor/handle_drag.dart';
part 'page_editor/keyboard_shortcuts.dart';
part 'page_editor/links.dart';
part 'page_editor/pdf_corrector.dart';
part 'page_editor/pen_input.dart';
part 'page_editor/selection_actions.dart';
part 'page_editor/sheet_loading.dart';
part 'page_editor/text_editing.dart';
part 'page_editor/viewport_ranges.dart';

/// Hojas que se cargan de disco más allá del rango armado (de cada lado).
const kLoadMargin = 2;

/// Las hojas más lejos que esto del rango armado (de cada lado) se descargan (si se puede). Mayor que [kLoadMargin]:
/// así una hoja no se carga y se descarga en loop al scrollear de un lado a otro.
const kKeepMargin = 6;

/// Cuántos px de contexto quedan por encima de un destino al scrollear hacia él (un título, un elemento, una hoja).
const _kScrollTargetLead = 120.0;

/// Editor del cuaderno: la tira continua de hojas, con tinta, textos y elementos y su barra de herramientas.
///
/// Quién hace qué con cada puntero:
/// - lápiz (y mouse): dibuja, borra (botón del S Pen, punta goma o clic derecho) o selecciona;
/// - dedo: scrollea; dos dedos hacen zoom; uno quieto abre el menú de la hoja;
///   tirar hacia arriba al final agrega una hoja.
class PageEditor extends StatefulWidget {
  final NotebookDoc doc;
  final ToolState tools;
  final Storage store;
  final bool readOnly; // modo lectura: no se edita y no hay barra de herramientas
  final int initialSheet; // hoja a la que se va al abrir
  final ValueNotifier<int>? sheetNotifier; // hoja que se está viendo (la actualiza el editor al scrollear)
  final VoidCallback onChanged; // cambió el cuaderno (hay que guardarlo)
  final VoidCallback onPrefsChanged; // cambiaron las herramientas (prefs.json)

  /// Cambiaron las hojas desde el editor (deshacer / rehacer una operación de hojas, hoja agregada tirando o con el menú):
  /// el panel tiene que redibujarse. Recibe la hoja que conviene mostrar (null si no hay que moverse).
  final ValueChanged<int?>? onSheetsChanged;

  /// Cambiaron los títulos del índice (se marcó uno, o se movieron / ocultaron / mudaron de hoja con lo que marcan).
  final VoidCallback? onHeadingsChanged;

  /// La grabación de voz en curso (el audio que se graba se dibuja como etiqueta "Grabando") y qué hacer al tocar parar.
  final VoiceRecorder? recorder;
  final VoidCallback? onStopRecording;

  /// Se tocó un link (de Vynote o de un PDF importado): quien lo muestra lo abre (web, otra hoja u otro cuaderno).
  final ValueChanged<LinkTarget>? onOpenLink;

  /// Los otros cuadernos a los que se puede apuntar con un link.
  final List<Notebook> linkNotebooks;
  const PageEditor({
    this.onOpenLink,
    this.linkNotebooks = const [],
    this.onSheetsChanged,
    this.onHeadingsChanged,
    this.recorder,
    this.onStopRecording,
    super.key,
    required this.doc,
    required this.tools,
    required this.store,
    this.readOnly = false,
    this.initialSheet = 0,
    this.sheetNotifier,
    required this.onChanged,
    required this.onPrefsChanged,
  });

  @override
  State<PageEditor> createState() => PageEditorState();
}

class PageEditorState extends State<PageEditor> with SingleTickerProviderStateMixin {
  void _set(VoidCallback fn) => setState(fn);

  NotebookDoc get doc => widget.doc;
  ToolState get ts => widget.tools;

  final scroll = ScrollController(), hscroll = ScrollController();
  final _versions = <String, ValueNotifier<int>>{}; // por hoja (id): repinta solo la tinta de esa hoja
  final liveTick = ValueNotifier(0); // repinta la capa en vivo
  // imágenes de la tinta quieta (ver [SheetImageCache]); a lo sumo [maxImages] a la vez, soltadas al descargar la hoja
  final _imgs = SheetImageCache();
  double _dpr = 1, _viewW = 800; // para el tamaño en píxeles de esas imágenes
  double _lastOff = 0; // para la dirección del scroll (prefetch de imágenes)
  int _scrollDir = 0, _prefKey = -1;
  double _lastHOff = 0; // ídem en horizontal (solo lienzo: el prefetch va por columnas)
  int _hDir = 0;
  Timer? _stillTimer;
  double _pressScrollY = 0; // scroll vertical al apoyar el dedo (para el menú de la hoja)
  // elementos de cada hoja (por id) ya ordenados y agrupados en tandas; se rehacen solo cuando esa hoja cambia
  final _sheetRuns = <String, List<ZRun>>{};
  // lienzo: trazos de cada tanda partidos por columna (hoja -> tanda -> columna -> trazos); listas estables entre
  // rebuilds (el painter las compara) y se rehacen junto con [_sheetRuns]
  final _sheetTiles = <String, Map<int, Map<int, List<Stroke>>>>{};
  int _runsCount = -1;
  final history = History();
  final sel = Selection();
  late final texts = TextFields(onFocusChange: _rebuild, onLeftEmpty: _removeText, onEdited: _textEdited);
  late final pull = PullToAddSheet(vsync: this, onComplete: _addSheetFromPull);
  final touch = TouchTracker();
  late final stillPress = StillPressTimer(_onStillPress);

  /// Dedo apoyado que todavía puede ser un toque (para elegir un elemento): dónde y con qué scroll apoyó.
  ({int pointer, Offset global, double scrollY})? _tapCand;
  // arrastre de la hoja con dos dedos (con el zoom fijado): punto medio y scrolls de partida, y la velocidad para la inercia
  Offset _panMid0 = Offset.zero;
  double _panY0 = 0, _panX0 = 0;
  VelocityTracker? _panVel;

  /// Dedo (o clic del mouse) apoyado que todavía puede ser un toque corto para abrir un link.
  ({int pointer, Offset global, Duration t})? _linkCand;

  /// Un toque más largo que esto no abre links (es un apoyo, no un toque).
  static const kLinkTapMax = Duration(milliseconds: 350);

  /// Punteros apoyados sobre la barrita o las manijas de la selección: no cuentan como un toque sobre la hoja.
  final _selUiPointers = <int>{};
  SheetLayout layout = SheetLayout.initial;
  double get scale => layout.scale;

  // trazo o goma en curso: un solo puntero de lápiz/mouse a la vez
  int? pointer;
  Stroke? live;

  // figuras inteligentes: lápiz quieto al final de un trazo lo vuelve figura limpia; apoyado, arrastrar la agranda
  Timer? _shapeHold;
  Offset? _holdAnchor; // dónde empezó la quietud
  ShapeFit? _snapFit, _snapBase; // figura actual y la que salió del reconocimiento (se escala siempre desde ésta)
  Offset? _snapGrab; // dónde estaba el lápiz al convertirse
  double _snapPressure = .5;

  @visibleForTesting
  ShapeKind? get snappedKind => _snapFit?.kind;

  bool get _snapOn => (ts.tool == Tool.pen || ts.tool == Tool.hl) && ts.shapeSnap;

  void _endShapeHold() {
    _shapeHold?.cancel();
    _shapeHold = null;
    _snapFit = _snapBase = _snapGrab = _holdAnchor = null;
  }

  // formas exactas (herramienta Formas): la que se está arrastrando, la recién hecha (con manijas y medidas) y el
  // arrastre de una manija o de la forma entera (el trazo de trabajo se ve en la capa en vivo y se oculta el fijo)
  _ShapeDraft? _draft;
  _ActiveShape? _shape;
  _ShapeDrag? _shapeDrag;
  Stroke? _shapeEdit;

  Offset? eraserAt;
  List<Stroke>? erased;

  bool _zoomPill = false;
  Timer? _zoomPillTimer;
  final _saveTimers = <String, Timer>{}; // textos y notas: se guarda al dejar de escribir
  final _viewportKey = GlobalKey(), _sheetKey = GlobalKey();
  final _eyeKey = GlobalKey(); // el RepaintBoundary del visor: de ahí sale la captura del cuentagotas
  ({EyeTarget target, ui.Image image, PixelBuffer pixels})? _eye; // modo cuentagotas (null: apagado)

  // scroll solo al llevar lo seleccionado hasta el borde del visor (solo al mover, no con las manijas)
  late final _edgeY = AutoScroller(scroll, _viewportKey, onScrolled: _edgeScrolled);
  late final _edgeX = AutoScroller(hscroll, _viewportKey, axis: Axis.horizontal, onScrolled: _edgeScrolled);
  Offset? _edgeGlobal; // última posición global del puntero mientras se mueve la selección

  // hojas armadas: las que se ven más un margen (ver [_calcRange]); las demás no tienen widgets
  ({int first, int last}) _range = (first: 0, last: 0);
  // lienzo: columnas de tinta armadas (las que se ven más una de margen a cada lado, ver [_calcColRange])
  ({int first, int last}) _colRange = (first: 0, last: 0);
  double _viewH = 800; // alto del visor
  final _stickyFocus = <String>{}; // notas con el teclado abierto: se quedan armadas aunque se scrolleen lejos

  // carga perezosa de hojas (ver [_syncLoaded] y [_unloadFar])
  final _loading = <String>{}; // hojas que se están leyendo de disco
  ({int first, int last})? _syncedRange; // rango para el que ya se pidieron las hojas
  int _syncedCount = -1;
  bool _syncPending = false;
  Timer? _unloadTimer, _retryTimer;
  bool _selectingAll = false; // "Seleccionar todo el cuaderno" cargando hojas: ninguna se suelta mientras tanto

  /// Ids de los elementos seleccionados (lo usan los tests).
  Set<String> get selI => sel.items;

  @override
  void initState() {
    super.initState();
    texts.attach(doc);
    doc.addRenderListener(_onSheetTouched);
    doc.addLoadListener(_onSheetLoaded);
    scroll.addListener(_onScroll);
    hscroll.addListener(_onHScroll);
    _imgs.still = true; // abierto y sin mover: lo que falte de las visibles se genera ya
    _imgs.busy = () =>
        pointer != null ||
        live != null ||
        _shapeEdit != null ||
        _cover != null ||
        erased != null ||
        touch.pinching; // no generar con el lápiz en uso
    WidgetsBinding.instance.addPostFrameCallback((_) => scrollToSheet(widget.initialSheet, animate: false));
  }

  @override
  void didUpdateWidget(PageEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    // otro cuaderno en el mismo editor: lo de la anterior (deshacer, selección, campos) no sirve acá
    if (oldWidget.doc != widget.doc) {
      oldWidget.doc.removeRenderListener(_onSheetTouched);
      oldWidget.doc.removeLoadListener(_onSheetLoaded);
      doc.addRenderListener(_onSheetTouched);
      doc.addLoadListener(_onSheetLoaded);
      _versions.clear();
      _imgs.clear();
      _sheetRuns.clear();
      _sheetTiles.clear();
      _stickyFocus.clear();
      _loading.clear();
      _syncedRange = null;
      texts.attach(doc);
      history.clear();
      _edgeStop();
      sel.clear();
      _outline = null;
      pointer = null;
      live = null;
      _draft = _shape = _shapeDrag = _shapeEdit = null;
      _endShapeHold();
      _endCover();
      erased = null;
      eraserAt = null;
      liveTick.value++;
    }
  }

  @override
  void dispose() {
    _eye?.image.dispose();
    final pending = _saveTimers.values.any((t) => t.isActive);
    for (final t in _saveTimers.values) {
      t.cancel();
    }
    if (pending) widget.onChanged(); // lo último que se escribió también se guarda
    texts.dispose();
    _edgeStop();
    scroll.dispose();
    hscroll.dispose();
    pull.dispose();
    doc.removeRenderListener(_onSheetTouched);
    doc.removeLoadListener(_onSheetLoaded);
    _unloadTimer?.cancel();
    _retryTimer?.cancel();
    for (final v in _versions.values) {
      v.dispose();
    }
    _stillTimer?.cancel();
    _warmTimer?.cancel();
    _wheelSave?.cancel();
    _shapeHold?.cancel();
    _imgs.dispose();
    liveTick.dispose();
    _zoomPillTimer?.cancel();
    stillPress.cancel();
    super.dispose();
  }

  /// Versión de la tinta de la hoja [sheetId] (sube cuando algo de esa hoja cambia). Para los tests.
  @visibleForTesting
  ValueNotifier<int> inkVersionOf(String sheetId) => _verOf(sheetId);

  /// Caché de imágenes de la tinta (para los tests).
  @visibleForTesting
  SheetImageCache get imageCache => _imgs;

  /// La hoja se está dibujando con imagen en vez de trazos (para los tests).
  @visibleForTesting
  bool sheetUsesImage(String sheetId) => _imgs.usesImage(sheetId);

  ValueNotifier<int> _verOf(String sheetId) => _versions.putIfAbsent(sheetId, () => ValueNotifier(0));

  /// Repinta la tinta de la hoja [id]: sube su versión y suelta sus imágenes (hay que dibujarla vectorial hasta que quede quieta).
  void _bump(String id) {
    _imgs.invalidateSheet(id);
    _versions[id]?.value++;
  }

  /// Algo de la hoja [id] cambió (null: de todas): se repinta solo su tinta.
  void _onSheetTouched(String? id) {
    if (id == null) {
      _touchAll();
    } else {
      _sheetRuns.remove(id);
      _sheetTiles.remove(id);
      _bump(id);
      if (!doc.isLoaded(id)) _requestSync(); // algo cayó en una hoja sin cargar: hay que cargarla
    }
  }

  /// Una hoja se cargó o se descargó: se arman (o sueltan) los campos de sus textos y se rearma.
  void _onSheetLoaded(String id, bool loaded) {
    texts.adoptNew();
    texts.releaseGone();
    if (!loaded) _imgs.dropSheet(id); // la hoja salió de memoria: sus imágenes también
    if (!mounted) return;
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _rebuild());
    } else {
      setState(() {});
    }
  }

  /// Ajusta el borde difuminado de las mallas ([meshFeather]) al zoom y la densidad de píxeles actuales: 1 px de
  /// pantalla en escalones (ver [featherForPxPerUnit]). Nunca durante el pellizco (se rearmaría todo a cada cuadro):
  /// al soltar, el rebuild vuelve a pasar por acá. Las mallas se rehacen solas al pintar ([Stroke.ensureMesh]) y las
  /// imágenes de la caché se regeneran solas porque el cambio de escala cambia su tamaño (no hace falta invalidarlas).
  void _syncMeshFeather() {
    if (touch.pinching) return;
    final f = featherForPxPerUnit(scale * _dpr);
    if (f == meshFeather) return;
    meshFeather = f;
  }

  void _touchAll() {
    _sheetRuns.clear();
    _sheetTiles.clear();
    _imgs.invalidateAll();
    for (final v in _versions.values) {
      v.value++;
    }
  }

  /// Repinta las hojas que toca el rectángulo [r] (sin que el cuaderno haya cambiado: ej. trazos que se ocultan al arrastrar).
  void _touchRect(Rect r) {
    for (var k = doc.sheetOfY(r.top); k <= doc.sheetOfY(r.bottom); k++) {
      _bump(doc.sheets[k].id);
    }
  }

  void _touchStrokes(Iterable<Stroke> ss) {
    for (final s in ss) {
      _touchRect(s.bounds);
    }
  }

  /// Lienzo: columnas de tinta que se arman: las que se ven (según el scroll horizontal, el ancho del visor y la escala
  /// de ahora) más una de margen a cada lado. Las demás no tienen widgets (ni se pintan en cada cuadro del pellizco).
  ({int first, int last}) _calcColRange() {
    if (!doc.nb.canvas) return (first: 0, last: 0);
    final v = _visibleCols();
    return (first: max(0, v.c0 - kCanvasColMargin), last: min(v.n - 1, v.c1 + kCanvasColMargin));
  }

  Timer? _warmTimer;
  int _warmKey = 0;
  List<Stroke>? _warmQueue;
  int _warmAt = 0;

  /// Última posición del mouse sobre la hoja, en coordenadas de la página (null si nunca pasó). Para Ctrl+V.
  Offset? _hover;

  Item? _coverItem; // PDF sobre el que va el gesto
  Stroke? _cover; // corrector en curso (se dibuja en vivo)
  bool _coverColored = false; // ya llegó el color real
  final _pendingCovers = <String, (EditAction, Stroke)>{}; // confirmados que todavía esperan su color
  /// Lo que estaba seleccionado al apoyar el lápiz (el toque de afuera lo deselecciona antes de resolverse; si había algo,
  /// ese toque solo cancela y no elige).
  Set<String> _selBefore = const {};

  /// Dónde fue el último toque que eligió algo (para alternar al tocar de nuevo en el mismo lugar).
  Offset? _tapAt;

  // Al abrir o cerrar un panel lateral el ancho del visor cambia y con él la escala: el scroll en píxeles pasaría a ser
  // otra posición del cuaderno. Se guarda la escala del último layout para reubicar la vista (ver [_keepPlaceOnResize]).
  double? _lastLayoutScale;
  SheetLayout? _lastLayout;
  bool _zoomApplied = false; // el layout de este cuadro ya acomodó el scroll por un zoom
  // destino de un scroll animado en curso, en unidades del documento: pos = docY * escala + kTopPad + px
  ({double docY, double px})? _scrollTarget;
  int _scrollTargetTurn = 0; // sube con cada animación: la que fue reemplazada no borra el destino de la nueva
  bool _retargetQueued = false;

  Offset? _zoomScrollTo; // scroll que deja el foco del pellizco en su lugar, se aplica en el próximo layout

  Timer? _wheelSave;

  /// Ancho (unidades de la hoja, desde el borde izquierdo del audio) del botón de reproducir: un toque ahí reproduce y
  /// no elige (ver `AudioChip`).
  static const kAudioPlayZone = 54.0;

  /// Hojas que se piden juntas al cargar para "Seleccionar todo el cuaderno" (entre tanda y tanda se puede cancelar).
  static const kSelectAllBatch = 4;
  // ---------------- lo que usa la pantalla del cuaderno ----------------
  /// Centro de lo que se está viendo, en coordenadas de la página.
  Offset get viewCenter {
    final vw = hscroll.hasClients ? hscroll.position.viewportDimension : kW * scale;
    final vh = scroll.hasClients ? scroll.position.viewportDimension : 600.0;
    final c = layout.toPage(Offset(vw / 2, vh / 2), _scrollOffset);
    return Offset(c.dx.clamp(0, doc.width), c.dy.clamp(0, doc.h));
  }

  /// Lo que se está viendo, en coordenadas de la página.
  Rect get _viewRect {
    final vw = hscroll.hasClients ? hscroll.position.viewportDimension : kW * scale;
    final vh = scroll.hasClients ? scroll.position.viewportDimension : 600.0;
    return Rect.fromPoints(layout.toPage(Offset.zero, _scrollOffset), layout.toPage(Offset(vw, vh), _scrollOffset));
  }

  /// Hoja que se está viendo (0, 1, 2...).
  int get visibleSheet => doc.sheetOfY(viewCenter.dy);

  bool _sheetCheckPending = false;

  /// El scroll puede avisar en pleno armado de pantalla: se mira recién después del cuadro.
  void _scheduleVisibleSheet() {
    if (_sheetCheckPending) return;
    _sheetCheckPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _sheetCheckPending = false;
      if (mounted) _updateVisibleSheet();
    });
  }

  /// Avisa a la pantalla qué hoja se ve ahora (y refresca la barra, que muestra el fondo de esa hoja).
  void _updateVisibleSheet() {
    final k = visibleSheet, n = widget.sheetNotifier;
    if (n != null && n.value != k) {
      n.value = k;
      if (mounted) setState(() {});
    }
  }

  /// Lleva la vista al principio de la hoja [k].
  void scrollToSheet(int k, {bool animate = true}) {
    if (!mounted) return;
    if (!scroll.hasClients || !scroll.position.hasContentDimensions) {
      WidgetsBinding.instance.addPostFrameCallback((_) => scrollToSheet(k, animate: animate));
      return;
    }
    final y = (k.clamp(0, doc.sheetCount - 1) * kSheetStep * scale).clamp(0.0, scroll.position.maxScrollExtent);
    if (animate) {
      _animateToTarget((docY: k.clamp(0, doc.sheetCount - 1) * kSheetStep, px: -kTopPad), kScrollToAnim);
    } else {
      scroll.jumpTo(y);
    }
  }

  /// Después de agregar, duplicar, mover o borrar hojas desde afuera: lo que dependía del orden anterior
  /// (selección, campos de texto) ya no sirve. Con [action] la operación queda en el historial y se puede deshacer;
  /// sin ella (algo que no se sabe deshacer) el historial se vacía.
  void sheetsChanged([EditAction? action]) {
    if (action != null) {
      history.push(action);
    } else {
      history.clear();
    }
    _afterSheetOps();
  }

  void _afterSheetOps() {
    texts.attach(doc);
    _edgeStop();
    sel.clear();
    pointer = null;
    live = null;
    _endCover();
    erased = null;
    eraserAt = null;
    _changed();
    setState(() {});
    _touchAll();
    liveTick.value++;
    _updateVisibleSheet();
    _syncedRange = null;
    _requestSync();
    _scheduleUnload();
  }

  /// Hoja agregada al final (tirar o menú): se puede deshacer.
  void _sheetAddedAtEnd() {
    _pushUndo(EditAction(doc, sheetOps: [SheetPresenceOp.added(doc, doc.sheets.last)]));
    widget.onSheetsChanged?.call(null);
  }

  /// Agrega un elemento centrado en lo que se está viendo y lo deja seleccionado. [onInserted] avisa cuando ya está en la hoja
  /// (puede tardar si hay que cargar la hoja de destino).
  void insertItem(Item it, {VoidCallback? onInserted}) {
    final c = viewCenter;
    final y = max(0.0, c.dy - it.h / 2);
    if (!_loadedAt(y)) {
      _whenLoaded([doc.sheets[doc.sheetOfY(y)].id], () => insertItem(it, onInserted: onInserted));
      return;
    }
    it.x = (c.dx - it.w / 2).clamp(10.0, max(10.0, doc.width - it.w - 10));
    it.y = y;
    it.z = doc.nextZ();
    doc.items[it.id] = it;
    _pushUndo(EditAction(doc, itemBefore: {it.id: null}, itemAfter: {it.id: it.copy()}));
    _setTool(Tool.select);
    sel.replace(items: [it.id]);
    _growIfNeeded(it.y + it.h, right: it.x + it.w);
    onInserted?.call();
    _changed();
    setState(() {});
    liveTick.value++;
  }

  /// Termina la grabación del audio [id]: le pone la duración [ms] (también en las copias del historial, así deshacer y
  /// rehacer lo devuelven con su duración) y marca la hoja para guardar. false si el elemento ya no está.
  bool setAudioDuration(String id, int ms) {
    final it = doc.items[id];
    if (it == null) return false;
    doc.markDirtyElement(it);
    it.dur = ms;
    doc.markDirtyElement(it);
    history.patchItem(id, (c) => c.dur = ms);
    setState(() {});
    _changed();
    return true;
  }

  /// Cancela una grabación: saca el audio [id] de la hoja SIN dejar entrada en el historial y lo borra también de las
  /// entradas que ya lo mencionaban (la inserción, un movimiento): así deshacer nunca lo resucita sin archivo.
  void removeItemForgetting(String id) {
    final it = doc.items[id];
    if (it == null) return;
    doc.items.remove(id);
    history.forgetItem(id);
    sel.items.remove(id);
    _changed();
    setState(() {});
    liveTick.value++;
  }

  /// Le cambia el nombre al audio [id] (deshacible). Vacío o igual al de ahora: no hace nada.
  void renameItem(String id, String name) {
    final it = doc.items[id];
    name = name.trim();
    if (it == null || it.type != 'audio' || name == it.text) return;
    final before = it.copy();
    it.text = name;
    doc.markDirtyElement(it);
    _pushUndo(EditAction(doc, itemBefore: {id: before}, itemAfter: {id: it.copy()}));
    _changed();
    setState(() {});
  }

  /// Pide el nombre del audio elegido (barrita de la selección).
  Future<void> _renameSel() async {
    final it = sel.itemsOf(doc).singleOrNull;
    if (it == null || it.type != 'audio') return;
    // askText: el diálogo de siempre (no libera el controlador mientras se anima al cerrarse)
    final name = await askText(
      context,
      context.l10n.editorRenameAudio,
      initial: it.text,
      hint: context.l10n.audioPrefix,
      ok: context.l10n.commonSave,
    );
    if (!mounted) return;
    if (name != null) renameItem(it.id, name);
  }

  /// Lleva la vista al elemento [id] sin elegirlo ni cambiar de herramienta (el indicador de grabación).
  void scrollToItem(String id) {
    final it = doc.items[id];
    if (it == null || !scroll.hasClients) return;
    _animateToTarget((docY: it.y, px: -_kScrollTargetLead), kScrollToAnim);
  }

  /// Lleva la vista a la altura [yLocal] (local a la hoja) de la hoja [k], dejándola a ~120 px de arriba (el índice).
  void scrollToSheetY(int k, double yLocal) {
    if (!mounted) return;
    if (!scroll.hasClients || !scroll.position.hasContentDimensions) {
      WidgetsBinding.instance.addPostFrameCallback((_) => scrollToSheetY(k, yLocal));
      return;
    }
    k = k.clamp(0, doc.sheetCount - 1);
    widget.sheetNotifier?.value = k;
    _animateToTarget((docY: k * kSheetStep + yLocal, px: -_kScrollTargetLead), kScrollToAnim);
  }

  // ---------------- índice ----------------
  /// El índice del cuaderno armado (lo usa la capa en vivo con la herramienta Título); null = hay que rehacerlo.
  List<OutlineEntry>? _outline;

  /// Los títulos cambiaron desde afuera (el panel del índice): se rehace la numeración y se repinta.
  void headingsChanged() {
    _outline = null;
    liveTick.value++;
  }

  /// Marca [strokes], [texts] e [items] como un título del índice: pregunta el nombre y el nivel y lo agrega a su hoja.
  Future<void> _markHeading(List<Stroke> strokes, List<TextBlock> texts, List<Item> items) async {
    final tops = [for (final s in strokes) s.bounds.top, for (final t in texts) t.y, for (final i in items) i.y];
    if (tops.isEmpty) return;
    var initial = '';
    Future<String?>? recognizing;
    var downloading = false;
    if (texts.isNotEmpty) {
      final first = (List.of(texts)..sort((a, b) => a.y.compareTo(b.y))).first;
      initial = first.text.split('\n').map((l) => l.trim()).firstWhere((l) => l.isNotEmpty, orElse: () => '');
      if (initial.length > 120) initial = initial.substring(0, 120);
    } else if (strokes.isNotEmpty && handwriting != null) {
      final hw = handwriting!;
      downloading = !await hw.isModelReady();
      if (!mounted) return;
      recognizing = hw.recognize(strokes);
    }
    await _addHeading(
      tops.reduce(min),
      [for (final s in strokes) s.id, for (final t in texts) t.id, for (final it in items) it.id],
      initial: initial,
      recognizing: recognizing,
      downloading: downloading,
    );
  }

  /// Marca un renglón impreso de la página de PDF [it] (el recuadro [band]): el título sugerido es el texto del PDF ahí.
  Future<void> _markPdfHeading(Item it, Rect band) async {
    final zone = band.intersect(it.rect);
    if (zone.right <= zone.left || zone.bottom <= zone.top) return;
    if (it.file == null) return;
    var initial = '';
    final f = widget.store.media(it.file!);
    final sizes = await pdfPages.pageSizes(f);
    if (!mounted) return;
    if (it.page >= 0 && it.page < sizes.length) {
      final r = pdfRectFor(it, zone, sizes[it.page]);
      if (r != null) {
        initial = await pdfPages.textIn(f, it.page, r.left, r.top, r.right, r.bottom);
        if (!mounted) return;
        if (initial.length > 120) initial = initial.substring(0, 120);
      }
    }
    await _addHeading(zone.top, [it.id], initial: initial, box: zone.shift(-it.rect.topLeft));
  }

  /// Pregunta nombre y nivel de un título cuyo borde de arriba está en [top] (global) y lo agrega a su hoja.
  Future<void> _addHeading(
    double top,
    List<String> ids, {
    String initial = '',
    Future<String?>? recognizing,
    bool downloading = false,
    Rect? box,
  }) async {
    final k = doc.sheetOfY(top);
    if (!doc.isLoadedAt(k)) return;
    final sheetId = doc.sheets[k].id, local = top - k * kSheetStep;
    // nivel del título anterior (en la misma sección)
    var level = 1;
    for (final e in buildOutline(doc.nb)) {
      if (e.sectionId != doc.nb.activeSection.id) continue;
      if (e.sheet < k || (e.sheet == k && e.y < local)) level = e.level;
    }
    final r = await showHeadingDialog(
      context,
      initialTitle: initial,
      initialLevel: level,
      recognizing: recognizing,
      downloading: downloading,
    );
    if (r == null || !mounted) return;
    final i = doc.indexOfSheet(sheetId); // pudo moverse mientras se escribía
    if (i < 0) return;
    final m = doc.sheets[i];
    m.heads.add(Heading(newId('h'), level: r.level, title: r.title, y: local, ids: ids, box: box));
    m.updated = DateTime.now().millisecondsSinceEpoch;
    syncHeadings(doc);
    _outline = null;
    liveTick.value++;
    widget.onHeadingsChanged?.call();
    _changed();
  }

  /// Lleva la vista a un texto o elemento y lo deja seleccionado (búsqueda).
  void reveal(String id) {
    final t = doc.texts[id], it = doc.items[id];
    final y = t?.y ?? it?.y;
    if (y == null) return;
    _setTool(Tool.select);
    setState(() => sel.replace(texts: [if (t != null) id], items: [if (it != null) id]));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (scroll.hasClients) {
        _animateToTarget((docY: y, px: -_kScrollTargetLead), kScrollToAnim);
      }
    });
    liveTick.value++;
  }

  /// Después de cambiar fondo/papel desde afuera.
  void refresh() {
    setState(() {});
    _touchAll();
  }

  // ---------------- armado ----------------
  @override
  Widget build(BuildContext context) => DockLayout(
    dock: ts.dock,
    hideToolbar: widget.readOnly,
    canvas: _canvasArea(),
    toolbar: (vertical, grip) => EditorToolbar(
      ts: ts,
      vertical: vertical,
      grip: grip,
      canUndo: history.canUndo,
      canRedo: history.canRedo,
      onToolTap: _toolTap,
      onToolLongPress: (t) {
        _setTool(t);
        _openPanel();
      },
      onUseFavorite: _useFavorite,
      onOpenPanel: _openPanelForDrawing,
      onUndo: () => _undoRedo(undo: true),
      onRedo: () => _undoRedo(undo: false),
      onToggleZoomLock: _toggleZoomLock,
    ),
    onDock: (d) {
      setState(() => ts.dock = d);
      widget.onPrefsChanged();
    },
  );

  /// Visor: scroll vertical y horizontal con la página centrada, y los avisos flotantes.
  Widget _canvasArea() {
    final cs = Theme.of(context).colorScheme;
    return Container(
      color: cs.surfaceContainerLow,
      child: LayoutBuilder(
        builder: (context, box) {
          layout = SheetLayout(box.maxWidth, ts.zoom, units: doc.width);
          _viewH = box.maxHeight;
          _viewW = box.maxWidth;
          _applyZoomScroll();
          _keepPlaceOnResize();
          _dpr = View.of(context).devicePixelRatio;
          _syncMeshFeather();
          trace('ON canvas range+sync', () {
            _range = _calcRange();
            _colRange = _calcColRange();
            _kickWarm();
            _requestSync();
          });
          final sheetSize = Size(layout.sheetWidth, doc.h * scale);
          // durante el pellizco no scrollea: si no, el zoom tironea
          final physics = touch.pinching
              ? const NeverScrollableScrollPhysics()
              : const NoCtrlWheelPhysics(parent: ClampingScrollPhysics());
          return Stack(
            children: [
              RepaintBoundary(
                key: _eyeKey,
                child: Listener(
                  key: _viewportKey,
                  onPointerDown: _touchDown,
                  onPointerMove: _touchMove,
                  onPointerUp: _touchUp,
                  onPointerCancel: _touchUp,
                  onPointerSignal: _wheelSignal,
                  child: NotificationListener<ScrollNotification>(
                    onNotification: (n) => doc.nb.canvas ? false : pull.onScroll(n, touching: touch.count > 0),
                    child: ScrollConfiguration(
                      // el lápiz NO scrollea: solo dedo y touchpad
                      // con el zoom fijado el dedo solo NO mueve la hoja (así la palma no la corre al escribir): se mueve con
                      // dos dedos; la rueda del mouse y el trackpad siguen andando
                      // (la barra vertical la reemplaza el scroll rápido; la horizontal tiene la suya más abajo)
                      behavior: ScrollConfiguration.of(context).copyWith(
                        dragDevices: {if (!ts.zoomLocked) PointerDeviceKind.touch, PointerDeviceKind.trackpad},
                        scrollbars: false,
                      ),
                      child: SingleChildScrollView(
                        controller: scroll,
                        physics: physics,
                        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.manual,
                        child: ScrollConfiguration(
                          behavior: ScrollConfiguration.of(context).copyWith(
                            dragDevices: {if (!ts.zoomLocked) PointerDeviceKind.touch, PointerDeviceKind.trackpad},
                            scrollbars: true,
                          ),
                          child: SingleChildScrollView(
                            controller: hscroll,
                            scrollDirection: Axis.horizontal,
                            physics: physics,
                            child: SizedBox(
                              width: layout.contentWidth,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const SizedBox(height: kTopPad),
                                  Padding(
                                    padding: EdgeInsets.only(left: layout.sheetLeft),
                                    child: SizedBox.fromSize(key: _sheetKey, size: sheetSize, child: _sheet()),
                                  ),
                                  if (doc.nb.canvas)
                                    const SizedBox(height: 70) // el lienzo crece solo: no hay que agregar hojas
                                  else
                                    SizedBox(
                                      width: layout.contentWidth,
                                      child: Padding(
                                        padding: const EdgeInsets.fromLTRB(16, 22, 16, 70),
                                        child: Text(
                                          context.l10n.editorPullHint,
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            color: cs.onSurfaceVariant.withValues(alpha: .7),
                                            fontSize: 13,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              // hermano del visor: el dedo sobre el pulgar no llega a los manejadores de toque del visor
              Positioned(
                top: 0,
                bottom: 0,
                right: 0,
                width: 200,
                child: FastScroller(
                  controller: scroll,
                  label: doc.nb.canvas
                      ? null
                      : () => context.l10n.editorScrollerLabel(visibleSheet + 1, doc.sheetCount),
                ),
              ),
              Positioned(left: 0, right: 0, bottom: 28, child: Center(child: PullIndicator(pull))),
              if (ts.tool == Tool.text && texts.anyFocused)
                Positioned(left: 0, right: 0, bottom: 0, child: FormatBar(fields: texts)),
              Positioned(
                left: 0,
                right: 0,
                top: 14,
                child: Center(
                  child: ZoomIndicator(visible: _zoomPill || touch.pinching, zoom: ts.zoom, locked: ts.zoomLocked),
                ),
              ),
              // cuentagotas: encima de todo, se come los toques
              if (_eye case final e?)
                Positioned.fill(
                  child: EyedropperOverlay(
                    image: e.image,
                    pixels: e.pixels,
                    onPick: _eyedropperPicked,
                    onCancel: cancelEyedropper,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  /// La página: capas + menú de la selección + manijas para escalar y rotar.
  Widget _sheet() {
    final textMode = ts.tool == Tool.text;
    final idle = !sel.isEmpty && !sel.moving;
    final r = idle ? sel.bounds(doc) : null;
    // las manijas siguen a la transformación en curso (mientras se mueve a mano, no se ven)
    final drag = sel.drag;
    final handled = !sel.isEmpty && (idle || (drag != null && drag.handle != Handle.move));
    final box = handled ? sel.bounds(doc) : null;
    final canRotate = sel.strokes.isNotEmpty || sel.texts.isNotEmpty;
    final xf = drag?.xf ?? const Xform();
    Offset px(Offset p) => xf.apply(p) * scale;
    final up = Offset(sin(xf.angle), -cos(xf.angle)); // "arriba" del recuadro, ya rotado
    final topMid = box == null ? null : px(box.topCenter);
    // manijas de los lados: solo si el lado en pantalla es largo (que no se encimen con las esquinas)
    // (además, el centro del recuadro queda libre de manijas: un toque ahí sigue siendo un toque sobre la tinta)
    final wpx = box == null ? 0.0 : box.width * scale * xf.scale * xf.kx,
        hpx = box == null ? 0.0 : box.height * scale * xf.scale * xf.ky;
    final wide = wpx >= 3 * SelectionHandles.hit && hpx >= 2 * SelectionHandles.hit;
    final tall = hpx >= 3 * SelectionHandles.hit && wpx >= 2 * SelectionHandles.hit;
    final sides = box == null
        ? null
        : <Offset?>[
            wide ? px(box.topCenter) : null,
            tall ? px(box.centerRight) : null,
            wide ? px(box.bottomCenter) : null,
            tall ? px(box.centerLeft) : null,
          ];
    // dedo sobre lo seleccionado: lo mueve (la zona queda montada mientras se arrastra, o el gesto se perdería)
    final body = !widget.readOnly && !sel.isEmpty && (idle || (drag != null && drag.handle == Handle.move))
        ? sel.bounds(doc)
        : null;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        _layers(textMode),
        if (ts.tool == Tool.shape && !widget.readOnly) _shapeOverlay(),
        if (body != null)
          Positioned.fromRect(
            key: const ValueKey('selBody'),
            rect: Rect.fromLTWH(
              body.left * scale,
              body.top * scale,
              body.width * scale,
              body.height * scale,
            ).inflate(12),
            child: SlopDrag(
              devices: const {PointerDeviceKind.touch},
              canStart: () => touch.length == 1 && !touch.pinching && !sel.moving,
              onStart: _fingerMoveStart,
              onUpdate: _fingerMoveUpdate,
              onEnd: _fingerMoveEnd,
            ),
          ),
        if (r != null)
          Positioned.fill(
            key: const ValueKey('selMenu'),
            child: CustomSingleChildLayout(
              // con la manija de rotar arriba, la barrita se sube para no taparla
              delegate: _MenuLayout(
                max(0.0, r.left * scale),
                r.top * scale - 8 - (canRotate ? 40 : 0),
                r.bottom * scale + 8,
              ),
              child: Listener(
                behavior: HitTestBehavior.translucent,
                onPointerDown: _selUiDown,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: SelectionMenu(
                    onCopy: () {
                      _copySel();
                      snack(
                        context,
                        context.l10n.editorCopied,
                        duration: const Duration(milliseconds: 1200),
                        width: 260,
                      );
                    },
                    onCut: () {
                      _copySel();
                      _deleteSel();
                    },
                    onDuplicate: _duplicateSel,
                    onDelete: _deleteSel,
                    onRename:
                        sel.strokes.isEmpty &&
                            sel.texts.isEmpty &&
                            sel.items.length == 1 &&
                            sel.itemsOf(doc).any((i) => i.type == 'audio')
                        ? _renameSel
                        : null,
                    onStraighten: sel.textsOf(doc).any((t) => t.transformed) ? _straightenSel : null,
                    onLink: sel.itemsOf(doc).any((i) => i.type == 'link') ? null : _linkSel,
                    onEditLink: _singleLink != null ? _editLinkSel : null,
                    onRemoveLink: _singleLink != null ? _deleteSel : null,
                    onClose: _clearSel,
                    onOrder: _reorderSel,
                  ),
                ),
              ),
            ),
          ),
        if (box != null)
          SelectionHandles(
            key: const ValueKey('selHandles'), // la misma al pasar de quieta a arrastrada: no pierde el gesto
            corners: [
              for (final c in [box.topLeft, box.topRight, box.bottomRight, box.bottomLeft]) px(c),
            ],
            sides: sides,
            topMid: canRotate ? topMid : null,
            rotateAt: canRotate ? topMid! + up * 34 : null,
            onPointerDown: _selUiDown,
            onStart: _handleStart,
            onUpdate: (_, g) => _handleUpdate(g),
            onEnd: _handleEnd,
          ),
        // los grados del giro, solo mientras se rota (sobre la manija, siguiendo el giro)
        if (drag != null && drag.handle == Handle.rotate && canRotate && box != null)
          Builder(
            builder: (context) {
              final cs = Theme.of(context).colorScheme;
              final at = topMid! + up * 64;
              return Positioned(
                key: const ValueKey('rotateAngle'),
                left: at.dx - 40,
                top: at.dy - 14,
                width: 80,
                height: 28,
                child: IgnorePointer(
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(color: cs.inverseSurface, borderRadius: BorderRadius.circular(14)),
                      child: Text(
                        angleLabel(xf.angle),
                        key: const Key('rotateAngleText'),
                        style: TextStyle(
                          color: cs.onInverseSurface,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }

  /// De abajo hacia arriba: papel, y después todo en el orden de dibujo (un solo orden para trazos,
  /// textos y elementos), y arriba la capa en vivo.
  ///
  /// Rendimiento: la tinta no se dibuja trazo por trazo en widgets, y solo se arma lo que se ve.
  /// - Solo hay widgets de las hojas del rango [_range] (las visibles más un margen). Además quedan armados,
  ///   aunque estén lejos, los textos y notas con foco, lo seleccionado, los audios y lo de una hoja de arriba
  ///   que se pasa a las armadas ("extras", al final del orden).
  /// - Cada hoja tiene sus propias tandas ([ZRun]) y cada tanda de tinta es una capa con caché ([RepaintBoundary])
  ///   del tamaño de UNA hoja, recortada a ella. Un trazo que cruza de una hoja a otra está en las tandas de las dos.
  ///   Una hoja normal tiene una sola tanda; cada imagen, nota o texto "en el medio" de su tinta suma una capa.
  /// - Cada hoja repinta con su propia versión ([_verOf]): borrar o dibujar en una no toca las otras.
  /// Los widgets llevan clave para conservar su estado (campos de texto, audio) al reordenarse o pasar de hoja.
  Widget _layers(bool textMode) => trace('ON layers', () => _layersImpl(textMode));

  Widget _layersImpl(bool textMode) {
    final first = _range.first, last = _range.last;
    final rangeTop = first * kSheetStep;
    final fixed = <String>{...sel.texts, ...sel.items, ..._stickyFocus};
    final focusedText = texts.focused?.block.id;
    if (focusedText != null) fixed.add(focusedText);
    trace('ON fillRuns', () => _fillRuns(first, last));
    _updatePrefetch();
    // lo que está armado fuera de las hojas del rango (textos / notas con foco, lo seleccionado, audios, desbordes de arriba)
    final extras = <Layered>[];
    for (final it in doc.items.values) {
      final k = doc.sheetOfY(it.y);
      if (k >= first && k <= last) continue;
      if (fixed.contains(it.id) || it.type == 'audio' || (k < first && it.y + it.h > rangeTop)) extras.add(it);
    }
    for (final t in doc.texts.values) {
      final k = doc.sheetOfY(t.y);
      if (k >= first && k <= last) continue;
      if (fixed.contains(t.id) || (k < first && t.y + _textExtent(t) > rangeTop)) extras.add(t);
    }
    return Listener(
      onPointerHover: (e) => _hover = _toPage(e.localPosition),
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: _up,
      onPointerCancel: _up,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: textMode ? _tapPage : null,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: doc.nb.canvas
                      ? CanvasPainter(doc.sheets.isEmpty ? '#fffefb' : doc.sheets.first.paper, doc.h, doc.width, scale)
                      : SheetPainter(doc.sheets, scale, first, last),
                ),
              ),
            ),
            // fondos de imagen: la imagen que no está todavía (sin sincronizar) no muestra nada
            for (var k = first; k <= last; k++)
              if (!doc.nb.canvas && doc.sheets[k].bg == 'image' && doc.sheets[k].image != null)
                Positioned(
                  key: ValueKey('bgImage-${doc.sheets[k].id}'),
                  left: 0,
                  top: k * kSheetStep * scale,
                  width: kW * scale,
                  height: kSheetH * scale,
                  child: IgnorePointer(
                    child: Image.file(
                      widget.store.media(doc.sheets[k].image!),
                      fit: BoxFit.contain,
                      cacheWidth: 1600,
                      gaplessPlayback: true,
                      filterQuality: FilterQuality.medium,
                      errorBuilder: (_, _, _) => const SizedBox(),
                    ),
                  ),
                ),
            for (var k = first; k <= last; k++) ...[
              if (!doc.isLoadedAt(k)) _loadingMark(k),
              for (final (i, run) in _sheetRuns[doc.sheets[k].id]!.indexed) ..._runWidgets(run, i, textMode, k),
            ],
            for (final (i, run) in splitHighlighters(zRuns(sortByZ(extras))).indexed) _run(run, i, textMode, -1),
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    // método y no closure: tiene que leer el trazo en curso al pintar, no al armar
                    painter: LivePainter(_paintLive, scale, liveTick),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Rehace las tandas ([ZRun]) de las hojas [first]..[last] que no están en [_sheetRuns] (cambiaron o recién se arman).
  /// Una sola pasada por los trazos para todas las que faltan, sin ordenar todo el cuaderno: solo se ordena lo de cada hoja.
  /// Las hojas que siguen igual no cuestan nada (la lista y sus tandas se reusan, y con eso el painter no repinta).
  void _fillRuns(int first, int last) {
    if (_runsCount != doc.sheetCount) {
      _sheetRuns.clear(); // se agregaron o sacaron hojas
      _sheetTiles.clear();
      _runsCount = doc.sheetCount;
    }
    final missing = [
      for (var k = first; k <= last; k++)
        if (!_sheetRuns.containsKey(doc.sheets[k].id)) k,
    ];
    if (missing.isEmpty) return;
    final lo = missing.first, hi = missing.last;
    final buckets = {for (final k in missing) k: <Layered>[]};
    for (final s in doc.strokes.values) {
      final b = s.bounds;
      for (var k = max(lo, doc.sheetOfY(b.top)); k <= min(hi, doc.sheetOfY(b.bottom)); k++) {
        if (b.overlaps(doc.bandRect(k))) buckets[k]?.add(s);
      }
    }
    for (final it in doc.items.values) {
      buckets[doc.sheetOfY(it.y)]?.add(it);
    }
    for (final t in doc.texts.values) {
      buckets[doc.sheetOfY(t.y)]?.add(t);
    }
    buckets.forEach((k, els) => _sheetRuns[doc.sheets[k].id] = splitHighlighters(zRuns(sortByZ(els))));
  }

  /// Aviso (sin animación) en una hoja visible que todavía no se leyó de disco: se ve el papel y nada más.
  Widget _loadingMark(int k) => Positioned(
    key: ValueKey('loading-${doc.sheets[k].id}'),
    left: 0,
    top: k * kSheetStep * scale,
    width: doc.width * scale,
    height: 120 * scale,
    child: IgnorePointer(
      child: Center(
        child: Text(
          context.l10n.editorLoadingSheet(k + 1),
          style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: .55), fontSize: 14),
        ),
      ),
    ),
  );

  /// Alto de más para un texto (unidades), sin medirlo: sirve para saber si un texto de una hoja de arriba
  /// llega hasta las hojas armadas. Pasarse solo arma un texto de más.
  double _textExtent(TextBlock t) {
    var lines = 0.0;
    for (final p in t.body.paras) {
      lines += max(1, (p.length * 26 / max(1.0, t.w)).ceil());
    }
    return (lines + 1) * doc.lineAt(t.y) * 1.8;
  }

  /// Los widgets de una tanda: uno solo, salvo la tinta de un lienzo, que va partida en columnas (ver [_inkTile]).
  List<Widget> _runWidgets(ZRun run, int i, bool textMode, int sheet) {
    final strokes = run.strokes;
    if (strokes == null || !doc.nb.canvas) return [_run(run, i, textMode, sheet)];
    final id = doc.sheets[sheet].id;
    final tiles = _sheetTiles.putIfAbsent(id, () => {}).putIfAbsent(i, () {
      final m = <int, List<Stroke>>{};
      for (final s in strokes) {
        final b = s.bounds;
        for (var j = max(0, (b.left / kCanvasTileW).floor()); j <= max(0, (b.right / kCanvasTileW).floor()); j++) {
          (m[j] ??= []).add(s);
        }
      }
      return m;
    });
    final r = doc.bandRect(sheet);
    return [
      for (final j in (tiles.keys.toList()..sort()))
        if (j >= _colRange.first && j <= _colRange.last) // solo las columnas cerca del visor (ver [_calcColRange])
          _inkTile(
            run,
            i,
            id,
            Rect.fromLTRB(
              j * kCanvasTileW,
              r.top,
              j * kCanvasTileW + kCanvasTileW > r.right && j * kCanvasTileW < r.right
                  ? r.right
                  : j * kCanvasTileW + kCanvasTileW,
              r.bottom,
            ),
            tiles[j]!,
            tileId(id, j),
            'ink-$id-$i-c$j',
          ),
    ];
  }

  Widget _inkTile(ZRun run, int i, String id, Rect r, List<Stroke> strokes, String sheetId, String key) {
    return Positioned(
      key: ValueKey(key),
      left: r.left * scale,
      top: r.top * scale,
      width: r.width * scale,
      height: r.height * scale,
      child: IgnorePointer(
        child: RepaintBoundary(
          child: CustomPaint(
            painter: InkPainter(
              doc,
              strokes,
              r,
              scale,
              _verOf(id),
              () => sel.moving ? sel.strokes : (_shapeEdit != null ? {_shapeEdit!.id} : const {}),
              cache: _imgs,
              cacheKey: key,
              sheetId: sheetId,
              dpr: _dpr,
              maxPx: 2 * _viewW * _dpr,
              multiply: run.multiply,
            ),
            // la tanda multiplicada no se rasteriza aparte: perdería la mezcla con el PDF de abajo
            isComplex: !run.multiply,
            willChange: run.multiply,
          ),
        ),
      ),
    );
  }

  /// [sheet]: índice de la hoja de la tanda de tinta (-1 en los extras, que nunca llevan tinta).
  Widget _run(ZRun run, int i, bool textMode, int sheet) {
    final strokes = run.strokes;
    if (strokes != null) {
      final id = doc.sheets[sheet].id;
      return _inkTile(run, i, id, doc.bandRect(sheet), strokes, id, 'ink-$id-$i');
    }
    final e = run.single;
    if (e is Item) {
      return ItemView(
        key: ValueKey('item-${e.id}'),
        item: e,
        file: widget.store.media(e.file ?? ''),
        scale: scale,
        textMode: textMode,
        selected: sel.items.contains(e.id),
        onStickyChanged: (v) {
          e.text = v;
          doc.markDirtyElement(e);
          _saveSoon(e.id, const Duration(milliseconds: 350));
        },
        onStickyFocus: (f) => f ? _stickyFocus.add(e.id) : _stickyFocus.remove(e.id),
        recorder: widget.recorder,
        onStopRecording: widget.onStopRecording,
      );
    }
    return _textBlock(e as TextBlock, textMode);
  }

  void _paintLive(Canvas c) => paintLiveLayer(
    c,
    doc: doc,
    scale: scale,
    sel: sel,
    live: _cover ?? live ?? _shapeEdit,
    eraserAt: eraserAt,
    eraserRadius: ts.eraserRadius,
    visible: _visiblePage(),
    outline: _outline ??= buildOutline(doc.nb),
  );

  Widget _textBlock(TextBlock t, bool textMode) {
    final ed = texts.editor(t.id);
    if (ed == null) return const SizedBox.shrink();
    return TextBlockView(
      key: ValueKey('text-${t.id}'),
      block: t,
      editor: ed,
      scale: scale,
      line: doc.lineAt(t.y),
      textMode: textMode,
      selected: sel.texts.contains(t.id),
      onHandleDrag: (delta) => setState(() {
        doc.markDirtyElement(t);
        t.x = (t.x + delta.dx / scale).clamp(0.0, doc.width - 60);
        t.y = max(0.0, t.y + delta.dy / scale);
        if (!t.transformed) t.w = min(t.w, doc.width - t.x - 10).clamp(120.0, doc.width);
        doc.markDirtyElement(t);
      }),
      onHandleDragEnd: () => setState(() {
        doc.markDirtyElement(t);
        if (!t.transformed) t.y = doc.snapTextY(t.y);
        doc.markDirtyElement(t);
        _growIfNeeded(t.y, right: t.x + t.w);
        _changed();
      }),
    );
  }
}

/// Ubica la barrita de la selección en ([x], [y]), corrida a la izquierda si no entra en el ancho de la hoja
/// (con los filtros de tinta / resaltador es larga; fuera del ancho de la hoja no recibiría toques).
class _MenuLayout extends SingleChildLayoutDelegate {
  final double x, top, bottom;
  _MenuLayout(this.x, this.top, this.bottom);
  @override
  BoxConstraints getConstraintsForChild(BoxConstraints c) => BoxConstraints.loose(c.biggest);
  @override
  Offset getPositionForChild(Size size, Size child) =>
      Offset(x.clamp(0.0, max(0.0, size.width - child.width)), top - child.height >= 0 ? top - child.height : bottom);
  @override
  bool shouldRelayout(_MenuLayout o) => o.x != x || o.top != top || o.bottom != bottom;
}
