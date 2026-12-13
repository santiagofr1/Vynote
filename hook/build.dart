import 'package:hooks/hooks.dart';
import 'package:native_toolchain_rust/native_toolchain_rust.dart';

/// Compila el crate de `native/vynote_crypto` (cifrado en Rust) y lo empaqueta como asset de código.
/// El `assetName` tiene que coincidir con el archivo de los bindings (`lib/sync/native_crypto_ffi.dart`).
void main(List<String> args) async {
  await build(args, (input, output) async {
    await const RustBuilder(
      assetName: 'sync/native_crypto_ffi.dart',
      cratePath: 'native/vynote_crypto',
    ).run(input: input, output: output);
  });
}
