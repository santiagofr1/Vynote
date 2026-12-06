#!/usr/bin/env bash
# Actualiza el historial de descargas en la rama `stats` (la crea si no existe) y la sube.
# Necesita GH_REPO (dueño/repo) y GH_TOKEN con permiso de escritura. Lo usan el workflow diario (descargas.yml) y
# release.yml justo antes de podar releases viejos, para no perder sus contadores.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
url="https://x-access-token:${GH_TOKEN}@github.com/${GH_REPO}.git"
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT

for intento in 1 2 3; do
  rm -rf "$dir" && mkdir -p "$dir"
  if ! git clone -q --depth 1 --branch stats "$url" "$dir" 2>/dev/null; then
    git -C "$dir" init -q
    git -C "$dir" checkout -q -b stats
    git -C "$dir" remote add origin "$url"
  fi
  python3 -I "$here/descargas.py" "$dir"
  git -C "$dir" add downloads.json history.csv
  if git -C "$dir" diff --cached --quiet; then
    echo "Sin cambios."
    exit 0
  fi
  git -C "$dir" -c user.name='github-actions[bot]' -c user.email='41898282+github-actions[bot]@users.noreply.github.com' \
    commit -q -m "Descargas $(date -u +%Y-%m-%d)"
  # si otro job subió entre medio, se rechaza: se vuelve a empezar desde lo último
  git -C "$dir" push -q origin stats && exit 0
  echo "El push se rechazó (intento $intento); reintento."
  sleep 5
done
exit 1
