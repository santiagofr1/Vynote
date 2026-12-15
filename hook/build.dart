import 'package:hooks/hooks.dart';
import 'package:native_toolchain_rust/native_toolchain_rust.dart';

/// Compila los crates de Rust y los empaqueta como assets de código. Cada `assetName` tiene que coincidir con el
/// archivo de sus bindings:
///  - `native/vynote_native` (cifrado y PNG, en todas las plataformas): `lib/sync/native_crypto_ffi.dart`;
///  - `native/vynote_spell` (corrector, también en todas: en Android el del sistema depende del teclado):
///    `lib/features/editor/spell/native_spell_ffi.dart`.
void main(List<String> args) async {
  await build(args, (input, output) async {
    await const RustBuilder(
      assetName: 'sync/native_crypto_ffi.dart',
      cratePath: 'native/vynote_native',
    ).run(input: input, output: output);
    await const RustBuilder(
      assetName: 'features/editor/spell/native_spell_ffi.dart',
      cratePath: 'native/vynote_spell',
    ).run(input: input, output: output);
  });
}
