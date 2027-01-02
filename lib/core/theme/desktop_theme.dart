import 'package:material_ui/material_ui.dart';

import 'glass_style.dart';

/// El tema de siempre llevado al estilo cristal: radios 14 (paneles, menús, diálogos, hojas) y 9 (controles), borde
/// fino y colores del cristal. Solo escritorio.
ThemeData desktopTheme(ThemeData t, GlassStyle g) {
  final panel = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(kGlassPanelRadius),
    side: BorderSide(color: g.edge),
  );
  final control = RoundedRectangleBorder(borderRadius: BorderRadius.circular(kGlassControlRadius));
  final button = ButtonStyle(shape: WidgetStatePropertyAll(control));
  OutlineInputBorder field([Color? c, double w = 1]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(kGlassControlRadius),
    borderSide: BorderSide(color: c ?? g.edge, width: w),
  );
  return t.copyWith(
    extensions: [g],
    dialogTheme: t.dialogTheme.copyWith(shape: panel, backgroundColor: g.solid),
    popupMenuTheme: t.popupMenuTheme.copyWith(shape: panel, color: g.solid),
    menuTheme: MenuThemeData(
      style: MenuStyle(shape: WidgetStatePropertyAll(panel), backgroundColor: WidgetStatePropertyAll(g.solid)),
    ),
    bottomSheetTheme: t.bottomSheetTheme.copyWith(
      backgroundColor: g.solid,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(kGlassPanelRadius)),
        side: BorderSide(color: g.edge),
      ),
    ),
    inputDecorationTheme: t.inputDecorationTheme.copyWith(
      border: field(),
      enabledBorder: field(),
      focusedBorder: field(t.colorScheme.primary, 1.5),
    ),
    filledButtonTheme: FilledButtonThemeData(style: button),
    outlinedButtonTheme: OutlinedButtonThemeData(style: button),
    textButtonTheme: TextButtonThemeData(style: button),
    listTileTheme: ListTileThemeData(shape: control),
    chipTheme: t.chipTheme.copyWith(shape: control),
    snackBarTheme: t.snackBarTheme.copyWith(shape: control),
    tooltipTheme: t.tooltipTheme.copyWith(
      decoration: BoxDecoration(
        color: t.colorScheme.inverseSurface,
        borderRadius: BorderRadius.circular(kGlassControlRadius),
      ),
    ),
  );
}
