#!/bin/sh
# Lanceur double-cliquable pour Ranx-AG-Skills (macOS).
# Télécharge et exécute l'assistant officiel setup.sh sans aucune dépendance externe.

set -u

SETUP_URL="${AG_SKILLS_SETUP_URL:-https://raw.githubusercontent.com/goulvant/Ranx-AG-Skills/main/setup.sh}"
SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
LOCAL_SETUP="$SCRIPT_DIR/../setup.sh"
TMP_SCRIPT=""
EXIT_CODE=0

cleanup() {
  if [ -n "$TMP_SCRIPT" ] && [ -f "$TMP_SCRIPT" ]; then
    rm -f "$TMP_SCRIPT"
  fi
}
trap cleanup EXIT INT TERM

printf '\n==============================================\n'
printf '   AG - Skills - Lanceur d'\''installation\n'
printf '   macOS (zero dependance externe)\n'
printf '==============================================\n\n'

if [ -z "${AG_SKILLS_FORCE_REMOTE:-}" ] && [ -f "$LOCAL_SETUP" ]; then
  printf '[OK] Utilisation du script local : %s\n' "$LOCAL_SETUP"
  sh "$LOCAL_SETUP" "$@"
  EXIT_CODE=$?
else
  if ! command -v curl >/dev/null 2>&1; then
    printf '[X] curl est introuvable sur ce Mac.\n' >&2
    EXIT_CODE=1
  else
    TMP_SCRIPT="$(mktemp "${TMPDIR:-/tmp}/ag-skills-setup.XXXXXX")"
    printf '[..] Telechargement de l'\''assistant depuis GitHub...\n'
    if curl -fsSL "$SETUP_URL" -o "$TMP_SCRIPT" && [ -s "$TMP_SCRIPT" ]; then
      sh "$TMP_SCRIPT" "$@"
      EXIT_CODE=$?
    else
      printf '[X] Echec du telechargement depuis : %s\n' "$SETUP_URL" >&2
      printf '    Verifiez votre connexion Internet ou votre proxy d'\''entreprise.\n' >&2
      EXIT_CODE=1
    fi
  fi
fi

printf '\n'
if [ "$EXIT_CODE" -eq 0 ]; then
  printf '[OK] Assistant termine avec succes.\n'
else
  printf '[X] Assistant termine avec le code d'\''erreur %s.\n' "$EXIT_CODE" >&2
fi

if [ "${AG_SKILLS_NO_PAUSE:-0}" != "1" ]; then
  printf '\nAppuyez sur Entree pour fermer cette fenetre...'
  if [ -r /dev/tty ]; then
    IFS= read -r _ < /dev/tty || true
  else
    IFS= read -r _ || true
  fi
fi

exit "$EXIT_CODE"
