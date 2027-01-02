import 'package:material_ui/material_ui.dart';

import '../../../../shared/widgets/auto_scroller.dart';
import '../../library_drag.dart';

/// Gestos de un elemento de la biblioteca de escritorio: un clic selecciona (al apretar, sin esperar a ver si es
/// doble), doble clic abre, clic derecho o mantener apretado abre las opciones y se puede arrastrar. [builder] sabe si
/// el mouse está encima o el elemento tiene el foco.
class ItemGesture extends StatefulWidget {
  const ItemGesture({
    super.key,
    required this.drag,
    required this.auto,
    required this.onSelect,
    required this.onOpen,
    required this.onMenu,
    required this.onHoldCancel,
    required this.builder,
  });
  final LibraryDrag drag;
  final AutoScroller auto;
  final VoidCallback onSelect, onOpen, onHoldCancel;
  final void Function(BuildContext item) onMenu;
  final Widget Function(BuildContext context, bool hover) builder;

  @override
  State<ItemGesture> createState() => _ItemGestureState();
}

class _ItemGestureState extends State<ItemGesture> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) => DragSource(
    data: widget.drag,
    onHold: widget.onMenu,
    onHoldCancel: widget.onHoldCancel,
    onMove: widget.auto.moved,
    onEnd: widget.auto.stop,
    child: Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => widget.onSelect(),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          hoverColor: Colors.transparent,
          highlightColor: Colors.transparent,
          splashColor: Colors.transparent,
          onHover: (v) => setState(() => _hover = v),
          onTap: () {},
          onDoubleTap: widget.onOpen,
          child: widget.builder(context, _hover),
        ),
      ),
    ),
  );
}
