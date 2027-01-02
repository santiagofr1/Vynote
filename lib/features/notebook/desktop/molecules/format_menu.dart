import 'package:material_ui/material_ui.dart';

/// Botón de formato con un menú debajo que no le saca el foco al bloque de texto: el botón recibe [open] y los hijos
/// reciben [close].
class FormatMenu extends StatefulWidget {
  const FormatMenu({super.key, required this.button, required this.items});
  final Widget Function(VoidCallback open) button;
  final List<Widget> Function(VoidCallback close) items;

  @override
  State<FormatMenu> createState() => _FormatMenuState();
}

class _FormatMenuState extends State<FormatMenu> {
  final _menu = MenuController();

  /// Solo para pasarlo como `childFocusNode`: con él, el `MenuAnchor` no se lleva el foco al abrir.
  final _focus = FocusNode(debugLabel: 'menú de formato', skipTraversal: true, canRequestFocus: false);

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextFieldTapRegion(
    child: MenuAnchor(
      controller: _menu,
      childFocusNode: _focus,
      consumeOutsideTap: false,
      style: const MenuStyle(padding: WidgetStatePropertyAll(EdgeInsets.all(6))),
      menuChildren: [
        TextFieldTapRegion(
          child: Column(mainAxisSize: MainAxisSize.min, children: widget.items(_menu.close)),
        ),
      ],
      builder: (context, ctl, _) => widget.button(() => ctl.isOpen ? ctl.close() : ctl.open()),
    ),
  );
}
