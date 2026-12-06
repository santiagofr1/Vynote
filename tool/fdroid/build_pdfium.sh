#!/bin/bash
# Compila pdfium desde el código fuente para Android, para la variante de F-Droid: `pdfium_dart` (lo usa pdfrx, el
# visor de PDF) normalmente baja un binario ya compilado de https://github.com/bblanchon/pdfium-binaries, y F-Droid
# exige compilar todo desde el código. Usa los mismos pasos de compilación que ese repo.
#
#   tool/fdroid/build_pdfium.sh arm64        (o arm, o x64)
#
# Deja libpdfium.so donde el hook de pdfium_dart lo busca (si ya existe, no baja nada) y archivos vacíos para las
# otras arquitecturas. Correr antes tool/fdroid/disable_prebuilt_pdfium.sh, que hace fallar cualquier descarga.
# PDFium_BRANCH tiene que coincidir con `pdfiumRelease` de pdfium_dart (lib/src/pdfium_archive_integrity.dart).
#
# Adaptado de scripts/build_pdfium.sh de Saber (https://github.com/saber-notes/saber), que a su vez deriva de
# pdfium-binaries: Copyright 2014-2026 Benoit Blanchon, Copyright 2026 Adil Hanney. Licencia MIT:
# https://github.com/bblanchon/pdfium-binaries/blob/master/LICENSE
set -e
cd "$(dirname "$0")/../.."

export PDFium_BRANCH="chromium/8125"
export PDFium_IS_DEBUG=false
export PDFium_TARGET_OS=android

export PDFium_TARGET_CPU=${1:-}
case "$PDFium_TARGET_CPU" in
  arm | arm64 | x64) ;;
  *) echo "Uso: $0 arm|arm64|x64 (recibí '$PDFium_TARGET_CPU')" >&2; exit 1 ;;
esac

SRC=build/pdfium-binaries
[ -d "$SRC" ] || git clone --depth 1 -b "$PDFium_BRANCH" https://github.com/bblanchon/pdfium-binaries.git "$SRC"
pushd "$SRC" >/dev/null

ENV_FILE=.env
PATH_FILE=.path
GITHUB_ENV=
GITHUB_PATH=
export GITHUB_ENV GITHUB_PATH

. steps/00-environment.sh
source "$ENV_FILE"

# sin sudo (lo que haga falta lo instala la receta)
sed -i 's|sudo |echo SALTEADO: |g' steps/01-install.sh
. steps/01-install.sh
export PATH="$(tr '\n' ':' < "$PATH_FILE")$PATH"

. steps/02-checkout.sh
. steps/03-patch.sh

# dependencias de Chromium que pdfium no necesita
sed -i 's|  sys.exit(main())|  sys.exit(0)|g' pdfium/build/install-build-deps.py
# sin tests
truncate -s 0 steps/09-test.sh
# PDFIUM_JOBS=6 limita la compilación en paralelo (en una PC con poca RAM)
[ -z "${PDFIUM_JOBS:-}" ] || sed -i "s|^ninja -C |ninja -j $PDFIUM_JOBS -C |" steps/06-build.sh

./build.sh -b "$PDFium_BRANCH" -g 4 "$PDFium_TARGET_OS" "$PDFium_TARGET_CPU"
[ -f staging/lib/libpdfium.so ] || { echo "No se generó libpdfium.so" >&2; find . -name libpdfium.so; exit 2; }
popd >/dev/null

DEST=.dart_tool/hooks_runner/shared/pdfium_dart/build/${PDFium_BRANCH/\//_}
install -Dvm755 "$SRC/staging/lib/libpdfium.so" -t "$DEST/android-$PDFium_TARGET_CPU/"
for CPU in arm arm64 x64; do
  # vacío para las otras arquitecturas: así el hook no intenta bajarlas
  mkdir -p "$DEST/android-$CPU"
  [ -f "$DEST/android-$CPU/libpdfium.so" ] || touch "$DEST/android-$CPU/libpdfium.so"
done
echo "pdfium listo: $DEST/android-$PDFium_TARGET_CPU/libpdfium.so"
