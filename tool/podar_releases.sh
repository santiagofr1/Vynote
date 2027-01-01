#!/usr/bin/env bash
# Deja solo los últimos KEEP releases `vMAYOR.MENOR.PARCHE`: borra los releases viejos con gh; las tags quedan
# (F-Droid compila desde ellas días después).
# Uso: gh release list --json tagName,createdAt,isLatest,isDraft,isPrerelease --limit 200 | tool/podar_releases.sh
# Variables: KEEP (default 2), CURRENT_TAG (release recién creado, nunca se borra),
#            CONSERVAR (tags separados por espacio o salto de línea que tampoco se borran),
#            DRY_RUN=1 (solo imprime qué borraría). Nunca falla por un borrado que no salió.
set -u
KEEP="${KEEP:-2}"
CURRENT_TAG="${CURRENT_TAG:-}"
CONSERVAR="${CONSERVAR:-}"

JSON="$(cat)"
# Candidatos: tags vX.Y.Z, no draft/prerelease, del más nuevo al más viejo.
# Se conservan los primeros KEEP; del resto se excluyen el Latest y el actual.
TAGS="$(printf '%s' "$JSON" | jq -r --argjson keep "$KEEP" --arg cur "$CURRENT_TAG" --arg conservar "$CONSERVAR" '
  [ $conservar | splits("\\s+") | select(. != "") ] as $fijos |
  [ .[] | select(.tagName | test("^v[0-9]+\\.[0-9]+\\.[0-9]+$")) | select(.isDraft | not) | select(.isPrerelease | not) ]
  | sort_by(.createdAt) | reverse
  | .[$keep:]
  | .[] | select((.isLatest | not) and .tagName != $cur)
  | .tagName | select(IN($fijos[]) | not)')"

if [ -z "$TAGS" ]; then
  echo "Nada para borrar (se conservan hasta $KEEP releases)."
  exit 0
fi

for tag in $TAGS; do
  if [ "${DRY_RUN:-0}" = "1" ]; then
    echo "[dry-run] borraría $tag"
  elif gh release delete "$tag" --yes; then
    echo "Borrado $tag"
  else
    echo "::warning::No se pudo borrar $tag; sigo con el resto."
  fi
done
exit 0
