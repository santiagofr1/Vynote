import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/domain/domain.dart';
import '../../../core/theme/metrics.dart';
import '../../../data/font_library.dart';
import '../../../l10n/l10n.dart';
import '../../../shared/widgets/ribbon_groups.dart';
import '../tools/rich_editing/rich_editing.dart';
import '../tools/text_blocks.dart';
import 'font_ui.dart';
import 'format_bar.dart' show kFormatHighlights, kFormatTextColors;

/// Controles de formato de texto en UNA fila, para la cinta de escritorio (el equivalente de la `FormatBar` táctil).
/// Actúan sobre el bloque con foco de [fields]; si no hay ninguno, no dibujan nada. Los botones no toman el foco (el
/// bloque sigue escribiendo) y las paletas / la lista de tamaños / los estilos se abren en un menú debajo del botón.
class FormatControls extends StatefulWidget with RibbonGrouped {
  final TextFields fields;
  const FormatControls({super.key, required this.fields});

  @override
  State<FormatControls> createState() => _FormatControlsState();
}

class _FormatControlsState extends State<FormatControls> {
  final _style = MenuController(), _color = MenuController(), _hl = MenuController(), _size = MenuController();
  final _font = MenuController();

  /// Un nodo de foco por menú, solo para pasarlo como `childFocusNode`: con él, el `MenuAnchor` de material_ui no se lleva
  /// el foco al abrir (sin él se lo saca al texto, la cinta pierde el bloque y el menú se cierra solo).
  late final _menuFocus = {
    for (final c in [_style, _color, _hl, _size, _font]) c: FocusNode(debugLabel: 'menú de formato', skipTraversal: true, canRequestFocus: false),
  };

  @override
  void dispose() {
    for (final n in _menuFocus.values) {
      n.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return TextFieldTapRegion(
      child: ValueListenableBuilder<int>(
        valueListenable: widget.fields.tick,
        builder: (context, _, _) {
          final ed = widget.fields.target;
          if (ed == null) return const SizedBox.shrink();
          return RibbonGroups(children: [if (ed.across != null) ..._across(ed, cs), ..._row(ed, cs)]);
        },
      ),
    );
  }

  List<Widget> _row(BlockEditor ed, ColorScheme cs) {
    final l = context.l10n;
    final p = ed.activePara;
    Widget fmt(String k, IconData i, String tip, Fmt f) => _btn(cs, 'ribbon-fmt-$k', i, tip, ed.fmtActive(f), () => ed.toggleFmt(f));
    Widget list(String k, IconData i, String tip, ListKind kind) =>
        _btn(cs, 'ribbon-fmt-$k', i, tip, p.list == kind, () => ed.setList(kind));
    Widget al(String k, IconData i, String tip, ParaAlign a) => _btn(cs, 'ribbon-fmt-$k', i, tip, p.align == a, () => ed.setAlign(a));
    final c = ed.currentColor, h = ed.currentHighlight;
    final auto = autoPt(ed.line), cur = ed.currentSize;
    final sizeLabel = cur != null ? _pt(cur) : (ed.mixedSize ? '' : _pt(auto));
    return [
      fmt('bold', Symbols.format_bold, l.formatBold, Fmt.bold),
      fmt('italic', Symbols.format_italic, l.formatItalic, Fmt.italic),
      fmt('underline', Symbols.format_underlined, l.formatUnderline, Fmt.underline),
      fmt('strike', Symbols.format_strikethrough, l.formatStrike, Fmt.strike),
      _sep(cs),
      _menu(
        _color,
        (open) => _btn(cs, 'ribbon-fmt-color', Symbols.format_color_text, l.formatColor, false, open, dot: c == null ? null : Color(c)),
        [_palette(cs, _color, kFormatTextColors, 'color', 'color-auto', ed.setColor)],
      ),
      _menu(
        _hl,
        (open) => _btn(cs, 'ribbon-fmt-hl', Symbols.format_ink_highlighter, l.formatHighlight, false, open, dot: h == null ? null : Color(h)),
        [_palette(cs, _hl, kFormatHighlights, 'hl', 'hl-none', ed.setHighlight)],
      ),
      _sep(cs),
      _btn(cs, 'ribbon-fmt-size-down', Symbols.text_decrease, l.formatSizeDown, false, () => ed.stepSize(-1, auto)),
      _menu(
        _size,
        (open) => _box(
          cs,
          'ribbon-fmt-size',
          Tooltip(
            message: l.formatSizeAuto,
            child: Container(
              width: 40,
              alignment: Alignment.center,
              child: Text(
                sizeLabel,
                style: TextStyle(fontSize: 13, fontStyle: cur == null ? FontStyle.italic : null, color: cs.onSurfaceVariant),
              ),
            ),
          ),
          open,
        ),
        [
          _item(cs, const Key('fmt-size-auto'), l.formatSizeAuto, cur == null, () {
            _size.close();
            ed.setSize(null);
          }),
          for (final n in kSizes)
            _item(cs, Key('fmt-size-${_pt(n)}'), _pt(n), cur == n, () {
              _size.close();
              ed.setSize(n);
            }),
        ],
      ),
      _btn(cs, 'ribbon-fmt-size-up', Symbols.text_increase, l.formatSizeUp, false, () => ed.stepSize(1, auto)),
      _sep(cs),
      _fontMenu(ed, cs),
      _sep(cs),
      _menu(
        _style,
        (open) => _box(
          cs,
          'ribbon-fmt-style',
          Padding(
            padding: const EdgeInsets.only(left: 10, right: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_styleName(p.style), style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
                Icon(Symbols.arrow_drop_down, size: 20, weight: 300, color: cs.onSurfaceVariant),
              ],
            ),
          ),
          open,
        ),
        [
          for (final s in ParaStyle.values)
            _item(cs, Key('ribbon-fmt-style-${s.name}'), _styleName(s), p.style == s, () {
              _style.close();
              ed.setParaStyle(s);
            }),
        ],
      ),
      _sep(cs),
      list('bullet', Symbols.format_list_bulleted, l.formatBullets, ListKind.bullet),
      list('numbered', Symbols.format_list_numbered, l.formatNumbered, ListKind.numbered),
      list('check', Symbols.checklist, l.formatTodo, ListKind.checklist),
      _sep(cs),
      _btn(cs, 'ribbon-fmt-outdent', Symbols.format_indent_decrease, l.formatOutdent, false, () => ed.indentBy(-1)),
      _btn(cs, 'ribbon-fmt-indent', Symbols.format_indent_increase, l.formatIndent, false, () => ed.indentBy(1)),
      _sep(cs),
      al('left', Symbols.format_align_left, l.formatAlignLeft, ParaAlign.left),
      al('center', Symbols.format_align_center, l.formatCenter, ParaAlign.center),
      al('right', Symbols.format_align_right, l.formatAlignRight, ParaAlign.right),
      al('justify', Symbols.format_align_justify, l.formatJustify, ParaAlign.justify),
    ];
  }

