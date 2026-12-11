#!/bin/bash
# Graba los videos cortos del sitio web (site/media/) con la app REAL: corre integration_test/web_recordings_test.dart
# (simula la pantalla de la tablet, lápiz de verdad) dentro de Xvfb y filma la ventana X11 con ffmpeg entre los
# marcadores `REC START <escena>` y `REC STOP <escena>` que imprime el test. Después codifica cada escena a
# site/media/<escena>.mp4, .webm y <escena>-poster.webp (último cuadro). Hace falta xwininfo y ffmpeg.
#   tool/grabar_videos_web.sh
# La app corre siempre en una pantalla virtual (Xvfb), nunca en tus monitores. Es la misma idea de tool/sin_ventana.sh
# pero con la pantalla más alta (la ventana tiene que medir 1200 x 1928 px, como la tablet en vertical).
if [ -z "$VYNOTE_XVFB" ] && command -v xvfb-run >/dev/null 2>&1; then
  export VYNOTE_XVFB=1 GDK_BACKEND=x11
  exec xvfb-run -a -s "-screen 0 1400x2100x24" "$0" "$@"
fi
set -e
export PATH=~/flutter/bin:$PATH
cd "$(dirname "$0")/.."
OUT=site/media
mkdir -p "$OUT"
TMP=$(mktemp -d)
LOG="$TMP/test.log"
FFPID=""
trap 'kill $PID 2>/dev/null || true; [ -n "$FFPID" ] && kill -INT $FFPID 2>/dev/null || true; rm -rf "$TMP"' EXIT

GDK_BACKEND=x11 flutter test integration_test/web_recordings_test.dart -d linux --dart-define=SHOT_LANG=en --dart-define=REC_ACK="$TMP" >"$LOG" 2>&1 &
PID=$!

# la ventana de la app se pone en 1200 x 1928 px (la tablet en vertical) en la esquina de la pantalla virtual
for _ in $(seq 1 300); do
  WID=$(xwininfo -root -tree 2>/dev/null | grep '"Vynote"' | grep -v 'mutter' | head -1 | awk '{print $1}')
  [ -n "$WID" ] && break
  kill -0 $PID 2>/dev/null || { cat "$LOG"; echo "ERROR: el test terminó antes de abrir la ventana"; exit 1; }
  sleep 1
done
[ -n "$WID" ] || { echo "ERROR: no apareció la ventana de Vynote"; exit 1; }
python3 - "$WID" <<'PY'
import sys, gi
gi.require_version('Gdk', '3.0'); gi.require_version('GdkX11', '3.0')
from gi.repository import Gdk, GdkX11
disp = Gdk.Display.get_default()
win = GdkX11.X11Window.foreign_new_for_display(disp, int(sys.argv[1], 16))
win.move_resize(0, 0, 1200, 1928)
disp.sync()
PY

encode() { # <escena>: del .mkv sin pérdida a mp4, webm y póster
  local n=$1 src="$TMP/$1.mkv"
  # el video arranca en el primer cambio de la pantalla (se descarta el tiempo muerto del principio)
  local vf="scale=720:-2:flags=lanczos"
  ffmpeg -y -loglevel error -i "$src" -vf "$vf" -an -c:v libx264 -crf "${CRF:-27}" -preset slow -pix_fmt yuv420p \
    -movflags +faststart "$OUT/$n.mp4"
  ffmpeg -y -loglevel error -i "$src" -vf "$vf" -an -c:v libvpx-vp9 -crf 36 -b:v 0 -row-mt 1 "$OUT/$n.webm"
  ffmpeg -y -loglevel error -sseof -0.2 -i "$src" -vf "$vf" -update 1 -frames:v 1 -c:v libwebp -quality 82 "$OUT/$n-poster.webp"
  ls -l "$OUT/$n".mp4 "$OUT/$n".webm "$OUT/$n"-poster.webp
}

SEEN=0
while kill -0 $PID 2>/dev/null || [ $SEEN -lt $(wc -l <"$LOG") ]; do
  mapfile -t LINES <"$LOG"
  while [ $SEEN -lt ${#LINES[@]} ]; do
    L=${LINES[$SEEN]}; SEEN=$((SEEN+1))
    case "$L" in
      *"REC START "*)
        N=${L##*REC START }; N=${N%%[[:space:]]*}
        WID=$(xwininfo -root -tree | grep '"Vynote"' | grep -v 'mutter' | head -1 | awk '{print $1}')
        [ -n "$WID" ] || { cat "$LOG"; echo "ERROR: no encontré la ventana de Vynote"; exit 1; }
        INFO=$(xwininfo -id "$WID")
        W=$(echo "$INFO" | awk '/Width:/{print $2}'); H=$(echo "$INFO" | awk '/Height:/{print $2}')
        X=$(echo "$INFO" | awk '/Absolute upper-left X:/{print $4}'); Y=$(echo "$INFO" | awk '/Absolute upper-left Y:/{print $4}')
        W=$((W/2*2)); H=$((H/2*2))
        echo "Grabando $N: ventana ${W}x${H} en $X,$Y"
        ffmpeg -y -loglevel error -f x11grab -draw_mouse 0 -framerate 30 -video_size ${W}x${H} -i "$DISPLAY+$X,$Y" \
          -c:v libx264rgb -crf 0 -preset ultrafast "$TMP/$N.mkv" </dev/null &
        FFPID=$!
        ;;
      *"REC STOP "*)
        N=${L##*REC STOP }; N=${N%%[[:space:]]*}
        kill -INT $FFPID 2>/dev/null || true
        wait $FFPID 2>/dev/null || true
        FFPID=""
        echo "Codificando $N"
        encode "$N"
        touch "$TMP/ack-$N"  # el test espera esto antes de seguir con la próxima escena (que no se grabe codificando)
        ;;
    esac
  done
  sleep 0.3
done
wait $PID || { tail -40 "$LOG"; echo "ERROR: el test falló"; exit 1; }
