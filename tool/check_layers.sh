#!/bin/bash
# Revisa que los imports relativos de lib/ respeten las capas (reglas en docs/ARCHITECTURE.md).
# Sin Flutter: solo bash. Sale con 1 si algún import va contra las capas.
set -euo pipefail
cd "$(dirname "$0")/.."

# Capa de un archivo, a partir de su ruta relativa a lib/.
capa() {
  case "$1" in
    main.dart) echo main ;;
    flavor.dart) echo flavor ;;
    features/*) echo features ;;
    *) echo "${1%%/*}" ;;
  esac
}

# Destinos permitidos por capa de origen (la misma capa siempre está permitida).
permitidos() {
  case "$1" in
    core) echo "" ;;
    data) echo "core" ;;
    platform) echo "core flavor" ;;
    rendering) echo "core" ;;
    io) echo "core data rendering platform flavor" ;;
    sync) echo "core data flavor" ;;
    l10n) echo "core data io platform sync" ;;
    shared) echo "core data rendering io platform sync l10n third_party flavor" ;;
    features) echo "core data rendering io platform sync l10n shared third_party flavor" ;;
    app) echo "core data rendering io platform sync l10n shared features third_party flavor" ;;
    main) echo "app platform core flavor" ;;
    flavor) echo "" ;;
    *) echo "" ;;
  esac
}

violaciones=0
while IFS= read -r archivo; do
  rel_origen="${archivo#lib/}"
  origen=$(capa "$rel_origen")
  ok=" $(permitidos "$origen") $origen "
  dir=$(dirname "$archivo")
  while IFS=: read -r linea texto; do
    ruta=$(echo "$texto" | sed -E "s/^[[:space:]]*(import|export)[[:space:]]+'([^']*)'.*/\2/")
    case "$ruta" in package:*|dart:*) continue ;; esac
    rel_destino=$(realpath -m --relative-to=lib "$dir/$ruta")
    destino=$(capa "$rel_destino")
    if [[ "$ok" != *" $destino "* ]]; then
      echo "$archivo:$linea: $origen → $destino ($ruta)"
      violaciones=$((violaciones + 1))
    fi
  done < <(grep -nE "^[[:space:]]*(import|export)[[:space:]]+'" "$archivo" || true)
done < <(find lib -name '*.dart' -not -path 'lib/third_party/*' -not -name 'app_localizations*.dart' | sort)

if [ "$violaciones" -gt 0 ]; then
  echo "CAPAS: $violaciones import(s) contra las capas (ver docs/ARCHITECTURE.md)"
  exit 1
fi
echo "CAPAS: sin imports contra las capas"