  /// Menú de la fuente: el nombre de la actual escrito con ella (vacío si la selección mezcla) y la lista debajo.
  Widget _fontMenu(BlockEditor ed, ColorScheme cs) {
    final l = context.l10n;
    final cur = ed.currentFont;
    return ListenableBuilder(
      listenable: FontLibrary.instance,
      builder: (context, _) => _menu(
        _font,
        (open) => _box(
          cs,
          'ribbon-fmt-font',
          Tooltip(
            message: l.formatFont,
            waitDuration: kTooltipWait,
            child: Container(
              width: 130,
              padding: const EdgeInsets.only(left: 10, right: 2),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      ed.mixedFont ? '' : fontLabel(context, cur),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontStyle: cur == null ? FontStyle.italic : null,
                        color: cs.onSurfaceVariant,
                      ).merge(fontPreviewStyle(cur)),
                    ),
                  ),
                  Icon(Symbols.arrow_drop_down, size: 20, weight: 300, color: cs.onSurfaceVariant),
                ],
              ),
            ),
          ),
          open,
        ),
        [
          _item(cs, const Key('fmt-font-auto'), l.fontAuto, cur == null, () {
            _font.close();
            ed.setFont(null);
          }),
          for (final f in [...kBuiltinFonts.map((b) => (b.id, b.name)), ...FontLibrary.instance.userFonts.map((u) => (u.id, u.name))])
            _item(cs, Key('fmt-font-${f.$1}'), f.$2, cur == f.$1, () {
              _font.close();
              ed.setFont(f.$1);
            }, labelStyle: fontPreviewStyle(f.$1)),
          _item(cs, const Key('fmt-font-import'), l.fontImport, false, () async {
            _font.close();
            final target = ed; // el editor puede cambiar mientras se elige el archivo
            final id = await pickAndImportFont(context);
            if (id != null && mounted && widget.fields.target == target) target.setFont(id);
          }, icon: Symbols.upload_file),
        ],
      ),
    );
  }

  String _styleName(ParaStyle s) => switch (s) {
    ParaStyle.title => context.l10n.formatTitle,
    ParaStyle.subtitle => context.l10n.formatSubtitle,
    _ => context.l10n.formatNormal,
  };

  /// Copiar / cortar / borrar sobre la selección que cruza párrafos, antes de todo.
  List<Widget> _across(BlockEditor ed, ColorScheme cs) {
    final l = context.l10n;
    return [
      _btn(cs, 'across-copy', Symbols.content_copy, l.commonCopy, false, ed.copyAcross, label: l.commonCopy),
      _btn(cs, 'across-cut', Symbols.content_cut, l.formatCut, false, ed.cutAcross, label: l.formatCut),
      _btn(cs, 'across-delete', Symbols.delete, l.commonDelete, false, ed.deleteAcross, label: l.commonDelete),
      _sep(cs),
    ];
  }

  String _pt(double pt) => pt == pt.roundToDouble() ? '${pt.round()}' : pt.toStringAsFixed(1);

  /// Botón con menú debajo. Los hijos del menú van dentro de un `TextFieldTapRegion` para que tocarlos no desenfoque.
  Widget _menu(MenuController c, Widget Function(VoidCallback open) button, List<Widget> children) => MenuAnchor(
    controller: c,
    childFocusNode: _menuFocus[c],
    consumeOutsideTap: false,
    style: MenuStyle(
      padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 6, horizontal: 6)),
      backgroundColor: WidgetStatePropertyAll(Theme.of(context).colorScheme.surfaceContainerHigh),
    ),
    menuChildren: [TextFieldTapRegion(child: Column(mainAxisSize: MainAxisSize.min, children: children))],
    builder: (context, ctl, _) => button(() => ctl.isOpen ? ctl.close() : ctl.open()),
  );

  Widget _palette(ColorScheme cs, MenuController ctl, List<int> colors, String prefix, String autoKey, void Function(int?) set) {
    Widget swatch(Key k, Color? c, int? v) => InkWell(
      key: k,
      canRequestFocus: false,
      customBorder: const CircleBorder(),
      onTap: () {
        ctl.close();
        set(v);
      },
      child: Container(
        width: 20,
        height: 20,
        decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: cs.outline.withValues(alpha: .6))),
        child: c == null ? Icon(Symbols.format_color_reset, size: 14, color: cs.onSurfaceVariant) : null,
      ),
    );
    return SizedBox(
      width: 5 * 20 + 4 * 8 + 12,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            swatch(Key(autoKey), null, null),
            for (final c in colors) swatch(Key('$prefix-${c.toRadixString(16)}'), Color(c), c),
          ],
        ),
      ),
    );
  }

  Widget _item(ColorScheme cs, Key k, String label, bool on, VoidCallback onTap, {TextStyle? labelStyle, IconData? icon}) => InkWell(
    key: k,
    canRequestFocus: false,
    borderRadius: BorderRadius.circular(7),
    onTap: onTap,
    child: Container(
      height: 32,
      width: 180,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(color: on ? cs.secondaryContainer : null, borderRadius: BorderRadius.circular(7)),
      child: Row(
        children: [
          if (icon != null) ...[Icon(icon, size: 16, color: cs.onSurfaceVariant), const SizedBox(width: 6)],
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: on ? cs.onSecondaryContainer : cs.onSurfaceVariant).merge(labelStyle),
            ),
          ),
        ],
      ),
    ),
  );

  /// Corte de grupo (ver [RibbonGroups]).
  Widget _sep(ColorScheme cs) => const DeskDivider();

  /// Casilla de 32 px de alto sin foco, con [child] adentro.
  Widget _box(ColorScheme cs, String key, Widget child, VoidCallback onTap, {bool on = false}) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 1),
    child: Material(
      color: on ? cs.secondaryContainer : Colors.transparent,
      borderRadius: BorderRadius.circular(7),
      child: InkWell(
        key: ValueKey(key),
        canRequestFocus: false,
        borderRadius: BorderRadius.circular(7),
        onTap: onTap,
        child: SizedBox(height: 32, child: Center(child: child)),
      ),
    ),
  );

  Widget _btn(ColorScheme cs, String key, IconData icon, String tip, bool on, VoidCallback onTap, {Color? dot, String? label}) {
    final fg = on ? cs.onSecondaryContainer : cs.onSurfaceVariant;
    return Tooltip(
      message: tip,
      waitDuration: kTooltipWait,
      child: _box(
        cs,
        key,
        Padding(
          padding: EdgeInsets.symmetric(horizontal: label == null ? 6 : 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                alignment: Alignment.center,
                children: [
                  Icon(icon, size: 20, weight: 300, color: fg),
                  if (dot != null)
                    Positioned(
                      bottom: 0,
                      child: Container(width: 12, height: 3, decoration: BoxDecoration(color: dot, borderRadius: BorderRadius.circular(2))),
                    ),
                ],
              ),
              if (label != null) ...[const SizedBox(width: 6), Text(label, style: TextStyle(fontSize: 13, color: fg))],
            ],
          ),
        ),
        onTap,
        on: on,
      ),
    );
  }
}
