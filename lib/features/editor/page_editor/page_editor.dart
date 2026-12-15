import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart' show PdfLink;

import '../../../core/domain/domain.dart';
import '../../../core/domain/ports.dart';
import '../../../core/log.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/metrics.dart';
import '../../../core/trace.dart';
import '../../../io/export.dart' show decodeImage;
import '../../../l10n/l10n.dart';
import '../../../platform/handwriting.dart';
import '../../../platform/system_clipboard.dart';
import '../../../platform/updates.dart' show CancelFlag;
import '../../../platform/voice_recorder.dart';
import '../../../rendering/ink_layers.dart';
import '../../../rendering/paper.dart';
import '../../../rendering/pdf_cover.dart';
import '../../../rendering/pdf_pages.dart';
import '../../../rendering/sheet_image_cache.dart';
import '../../../rendering/text_flow.dart';
import '../../../rendering/text_layout.dart';
import '../../../shared/dialogs/dialogs.dart';
import '../../../shared/widgets/auto_scroller.dart';
import '../../../shared/widgets/pixel_snap.dart';
import '../panels/context_menu.dart';
import '../panels/dock_layout.dart';
import '../panels/format_bar.dart';
import '../panels/heading_dialog.dart';
import '../panels/link_dialog.dart';
import '../panels/pen_panel/pen_panel.dart';
import '../panels/selection_menu.dart';
import '../panels/toolbar.dart';
import '../tools/eyedropper.dart';
import '../tools/history.dart';
import '../tools/ink.dart';
import '../tools/laser.dart';
import '../tools/pull_to_add.dart';
import '../tools/rich_editing/rich_editing.dart' show BlockEditor;
import '../tools/selection.dart';
import '../tools/selection_handles.dart';
import '../tools/slop_drag.dart';
import '../tools/text_blocks.dart';
import 'fast_scroller.dart';
import 'items_layer.dart';
import 'live_layer.dart';
import 'touch_gestures.dart';
import 'viewport.dart';
import 'wheel_zoom.dart';
import 'zoom_indicator.dart';

part 'desktop_api.dart';
part 'exact_shapes.dart';
part 'eyedropper_actions.dart';
part 'finger_gestures.dart';
part 'handle_drag.dart';
part 'ink_layers.dart';
part 'keyboard_shortcuts.dart';
part 'links.dart';
part 'outline.dart';
part 'pdf_corrector.dart';
part 'pen_input.dart';
part 'screen_api.dart';
part 'selection_actions.dart';
part 'sheet_loading.dart';
part 'sheet_view.dart';
part 'text_editing.dart';
part 'viewport_ranges.dart';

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
  final SheetStore store;
  final bool readOnly; // modo lectura: no se edita y no hay barra de herramientas
  final bool externalToolbar; // escritorio: las herramientas están en la cinta de afuera, el editor no dibuja su barra
  final int initialSheet; // hoja a la que se va al abrir
  final ValueNotifier<int>? sheetNotifier; // hoja que se está viendo (la actualiza el editor al scrollear)
  final VoidCallback onChanged; // cambió el cuaderno (hay que guardarlo)
  final VoidCallback onPrefsChanged; // cambiaron las herramientas (prefs.json)
  final VoidCallback? onCustomizeToolbar; // engranaje de la barra; sin él no se muestra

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
    this.externalToolbar = false,
    this.initialSheet = 0,
    this.sheetNotifier,
    required this.onChanged,
    required this.onPrefsChanged,
    this.onCustomizeToolbar,
  });

  @override
  State<PageEditor> createState() => PageEditorState();
}

class PageEditorState extends State<PageEditor> with TickerProviderStateMixin {
  void _set(VoidCallback fn) => setState(fn);

  /// Sube con cada cambio del editor (herramienta, colores, deshacer): la cinta de escritorio se redibuja con él.
  final chrome = ValueNotifier(0);

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    // si el cambio llega en pleno armado del árbol, la cinta se avisa recién al terminar el cuadro
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) chrome.value++;
      });
    } else {
      chrome.value++;
    }
  }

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

  // puntero láser: la estela vive solo en memoria (no toca el documento) y un ticker la desvanece
  final laser = LaserTrails();
  final laserTick = ValueNotifier(0); // repinta solo la capa del láser (no la capa en vivo)
  late final Ticker _laserTicker = createTicker(_laserTick);
  final Stopwatch _laserClock = Stopwatch()..start(); // reloj único de los eventos y del pintado
  Duration get _laserTime => _laserClock.elapsed;

  /// Arranca el ticker que desvanece la estela (si ya corre, no hace nada).
  void _laserKick() {
    if (!_laserTicker.isActive) _laserTicker.start();
  }

  void _laserTick(Duration _) {
    if (!laser.prune(_laserTime)) _laserTicker.stop();
    laserTick.value++;
  }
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
  String? _stickyToFocus; // nota que tiene que tomar el teclado al armarse (#63)
  final _flowPending = <String>{}; // textos a reacomodar entre hojas después de este cuadro (#53)
  DateTime? _wheelAddedAt; // última hoja agregada con la rueda (#57)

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
    _convertAll();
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
    // al entrar al modo lectura se suelta lo que se estaba editando
    if (widget.readOnly && !oldWidget.readOnly) {
      if (texts.anyFocused) FocusManager.instance.primaryFocus?.unfocus();
      if (!sel.isEmpty) _clearSel();
    }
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
      _convertAll();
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
    _laserTicker.dispose();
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
    laserTick.dispose();
    _zoomPillTimer?.cancel();
    stillPress.cancel();
    chrome.dispose();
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
    if (loaded) _convertFlow(doc.indexOfSheet(id)); // los textos viejos pasan al flujo de la hoja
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

  /// Dónde está el mouse (sin apretar) con la goma elegida: ahí se dibuja su contorno. null si salió de la hoja.
  Offset? _eraserHover;

  // modo "poner nota" (#68): la nota que sigue al mouse hasta el próximo clic o toque
  Item? _placing;
  Offset? _placeHover; // dónde está el mouse (en la hoja) mientras se pone: ahí va la nota fantasma
  DateTime? _placedAt; // cuándo se puso: el mismo clic no tiene que crear un texto
  int? _placedPointer; // el puntero que la puso (su _up no hace nada más)
  bool _gripDrag = false; // se arrastra una nota desde su agarradera (#69): al soltar sin mover no entra a escribir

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
  bool _sheetCheckPending = false;
  List<OutlineEntry>? _outline;
  // ---------------- armado ----------------
  @override
  Widget build(BuildContext context) => DockLayout(
    dock: ts.dock,
    hideToolbar: widget.readOnly || widget.externalToolbar,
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
      onCustomize: widget.onCustomizeToolbar,
    ),
    onDock: (d) {
      setState(() => ts.dock = d);
      widget.onPrefsChanged();
    },
  );
}
