// Driver del banco de costos (tool/costos.sh): guarda en build/costos/costos.json lo que el test deja en
// binding.reportData y repite la tabla en la consola (líneas "COSTOS ..."). Sin línea de tiempo.
import 'package:integration_test/integration_test_driver.dart';

Future<void> main() => integrationDriver(
      timeout: const Duration(hours: 2),
      writeResponseOnFailure: true,
      responseDataCallback: (data) async {
        await writeResponseData(data, testOutputFilename: 'costos', destinationDirectory: 'build/costos');
        for (final l in (data?['tabla'] as List? ?? const [])) {
          // ignore: avoid_print
          print('COSTOS $l');
        }
      },
    );
