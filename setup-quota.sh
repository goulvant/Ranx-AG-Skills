#!/bin/sh
# Installation autonome de l'indicateur de quota Antigravity (macOS).
# Ne nécessite ni Git, ni compte GitHub, ni dépôt privé, ni sudo, ni Homebrew.

set -eu

BASE_RAW_URL="${AG_QUOTA_BASE_URL:-https://raw.githubusercontent.com/goulvant/Ranx-AG-Skills/main}"
INSTALL_DIR="${AG_QUOTA_INSTALL_DIR:-$HOME/.local/share/ag-quota}"
BIN_DIR="${AG_QUOTA_BIN_DIR:-$HOME/.local/bin}"
SWIFTBAR_DIR="${AG_QUOTA_SWIFTBAR_DIR:-$HOME/Library/Application Support/SwiftBar/Plugins}"
XBAR_DIR="${AG_QUOTA_XBAR_DIR:-$HOME/Library/Application Support/xbar/plugins}"

UNINSTALL=0
NON_INTERACTIVE=0
SKIP_AGY=0

while [ $# -gt 0 ]; do
  case "$1" in
    --uninstall) UNINSTALL=1 ;;
    --non-interactive) NON_INTERACTIVE=1 ;;
    --skip-agy) SKIP_AGY=1 ;;
    --install-dir)
      shift
      [ $# -gt 0 ] || { printf '[X] --install-dir requiert un argument.\n' >&2; exit 1; }
      INSTALL_DIR="$1"
      ;;
    *)
      printf '[!] Option ignorée : %s\n' "$1" >&2
      ;;
  esac
  shift
done

ask() {
  prompt="$1"
  if [ "$NON_INTERACTIVE" -eq 1 ]; then
    REPLY=""
    return 0
  fi
  printf '%s' "$prompt" > /dev/tty 2>/dev/null || printf '%s' "$prompt"
  if [ -r /dev/tty ]; then
    IFS= read -r REPLY < /dev/tty || REPLY=""
  else
    IFS= read -r REPLY || REPLY=""
  fi
}

step() { printf '\n=== %s ===\n' "$1"; }
ok()   { printf '  [OK] %s\n' "$1"; }
warn() { printf '  [!]  %s\n' "$1"; }
err()  { printf '  [X]  %s\n' "$1" >&2; }

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"

download_script() {
  rel_path="$1"
  dest_path="$2"
  local_src="$SCRIPT_DIR/$rel_path"
  if [ -z "${AG_QUOTA_FORCE_REMOTE:-}" ] && [ -f "$local_src" ]; then
    cp "$local_src" "$dest_path"
    chmod +x "$dest_path"
    return 0
  fi
  url="${BASE_RAW_URL%/}/$rel_path"
  if ! command -v curl >/dev/null 2>&1; then
    err "curl est introuvable."
    return 1
  fi
  curl -fsSL "$url" -o "$dest_path"
  if [ ! -s "$dest_path" ]; then
    err "Fichier téléchargé vide : $url"
    return 1
  fi
  chmod +x "$dest_path"
}

printf '\n==============================================\n'
printf '   AG - Quota — Indicateur Antigravity        \n'
printf '   (macOS · Installation autonome)            \n'
printf '==============================================\n'

# ---------------------------------------------------------
# Mode désinstallation
# ---------------------------------------------------------
if [ "$UNINSTALL" -eq 1 ]; then
  step "Désinstallation de AG - Quota"

  for link in "$SWIFTBAR_DIR/ag-quota.5m.sh" "$XBAR_DIR/ag-quota.5m.sh" "$BIN_DIR/ag-quota"; do
    if [ -L "$link" ] || [ -f "$link" ]; then
      rm -f "$link"
      ok "Lien supprimé : $link"
    fi
  done

  if [ -d "$INSTALL_DIR" ]; then
    rm -rf "$INSTALL_DIR"
    ok "Dossier supprimé : $INSTALL_DIR"
  else
    warn "Dossier déjà absent : $INSTALL_DIR"
  fi

  printf '\nDésinstallation terminée.\n'
  exit 0
fi

