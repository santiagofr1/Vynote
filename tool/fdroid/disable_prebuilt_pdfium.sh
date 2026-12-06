#!/bin/bash
# Variante de F-Droid: hace que el hook de pdfium_dart falle en vez de bajar pdfium ya compilado (de
# github.com/bblanchon/pdfium-binaries). pdfium se compila con tool/fdroid/build_pdfium.sh.
# Edita el paquete dentro de PUB_CACHE: correrlo solo con un PUB_CACHE propio de la compilación (como hace la receta),
# nunca con el de tu usuario (si pasa, `flutter pub cache repair` lo deshace). Es idempotente.
set -euo pipefail
: "${PUB_CACHE:?Definí PUB_CACHE (uno propio de esta compilación)}"

shopt -s nullglob
hooks=("$PUB_CACHE"/hosted/pub.dev/pdfium_dart-*/hook/build.dart)
[ ${#hooks[@]} -gt 0 ] || { echo "No encontré pdfium_dart en $PUB_CACHE: corré flutter pub get antes" >&2; exit 1; }

for f in "${hooks[@]}"; do
  if ! grep -q 'F-Droid: no se baja pdfium' "$f"; then
    # justo después de `if (await output.exists()) return;` dentro de _downloadPdfium
    sed -i "/^  if (await output.exists()) return;/a\\  throw 'F-Droid: no se baja pdfium ya compilado; compilalo con tool/fdroid/build_pdfium.sh (falta \${output.path})';" "$f"
  fi
  grep -q 'F-Droid: no se baja pdfium' "$f" || { echo "No pude parchear $f" >&2; exit 1; }
  echo "Descarga de pdfium desactivada en $f"
done
