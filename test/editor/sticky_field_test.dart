import 'package:apuntes/core/theme/app_theme.dart';
import 'package:apuntes/features/editor/page_editor/items_layer.dart';
import 'package:apuntes/l10n/l10n.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('la nota adhesiva no muestra recuadro de campo de texto al enfocarla (#76)', (t) async {
    await t.pumpWidget(
      MaterialApp(
        theme: appTheme(ColorScheme.fromSeed(seedColor: Colors.deepPurple)),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: L.supportedLocales,
        locale: const Locale('es'),
        home: Scaffold(
          body: SizedBox(width: 300, height: 200, child: StickyField(text: 'hola', fontSize: 16, onChanged: (_) {})),
        ),
      ),
    );
    await t.tap(find.byType(TextField));
    await t.pump();
    expect(t.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus, isTrue);

    final deco = t.widget<TextField>(find.byType(TextField)).decoration!;
    expect(deco.focusedBorder, InputBorder.none);
    expect(deco.enabledBorder, InputBorder.none);
    final d = t.widget<InputDecorator>(find.byType(InputDecorator)).decoration;
    expect(d.focusedBorder, InputBorder.none);
    expect(d.filled, isNot(true));
  });
}
