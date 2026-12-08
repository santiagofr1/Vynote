#!/bin/bash
# Prepara el código para la variante de F-Droid: sin ML Kit (lectura de letra) ni auto-actualizador, que son
# propietarios o no tienen sentido ahí (F-Droid compila desde el código y actualiza por su cuenta).
# Lo corre la receta de F-Droid en `prebuild` (tool/fdroid/io.github.santiagofr1.vynote.yml) y también se puede correr
# a mano, en una copia limpia del repo: modifica archivos versionados, no lo uses en tu árbol de trabajo.
# Es idempotente: correrlo dos veces deja lo mismo.
set -euo pipefail
cd "$(dirname "$0")/.."

# sin ML Kit
sed -i '/^  google_mlkit_digital_ink_recognition:/d' pubspec.yaml
cp tool/fdroid/handwriting_mlkit.dart lib/features/editor/platform/handwriting_mlkit.dart

# sin auto-actualizador
sed -i 's/^const kFdroid = false;/const kFdroid = true;/' lib/flavor.dart
sed -i '/android.permission.REQUEST_INSTALL_PACKAGES/d' android/app/src/main/AndroidManifest.xml

# verificación
if grep -qi 'mlkit\|google_sign_in' pubspec.yaml; then
  echo "ERROR: pubspec.yaml todavía nombra mlkit o google_sign_in" >&2
  exit 1
fi
if grep -rq 'google_mlkit' lib; then
  echo "ERROR: algo en lib/ todavía importa google_mlkit" >&2
  exit 1
fi
grep -q '^const kFdroid = true;' lib/flavor.dart || { echo "ERROR: kFdroid no quedó en true" >&2; exit 1; }
if grep -q REQUEST_INSTALL_PACKAGES android/app/src/main/AndroidManifest.xml; then
  echo "ERROR: el manifest todavía pide REQUEST_INSTALL_PACKAGES" >&2
  exit 1
fi
echo "Variante F-Droid lista."
