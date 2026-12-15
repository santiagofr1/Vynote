#!/bin/bash
# Banco de costos de los procesos candidatos a pasar a Rust: tiempo y memoria de codificar/decodificar hojas, mallas,
# abrir una hoja, cifrado y PNG. Corre integration_test/costos_test.dart en modo PROFILE, igual en la tablet y en la PC,
# así los números se comparan. No abre la app ni usa datos reales.
#   tool/costos.sh                      -> tablet (Android; compila como io.github.santiagofr1.vynote.test)
#   DEV=linux tool/costos.sh            -> PC (app de Linux en Xvfb, sin ventana; VER=1 para verla)
#   COSTOS_CORRIDAS=15 tool/costos.sh   -> corridas medidas por medición (también CORRIDAS=15; por defecto 7)
# Deja build/costos/costos.log y build/costos/costos.json, y una copia en build/costos/historial/<fecha>-<tablet|pc>.json.
[ "${DEV:-}" = linux ] && source "$(dirname "$0")/sin_ventana.sh"
set -e
export PATH=~/flutter/bin:$PATH JAVA_HOME=~/Android/jdk21 ANDROID_HOME=~/Android/Sdk
cd "$(dirname "$0")/.."
CORRIDAS=${CORRIDAS:-${COSTOS_CORRIDAS:-7}}
mkdir -p build/costos
rm -f build/costos/costos.json

if [ "${DEV:-}" = linux ]; then
  DONDE=pc
  set +e
  echo "Midiendo en la PC (corridas: $CORRIDAS)..."
  flutter drive --profile -d linux --driver=test_driver/costos_driver.dart --target=integration_test/costos_test.dart \
    --dart-define=COSTOS_CORRIDAS=$CORRIDAS 2>&1 | tee build/costos/costos.log
  R=${PIPESTATUS[0]}
  set -e
  FALLO=0
else
  DONDE=tablet
  DEV=${DEV:-$(adb devices | awk 'NR==2{print $1}')}
  PKG=io.github.santiagofr1.vynote
  DATA=/sdcard/Android/data/$PKG/files/apuntes
  APK=build/app/outputs/flutter-apk/app-profile.apk

  snapshot() { # lista de archivos (tamaño, fecha, ruta) de los cuadernos reales
    # Sin los archivos de estado de la sync ni las líneas "total" (igual que tool/run_tests.sh): la app real los toca sola.
    adb -s "$DEV" shell "ls -lAR $DATA 2>&1" | grep -v -E '^total [0-9]+\r?$' | grep -v -E ' (sync_state\.json|sync_crypto_cache\.json|sync\.(lock|fg|busy|bgchanged))\r?$' || true
  }
  instalada() { adb -s "$DEV" shell pm list packages "$PKG" | tr -d '\r' | grep -qx "package:$PKG"; }

  instalada || { echo "ERROR: la app real ($PKG) no está instalada; no corro nada."; exit 1; }

  # 1) Solo si la tablet está en el inicio o en Vynote (nunca encima de otra app).
  FOCO=$(adb -s "$DEV" shell dumpsys window | grep mCurrentFocus | tr -d '\r')
  echo "$FOCO" | grep -qE 'launcher|io\.github\.santiagofr1\.vynote' || { echo "ERROR: la tablet está en otra app; no corro nada."; echo "$FOCO"; exit 1; }

  # 2) Compilar ANTES (profile) y verificar el id del APK: con el sufijo .test no pisa la app real.
  flutter build apk --profile --target=integration_test/costos_test.dart --dart-define=COSTOS_CORRIDAS=$CORRIDAS >/dev/null
  AAPT=$(ls -d "$ANDROID_HOME"/build-tools/*/ | tail -1)aapt2
  ID=$("$AAPT" dump badging "$APK" | sed -n "s/^package: name='\([^']*\)'.*/\1/p")
  [ "$ID" = "$PKG.test" ] || { echo "ERROR: el APK de test es '$ID', no $PKG.test; no corro nada."; exit 1; }

  ANTES=$(snapshot)
  N_ANTES=$(echo "$ANTES" | grep -c '^-' || true)
  echo "Datos reales antes: $N_ANTES archivos"

  set +e
  echo "Midiendo en la tablet (corridas: $CORRIDAS); queda ocupada un rato..."
  flutter drive --profile --driver=test_driver/costos_driver.dart --target=integration_test/costos_test.dart \
    -d "$DEV" --use-application-binary="$APK" 2>&1 | tee build/costos/costos.log
  R=${PIPESTATUS[0]}
  set -e

  FALLO=0
  # adb puede fallar un instante cuando muere la app de prueba: se reintenta 3 veces (3 s entre intentos)
  OK_INST=0
  for i in 1 2 3; do
    if instalada; then OK_INST=1; break; fi
    [ $i = 3 ] || sleep 3
  done
  if [ $OK_INST = 0 ]; then
    echo "ERROR: la app real ($PKG) DESAPARECIÓ"; FALLO=1
  fi
  DESPUES=$(snapshot)
  N_DESPUES=$(echo "$DESPUES" | grep -c '^-' || true)
  echo "Datos reales después: $N_DESPUES archivos"
  if [ "$ANTES" != "$DESPUES" ]; then
    echo "ERROR: los datos de la app real cambiaron"
    diff <(echo "$ANTES") <(echo "$DESPUES") || true
    FALLO=1
  fi
  [ $FALLO = 0 ] && echo "OK: la app real y sus datos siguen intactos."
fi

if [ -f build/costos/costos.json ]; then
  mkdir -p build/costos/historial
  cp build/costos/costos.json "build/costos/historial/$(date +%Y%m%d-%H%M)-$DONDE.json"
fi
echo
echo "===== Resultados (build/costos/costos.log, build/costos/costos.json) ====="
grep -o 'COSTOS .*' build/costos/costos.log | awk '!seen[$0]++' || echo "(no hay líneas COSTOS)"
[ $FALLO = 0 ] || exit 2
exit $R
