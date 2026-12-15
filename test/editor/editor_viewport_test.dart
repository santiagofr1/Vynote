import 'package:apuntes/core/domain/domain.dart';
import 'package:apuntes/features/editor/page_editor/editor_viewport.dart';
import 'package:apuntes/features/editor/page_editor/viewport.dart';
import 'package:flutter_test/flutter_test.dart';

NotebookDoc _doc(int n, {bool canvas = false}) {
  final nb = Notebook.create('t');
  while (nb.sheets.length < n) {
    nb.sheets.add(nb.newSheet());
  }
  if (canvas) nb.canvas = true;
  return NotebookDoc(nb);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  EditorViewport make(NotebookDoc doc, {int initial = 4}) {
    final vp = EditorViewport(doc: () => doc, initialSheet: () => initial)
      ..layout = SheetLayout(800, 1);
    vp.viewH = kSheetH * vp.scale; // el alto de una hoja, en píxeles
    addTearDown(vp.dispose);
    return vp;
  }

  test('calcRange parte de la hoja inicial cuando todavía no hay scroll', () {
    final vp = make(_doc(10));
    final r = vp.calcRange();
    expect(r.first, lessThanOrEqualTo(4));
    expect(r.last, greaterThanOrEqualTo(4));
  });

  test('visibleSheets con el alto de una hoja da una o dos hojas alrededor de la inicial', () {
    final vp = make(_doc(10));
    final v = vp.visibleSheets();
    expect(v.first, inInclusiveRange(3, 4));
    expect(v.last, inInclusiveRange(4, 5));
    expect(v.last - v.first, lessThanOrEqualTo(1)); // una o dos
  });

  test('mostVisibleSheet es la hoja inicial', () {
    expect(make(_doc(10)).mostVisibleSheet, 4);
  });

  test('calcColRange en un cuaderno que no es lienzo da (0, 0)', () {
    expect(make(_doc(10)).calcColRange(), (first: 0, last: 0));
  });
}
