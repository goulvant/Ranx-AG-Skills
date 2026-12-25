#!/bin/sh
# Lanceur double-cliquable autonome pour l'indicateur de quota Antigravity (macOS).
# Télécharge et exécute setup-quota.sh sans Git, sans GitHub et sans dépendance externe.

set -u

SETUP_URL="${AG_QUOTA_SETUP_URL:-https://raw.githubusercontent.com/goulvant/Ranx-AG-Skills/main/setup-quota.sh}"
SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
LOCAL_SETUP="$SCRIPT_DIR/../setup-quota.sh"
TMP_SCRIPT=""
EXIT_CODE=0

cleanup() {
  if [ -n "$TMP_SCRIPT" ] && [ -f "$TMP_SCRIPT" ]; then
    rm -f "$TMP_SCRIPT"
  fi
}
trap cleanup EXIT INT TERM

printf '\n==============================================\n'
printf '   AG - Quota - Installation autonome\n'
printf '   macOS (sans Git / GitHub)\n'
printf '==============================================\n\n'

if [ -z "${AG_QUOTA_FORCE_REMOTE:-}" ] && [ -f "$LOCAL_SETUP" ]; then
  printf '[OK] Utilisation du script local : %s\n' "$LOCAL_SETUP"
  sh "$LOCAL_SETUP" "$@"
  EXIT_CODE=$?
else
  if ! command -v curl >/dev/null 2>&1; then
    printf '[X] curl est introuvable sur ce Mac.\n' >&2
    EXIT_CODE=1
  else
    TMP_SCRIPT="$(mktemp "${TMPDIR:-/tmp}/ag-quota-setup.XXXXXX")"
    printf '[..] Telechargement de l'\''assistant AG - Quota depuis GitHub...\n'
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
  printf '[OK] Assistant AG - Quota termine avec succes.\n'
else
  printf '[X] Assistant AG - Quota termine avec le code d'\''erreur %s.\n' "$EXIT_CODE" >&2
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
