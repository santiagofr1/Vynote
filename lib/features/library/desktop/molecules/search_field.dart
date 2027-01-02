import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/glass_style.dart';
import '../../../../l10n/l10n.dart';

/// El buscador de la barra de arriba, con su botón de borrar cuando hay texto.
class LibrarySearchField extends StatelessWidget {
  const LibrarySearchField({
    super.key,
    required this.controller,
    required this.focus,
    required this.onChanged,
    required this.onClear,
  });
  final TextEditingController controller;
  final FocusNode focus;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final g = GlassStyle.from(context);
    final l = context.l10n;
    OutlineInputBorder border(Color c, double w) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(kGlassControlRadius),
      borderSide: BorderSide(color: c, width: w),
    );
    return SizedBox(
      height: 36,
      child: TextField(
        key: const Key('deskLibSearch'),
        controller: controller,
        focusNode: focus,
        onChanged: onChanged,
        textAlignVertical: TextAlignVertical.center,
        style: TextStyle(fontSize: 13, color: g.text),
        decoration: InputDecoration(
          hintText: l.deskLibSearchHint,
          hintStyle: TextStyle(fontSize: 13, color: g.muted),
          isDense: true,
          visualDensity: VisualDensity.standard,
          constraints: const BoxConstraints.tightFor(height: 36),
          filled: true,
          fillColor: g.selected.withValues(alpha: g.selected.a * .5),
          contentPadding: const EdgeInsets.symmetric(vertical: 9),
          prefixIcon: Icon(Symbols.search, size: 17, weight: 300, color: g.muted),
          prefixIconConstraints: const BoxConstraints(minWidth: 40),
          suffixIcon: ListenableBuilder(
            listenable: controller,
            builder: (_, _) => controller.text.isEmpty
                ? const SizedBox.shrink()
                : IconButton(
                    key: const Key('deskLibSearchClear'),
                    tooltip: l.librarySearchClear,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                    onPressed: onClear,
                    icon: Icon(Symbols.close, size: 16, weight: 300, color: g.muted),
                  ),
          ),
          suffixIconConstraints: const BoxConstraints(minWidth: 30),
          border: border(g.edge, 1),
          enabledBorder: border(g.edge, 1),
          focusedBorder: border(Theme.of(context).colorScheme.primary, 2),
        ),
      ),
    );
  }
}
