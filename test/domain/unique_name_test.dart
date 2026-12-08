import 'package:apuntes/core/domain/domain.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('uniqueName: el nombre tal cual si está libre; si no, el primer número libre', () {
    expect(uniqueName('Cuaderno sin título', {}), 'Cuaderno sin título');
    expect(uniqueName('Cuaderno sin título', {'Física'}), 'Cuaderno sin título');
    expect(uniqueName('Cuaderno sin título', {'Cuaderno sin título'}), 'Cuaderno sin título 2');
    expect(
      uniqueName('Cuaderno sin título', {'Cuaderno sin título', 'Cuaderno sin título 2', 'Cuaderno sin título 4'}),
      'Cuaderno sin título 3',
    );
  });
}
