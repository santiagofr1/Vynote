import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// Bindings al PNG nativo, que vive en el crate `native/vynote_native` (la librería que va en todas las plataformas):
/// por eso el asset es el de `lib/sync/native_crypto_ffi.dart`.
@Native<Pointer<Uint8> Function(Pointer<Uint8>, Uint32, Uint32, Pointer<UintPtr>)>(
  symbol: 'vc_png_opaque',
  assetId: 'package:apuntes/sync/native_crypto_ffi.dart',
)
external Pointer<Uint8> _pngOpaque(Pointer<Uint8> rgba, int w, int h, Pointer<UintPtr> outLen);

@Native<Void Function(Pointer<Uint8>, UintPtr)>(
  symbol: 'vc_free_buf',
  assetId: 'package:apuntes/sync/native_crypto_ffi.dart',
)
external void _freeBuf(Pointer<Uint8> p, int len);

/// PNG RGB (sin alfa) de píxeles RGBA de [w] x [h], en Rust. null si no está la librería nativa o si falló: ahí se
/// usa el codificador de Dart.
Uint8List? nativeOpaquePng(Uint8List rgba, int w, int h) {
  if (w <= 0 || h <= 0 || rgba.length != w * h * 4) return null;
  final src = malloc<Uint8>(rgba.length);
  final len = malloc<UintPtr>();
  try {
    src.asTypedList(rgba.length).setAll(0, rgba);
    final Pointer<Uint8> out;
    try {
      out = _pngOpaque(src, w, h, len);
    } on ArgumentError {
      return null; // falta el asset o el símbolo
    }
    if (out == nullptr) return null;
    try {
      return Uint8List.fromList(out.asTypedList(len.value));
    } finally {
      _freeBuf(out, len.value);
    }
  } finally {
    malloc.free(src);
    malloc.free(len);
  }
}
