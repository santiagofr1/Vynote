// ignore_for_file: prefer_initializing_formals
import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../../core/domain/domain.dart';
import '../../../core/domain/ports.dart';
import '../../../core/log.dart';
import '../../../core/trace.dart';

/// Hojas que se cargan de disco más allá del rango armado (de cada lado).
const kLoadMargin = 2;

/// Las hojas más lejos que esto del rango armado (de cada lado) se descargan (si se puede). Mayor que [kLoadMargin]:
/// así una hoja no se carga y se descarga en loop al scrollear de un lado a otro.
const kKeepMargin = 6;

void _defaultPostFrame(VoidCallback f) => WidgetsBinding.instance.addPostFrameCallback((_) => f());

/// Carga perezosa de hojas: pide a la [SheetStore] las del rango armado más un margen, y un rato después de scrollear
/// suelta las lejanas (salvo las que no se pueden soltar). No sabe de widgets: el editor le dice el rango y qué hojas
/// están fijadas.
class SheetLoader {
  SheetLoader({
    required SheetStore Function() store,
    required NotebookDoc Function() doc,
    required ({int first, int last}) Function() range,
    required Set<String> Function() pinned,
    required void Function(List<String> far) trimHistory,
    required VoidCallback onHealed,
    required bool Function() active,
    void Function(VoidCallback) postFrame = _defaultPostFrame,
  }) : _store = store,
       _doc = doc,
       _range = range,
       _pinned = pinned,
       _trimHistory = trimHistory,
       _onHealed = onHealed,
       _active = active,
       _postFrame = postFrame;

  final SheetStore Function() _store;
  final NotebookDoc Function() _doc;
  final ({int first, int last}) Function() _range;
  final Set<String> Function() _pinned;
  final void Function(List<String> far) _trimHistory;
  final VoidCallback _onHealed;
  final bool Function() _active;
  final void Function(VoidCallback) _postFrame;

  final _loading = <String>{}; // hojas que se están leyendo de disco
  ({int first, int last})? _syncedRange; // rango para el que ya se pidieron las hojas
  int _syncedCount = -1;
  bool _syncPending = false;
  Timer? _unloadTimer, _retryTimer;

  /// "Seleccionar todo el cuaderno" cargando hojas: ninguna se suelta mientras tanto.
  bool selectingAll = false;

  /// Hojas que se están leyendo de disco ahora.
  Set<String> get loading => Set.unmodifiable(_loading);

  /// Se pasó a otro cuaderno: lo que se estaba leyendo y el rango ya pedido no valen.
  void reset() {
    _loading.clear();
    _syncedRange = null;
  }

  /// Hace que el próximo [request] vuelva a pedir aunque el rango no haya cambiado.
  void invalidate() => _syncedRange = null;

  /// Pide cargar las hojas del rango armado más [kLoadMargin] de cada lado (en el próximo cuadro).
  void request() {
    if (_syncPending || !_active()) return;
    final doc = _doc();
    if (_syncedRange == _range() && _syncedCount == doc.sheetCount && !doc.hasMisplaced) return;
    _syncPending = true;
    _postFrame(() {
      _syncPending = false;
      if (_active()) syncNow();
    });
  }

  /// Pide ya las hojas del rango armado y su margen.
  void syncNow() => trace('ON syncLoaded', _syncLoadedImpl);

  void _syncLoadedImpl() {
    final doc = _doc(), range = _range();
    _syncedRange = range;
    _syncedCount = doc.sheetCount;
    final n = doc.sheetCount;
    final from = max(0, range.first - kLoadMargin), to = min(n - 1, range.last + kLoadMargin);
    // las del rango se piden de a una (la visible no espera a las del margen); las del margen, juntas
    final inRange = <String>[], margin = <String>[...doc.misplacedSheets];
    for (var k = from; k <= to; k++) {
      if (doc.isLoadedAt(k)) continue;
      (k >= range.first && k <= range.last ? inRange : margin).add(doc.sheets[k].id);
    }
    for (final batch in [
      for (final id in inRange) [id],
      margin,
    ]) {
      final ids = [
        for (final id in batch)
          if (!_loading.contains(id) && !doc.isLoaded(id)) id,
      ];
      if (ids.isEmpty) continue;
      _loading.addAll(ids);
      _store()
          .loadSheets(doc, ids)
          .then(
            (_) {},
            onError: (Object e) {
              Log.w('editor', 'no se pudieron cargar las hojas $ids', e);
              _retryTimer ??= Timer(const Duration(seconds: 2), () {
                _retryTimer = null;
                _syncedRange = null;
                request();
              });
            },
          )
          .whenComplete(() {
            _loading.removeAll(ids);
            if (_active()) scheduleUnload();
          });
    }
    scheduleUnload();
  }

  /// Hojas cargadas lejos del rango armado (más de [kKeepMargin] hojas).
  List<String> _farLoaded() {
    final doc = _doc(), range = _range();
    return [
      for (var k = 0; k < doc.sheetCount; k++)
        if (doc.isLoadedAt(k) && (k < range.first - kKeepMargin || k > range.last + kKeepMargin)) doc.sheets[k].id,
    ];
  }

  /// Un rato después de scrollear (y de que se guarde), suelta las hojas lejanas. Se reintenta unas veces si no se pudo.
  void scheduleUnload({int tries = 0}) {
    _unloadTimer?.cancel();
    if (!_active() || tries > 20 || _farLoaded().isEmpty) return;
    _unloadTimer = Timer(Duration(milliseconds: tries == 0 ? 1200 : 2500), () => _unloadFar(tries));
  }

  Future<void> _unloadFar(int tries) async {
    if (!_active()) return;
    if (selectingAll) return scheduleUnload(tries: tries + 1);
    final far = trace('ON farLoaded', _farLoaded);
    if (far.isEmpty) return;
    _trimHistory(far);
    final r = await _store().unloadSheets(_doc(), far, canUnload: (id) => _active() && !_pinned().contains(id));
    if (!_active()) return;
    if (r.healed.isNotEmpty) _onHealed(); // lo que no coincidía con el disco: que se guarde
    if (r.unloaded.length < far.length) scheduleUnload(tries: tries + 1); // algo no se pudo (sucia, guardando...)
  }

  /// Corre [then] cuando las hojas [ids] estén cargadas (las pide si hace falta).
  void whenLoaded(Iterable<String> ids, VoidCallback then) {
    final doc = _doc();
    final need = [
      for (final id in ids.toSet())
        if (!doc.isLoaded(id)) id,
    ];
    if (need.isEmpty) {
      then();
      return;
    }
    _store().loadSheets(doc, need).then((_) {
      if (_active() && need.every(doc.isLoaded)) then();
    }, onError: (Object e) => Log.w('editor', 'no se pudieron cargar $need', e));
  }

  /// Cancela los timers.
  void dispose() {
    _unloadTimer?.cancel();
    _retryTimer?.cancel();
  }
}
