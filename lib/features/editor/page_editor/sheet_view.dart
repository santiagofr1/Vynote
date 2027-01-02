part of 'page_editor.dart';

extension SheetView on PageEditorState {
  /// Visor: scroll vertical y horizontal con la página centrada, y los avisos flotantes.
  Widget _canvasArea() {
    final cs = Theme.of(context).colorScheme;
    return Container(
      // en escritorio se ve el fondo de cristal alrededor de la hoja
      color: widget.externalToolbar ? null : cs.surfaceContainerLow,
      child: LayoutBuilder(
        builder: (context, box) {
          vp.layout = SheetLayout(box.maxWidth, ts.zoom, units: doc.width);
          vp.viewH = box.maxHeight;
          vp.viewW = box.maxWidth;
          _applyZoomScroll();
          _keepPlaceOnResize();
          vp.dpr = View.of(context).devicePixelRatio;
          _syncMeshFeather();
          trace('ON canvas range+sync', () {
            vp.range = vp.calcRange();
            vp.colRange = vp.calcColRange();
            _kickWarm();
            loader.request();
          });
          final sheetSize = Size(vp.layout.sheetWidth, doc.h * scale);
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
                        controller: vp.scroll,
                        physics: physics,
                        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.manual,
                        child: ScrollConfiguration(
                          behavior: ScrollConfiguration.of(context).copyWith(
                            dragDevices: {if (!ts.zoomLocked) PointerDeviceKind.touch, PointerDeviceKind.trackpad},
                            scrollbars: true,
                          ),
                          child: SingleChildScrollView(
                            controller: vp.hscroll,
                            scrollDirection: Axis.horizontal,
                            physics: physics,
                            child: SizedBox(
                              width: vp.layout.contentWidth,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const SizedBox(height: kTopPad),
                                  Padding(
                                    padding: EdgeInsets.only(left: vp.layout.sheetLeft),
                                    child: SizedBox.fromSize(key: _sheetKey, size: sheetSize, child: _sheet()),
                                  ),
                                  if (doc.nb.canvas)
                                    const SizedBox(height: 70) // el lienzo crece solo: no hay que agregar hojas
                                  else
                                    SizedBox(
                                      width: vp.layout.contentWidth,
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
                  controller: vp.scroll,
                  label: doc.nb.canvas
                      ? null
                      : () => context.l10n.editorScrollerLabel(visibleSheet + 1, doc.sheetCount),
                ),
              ),
              Positioned(left: 0, right: 0, bottom: 28, child: Center(child: PullIndicator(pull))),
              if (texts.target != null && !widget.externalToolbar)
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
    final textMode = ts.tool == Tool.text && !widget.readOnly; // en modo lectura los textos no se tocan
    final idle = !sel.isEmpty && !sel.moving;
    final r = idle ? sel.bounds(doc) : null;
    // las manijas siguen a la transformación en curso (mientras se mueve a mano, no se ven)
    final drag = sel.drag;
    final handled = !sel.isEmpty && (idle || (drag != null && drag.handle != Handle.move));
    final box = handled ? sel.bounds(doc) : null;
    // una nota adhesiva no gira: con una elegida no se ofrece rotar, que si no giraría solo lo escrito encima (#69)
    final canRotate =
        (sel.strokes.isNotEmpty || sel.texts.isNotEmpty) && !sel.itemsOf(doc).any((it) => it.type == 'sticky');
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
        if (r != null) _selectionMenu(r, canRotate),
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
          _rotateAngleLabel(topMid!, up, xf.angle),
      ],
    );
  }

  /// La selección son solo notas adhesivas y lo que viaja con ellas (se les puede cambiar el color, #78 y #69).
  bool get _onlyStickies {
    final notes = [
      for (final i in sel.itemsOf(doc))
        if (i.type == 'sticky') i.id,
    ];
    if (notes.isEmpty) return false;
    final group = Selection()
      ..replace(items: notes)
      ..addStickyRiders(doc, skipText: _flowSkip);
    return group.allIds.containsAll(sel.allIds);
  }

  /// El color de las notas elegidas si es el mismo en todas; si no, null.
  String? get _stickyColorOfSel {
    if (!_onlyStickies) return null;
    final cs = {
      for (final i in sel.itemsOf(doc))
        if (i.type == 'sticky') i.color,
    };
    return cs.length == 1 ? cs.first : null;
  }

  /// La barrita de la selección (copiar, cortar, duplicar, links...) sobre el recuadro [r]; con la manija de rotar arriba se sube.
  Widget _selectionMenu(Rect r, bool canRotate) => Positioned.fill(
    key: const ValueKey('selMenu'),
    child: CustomSingleChildLayout(
      // con la manija de rotar arriba, la barrita se sube para no taparla
      delegate: _MenuLayout(max(0.0, r.left * scale), r.top * scale - 8 - (canRotate ? 40 : 0), r.bottom * scale + 8),
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: _selUiDown,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: SelectionMenu(
            onCopy: () {
              _copySel();
              snack(context, context.l10n.editorCopied, duration: const Duration(milliseconds: 1200), width: 260);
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
            onStickyColor: _onlyStickies ? _setStickyColorSel : null,
            stickyColor: _stickyColorOfSel,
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
  );

  /// Los grados del giro, sobre la manija de rotar y siguiendo el giro.
  Widget _rotateAngleLabel(Offset topMid, Offset up, double angle) => Builder(
    builder: (context) {
      final cs = Theme.of(context).colorScheme;
      final at = topMid + up * 64;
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
                angleLabel(angle),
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
  );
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