# ---------------------------------------------------------
# Étape 1 : Vérification de l'environnement
# ---------------------------------------------------------
step "1/3 Vérification de l'environnement"

if [ "$(uname -s)" != "Darwin" ]; then
  warn "Ce script cible macOS (système détecté : $(uname -s))."
else
  ok "macOS détecté ($(sw_vers -productVersion 2>/dev/null || printf 'Darwin'))"
fi

has_agy=0
if command -v agy >/dev/null 2>&1 || [ -x "$HOME/.local/bin/agy" ] || [ -x "/opt/homebrew/bin/agy" ] || [ -x "/usr/local/bin/agy" ]; then
  has_agy=1
fi
if [ "$has_agy" -eq 1 ]; then
  ok "CLI officiel agy détecté"
elif [ "$SKIP_AGY" -eq 0 ] && [ "$NON_INTERACTIVE" -eq 0 ]; then
  warn "CLI officiel agy non trouvé (requis pour lire vos quotas Antigravity)."
  ask "  Installer le CLI officiel agy maintenant ? [O/n] "
  case "$REPLY" in
    [Nn]*) ;;
    *)
      if curl -fsSL https://antigravity.google/cli/install.sh | sh; then
        ok "CLI agy installé"
      else
        warn "Installation automatique d'agy impossible. Installez-le manuellement plus tard."
      fi
      ;;
  esac
else
  warn "CLI officiel agy non détecté (installation ignorée)."
fi

# ---------------------------------------------------------
# Étape 2 : Installation des scripts
# ---------------------------------------------------------
step "2/3 Installation des fichiers dans $INSTALL_DIR"

mkdir -p "$INSTALL_DIR"
download_script "scripts/quota-check.sh" "$INSTALL_DIR/quota-check.sh"
ok "Installé : $INSTALL_DIR/quota-check.sh"

download_script "scripts/macos-quota.5m.sh" "$INSTALL_DIR/macos-quota.5m.sh"
ok "Installé : $INSTALL_DIR/macos-quota.5m.sh"

if [ -d "$BIN_DIR" ]; then
  ln -sf "$INSTALL_DIR/quota-check.sh" "$BIN_DIR/ag-quota" 2>/dev/null && ok "Commande disponible : $BIN_DIR/ag-quota" || true
fi

# ---------------------------------------------------------
# Étape 3 : Intégration barre des menus (SwiftBar / xbar)
# ---------------------------------------------------------
step "3/3 Barre des menus macOS (optionnel)"

linked=0
if [ -d "$SWIFTBAR_DIR" ]; then
  ask "  SwiftBar détecté ! Activer l'indicateur dans la barre des menus ? [O/n] "
  case "$REPLY" in
    [Nn]*) ;;
    *)
      ln -sf "$INSTALL_DIR/macos-quota.5m.sh" "$SWIFTBAR_DIR/ag-quota.5m.sh"
      ok "Plugin SwiftBar activé : $SWIFTBAR_DIR/ag-quota.5m.sh"
      linked=1
      ;;
  esac
elif [ -d "$XBAR_DIR" ]; then
  ask "  xbar détecté ! Activer l'indicateur dans la barre des menus ? [O/n] "
  case "$REPLY" in
    [Nn]*) ;;
    *)
      ln -sf "$INSTALL_DIR/macos-quota.5m.sh" "$XBAR_DIR/ag-quota.5m.sh"
      ok "Plugin xbar activé : $XBAR_DIR/ag-quota.5m.sh"
      linked=1
      ;;
  esac
fi

if [ "$linked" -eq 0 ]; then
  printf '  [i] Vérification rapide dans le Terminal :\n'
  printf '      sh "%s/quota-check.sh"\n' "$INSTALL_DIR"
  printf '  [i] Pour la barre des menus macOS (optionnel), installez SwiftBar puis exécutez :\n'
  printf '      ln -sf "%s/macos-quota.5m.sh" "%s/ag-quota.5m.sh"\n' "$INSTALL_DIR" "$SWIFTBAR_DIR"
fi

printf '\nInstallation de AG - Quota terminée !\n'
printf '  Pour désinstaller plus tard : relancez cet assistant avec --uninstall\n\n'
