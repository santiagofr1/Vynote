import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_rust/native_toolchain_rust.dart';

/// Compila los crates de Rust y los empaqueta como assets de código. Cada `assetName` tiene que coincidir con el
/// archivo de sus bindings:
///  - `native/vynote_crypto` (cifrado, en todas las plataformas): `lib/sync/native_crypto_ffi.dart`;
///  - `native/vynote_spell` (corrector, solo en la PC: en Android corrige el sistema):
///    `lib/features/editor/spell/native_spell_ffi.dart`.
void main(List<String> args) async {
  await build(args, (input, output) async {
    await const RustBuilder(
      assetName: 'sync/native_crypto_ffi.dart',
      cratePath: 'native/vynote_crypto',
    ).run(input: input, output: output);
    if (input.config.buildCodeAssets && const [OS.linux, OS.windows].contains(input.config.code.targetOS)) {
      await const RustBuilder(
        assetName: 'features/editor/spell/native_spell_ffi.dart',
        cratePath: 'native/vynote_spell',
      ).run(input: input, output: output);
    }
  });
}
