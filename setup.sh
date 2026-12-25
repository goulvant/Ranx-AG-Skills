#!/bin/sh
# Assistant d'installation interactif pour Ranx-AG-Skills (macOS).
# Fonctionne aussi bien en local qu'en exécution directe :
#   curl -fsSL https://raw.githubusercontent.com/goulvant/Ranx-AG-Skills/main/setup.sh | sh

set -e

TEMPLATE_REPO="goulvant/Ranx-AG-Skills"
TEMPLATE_URL="https://github.com/$TEMPLATE_REPO"
TARGET_DIR="$HOME/.gemini/config/plugins/ag-skills"
REPO_URL=""

# Lecture interactive sûre même lorsque le script est pipé dans `sh`
ask() {
  prompt="$1"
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

printf '\n==============================================\n'
printf '   AG - Skills — Assistant d'\''installation     \n'
printf '   (macOS · Zéro dépendance externe)          \n'
printf '==============================================\n'

# ---------------------------------------------------------
# Étape 1 : Vérification des prérequis
# ---------------------------------------------------------
step "1/5 Vérification des prérequis"

if [ "$(uname -s)" != "Darwin" ]; then
  warn "Ce script cible macOS (système détecté : $(uname -s)). Continuation à vos risques."
else
  ok "macOS détecté ($(sw_vers -productVersion 2>/dev/null || printf 'Darwin'))"
fi

if ! command -v git >/dev/null 2>&1; then
  err "Git est introuvable. Installez les outils Xcode avec : xcode-select --install"
  exit 1
fi
ok "Git détecté ($(git --version))"

cred_helper="$(git config --global credential.helper 2>/dev/null || true)"
if [ "$cred_helper" = "osxkeychain" ]; then
  ok "Trousseau macOS configuré pour Git (osxkeychain)"
else
  warn "credential.helper Git non défini sur osxkeychain (recommandé sur Mac)."
  ask "  Activer git config --global credential.helper osxkeychain ? [O/n] "
  case "$REPLY" in
    [Nn]*) ;;
    *)
      git config --global credential.helper osxkeychain || true
      ok "osxkeychain activé"
      ;;
  esac
fi

git_name="$(git config --global user.name 2>/dev/null || true)"
git_mail="$(git config --global user.email 2>/dev/null || true)"
if [ -z "$git_name" ]; then
  ask "  Votre nom/pseudo pour les commits Git (ex. Prenom Nom) : "
  git_name="$REPLY"
  [ -n "$git_name" ] && git config --global user.name "$git_name"
fi
if [ -z "$git_mail" ]; then
  ask "  Votre e-mail Git (ex. vous@users.noreply.github.com) : "
  git_mail="$REPLY"
  [ -n "$git_mail" ] && git config --global user.email "$git_mail"
fi
if [ -n "$git_name" ] && [ -n "$git_mail" ]; then
  ok "Identité Git configurée : $git_name <$git_mail>"
fi

has_agy=0
if command -v agy >/dev/null 2>&1 || [ -x "$HOME/.local/bin/agy" ] || [ -x "/opt/homebrew/bin/agy" ] || [ -x "/usr/local/bin/agy" ]; then
  has_agy=1
fi
if [ "$has_agy" -eq 1 ]; then
  ok "CLI officiel agy détecté"
else
  warn "CLI officiel agy non trouvé (requis uniquement pour la vérification du quota)."
  ask "  Installer le CLI officiel agy maintenant ? [O/n] "
  case "$REPLY" in
    [Nn]*) ;;
    *)
      if curl -fsSL https://antigravity.google/cli/install.sh | sh; then
        ok "CLI agy installé"
      else
        warn "Installation automatique d'agy impossible. La synchro des skills fonctionnera quand même."
      fi
      ;;
  esac
fi

# ---------------------------------------------------------
# Étape 2 : Vérification sécurité / Mac d'entreprise
# ---------------------------------------------------------
step "2/5 Vérification environnement"
ok "Aucun droit administrateur (sudo) ni Homebrew requis"

# ---------------------------------------------------------
# Étape 3 : Choix / création du dépôt GitHub privé
# ---------------------------------------------------------
step "3/5 Configuration de votre dépôt GitHub privé"

has_gh=0
if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
  has_gh=1
fi

if [ "$has_gh" -eq 1 ]; then
  printf '  GitHub CLI (gh) est connecté.\n'
  printf '  [1] Créer automatiquement un nouveau dépôt PRIVÉ à partir du template (recommandé)\n'
  printf '  [2] Utiliser l'\''URL d'\''un dépôt privé déjà créé\n'
  ask "  Votre choix [1/2] : "
  if [ -z "$REPLY" ] || [ "$REPLY" = "1" ]; then
    ask "  Nom de votre nouveau dépôt privé [ag-skills] : "
    new_name="${REPLY:-ag-skills}"
    if gh repo create "$new_name" --template "$TEMPLATE_REPO" --private; then
      REPO_URL="$(gh repo view "$new_name" --json url -q '.url')"
      case "$REPO_URL" in
        *.git) ;;
        *) REPO_URL="${REPO_URL}.git" ;;
      esac
      ok "Dépôt privé créé : $REPO_URL"
    else
      err "Échec de la création via gh."
      exit 1
    fi
  fi
fi

if [ -z "$REPO_URL" ]; then
  printf '\n  Sur GitHub, ouvrez : %s\n' "$TEMPLATE_URL"
  printf '  Cliquez sur '\''Use this template'\'' -> '\''Create a new repository'\'' (choisissez Private).\n\n'
  ask "  Collez l'URL HTTPS de VOTRE dépôt privé (ex. https://github.com/vous/ag-skills.git) : "
  REPO_URL="$REPLY"
fi

if [ -z "$REPO_URL" ]; then
  err "Aucune URL de dépôt fournie. Abandon."
  exit 1
fi

case "$REPO_URL" in
  *"goulvant/Ranx-AG-Skills"|*"goulvant/Ranx-AG-Skills.git"|*"goulvant/Ranx-AG-Skills/")
    err "Vous avez indiqué l'URL du template public ($TEMPLATE_REPO)."
    printf 'Créez d'\''abord VOTRE propre dépôt privé via '\''Use this template'\'', puis relancez avec son URL.\n' >&2
    exit 1
    ;;
esac

OWNER_REPO="$(printf '%s' "$REPO_URL" | sed -nE 's#.*github\.com[:/]([^/]+/[^/]+?)(\.git|/)?$#\1#p')"
REPO_CLEAN_URL="$(printf '%s' "$REPO_URL" | sed -E 's#\.git$##')"

# ---------------------------------------------------------
# Étape 4 : Clonage et personnalisation locale
# ---------------------------------------------------------
step "4/5 Installation dans Antigravity"

mkdir -p "$(dirname -- "$TARGET_DIR")"

if [ -e "$TARGET_DIR" ]; then
  warn "Le dossier '$TARGET_DIR' existe déjà."
  ask "  Le sauvegarder et réinstaller proprement ? [o/N] "
  case "$REPLY" in
    [OoYy]*)
      backup_dir="${TARGET_DIR}.backup-$(date '+%Y%m%d-%H%M%S')"
      mv "$TARGET_DIR" "$backup_dir"
      ok "Ancien dossier sauvegardé dans : $backup_dir"
      ;;
    *)
      printf '  Installation annulée (dossier existant conservé).\n'
      exit 0
      ;;
  esac
fi

git clone "$REPO_URL" "$TARGET_DIR"
chmod +x "$TARGET_DIR"/scripts/*.sh "$TARGET_DIR"/setup.sh 2>/dev/null || true
ok "Plugin cloné dans : $TARGET_DIR"

# Personnalisation de plugin.json (via JXA natif macOS si présent)
if [ -f "$TARGET_DIR/plugin.json" ] && command -v osascript >/dev/null 2>&1; then
  AG_PJ_PATH="$TARGET_DIR/plugin.json" AG_REPO_URL="$REPO_CLEAN_URL" AG_AUTHOR="$git_name" osascript -l JavaScript -e '
    ObjC.import("Foundation");
    ObjC.import("stdlib");
    var path = $.getenv("AG_PJ_PATH");
    var repo = $.getenv("AG_REPO_URL");
    var author = $.getenv("AG_AUTHOR");
    var str = $.NSString.stringWithContentsOfFileEncodingError(path, $.NSUTF8StringEncoding, null);
    var obj = JSON.parse(ObjC.unwrap(str));
    obj.repository = repo;
    if (author && author.length > 0) obj.author = author;
    var out = JSON.stringify(obj, null, 2) + "\n";
    $(out).writeToFileAtomicallyEncodingError(path, true, $.NSUTF8StringEncoding, null);
  ' >/dev/null 2>&1 || true
fi

if [ -f "$TARGET_DIR/rules/AGENTS.md" ] && [ -n "$OWNER_REPO" ]; then
  tmp_ag="$(mktemp "${TMPDIR:-/tmp}/ag-agents.XXXXXX")"
  sed "s|votre dépôt GitHub privé|votre dépôt GitHub privé \`$OWNER_REPO\`|g" "$TARGET_DIR/rules/AGENTS.md" > "$tmp_ag"
  cat "$tmp_ag" > "$TARGET_DIR/rules/AGENTS.md"
  rm -f "$tmp_ag"
fi

if [ -n "$(git -C "$TARGET_DIR" status --porcelain 2>/dev/null)" ]; then
  git -C "$TARGET_DIR" add plugin.json rules/AGENTS.md
  git -C "$TARGET_DIR" commit -m "chore: configure personal repository ($OWNER_REPO)" >/dev/null 2>&1 || true
  if git -C "$TARGET_DIR" push >/dev/null 2>&1; then
    ok "Configuration personnalisée poussée sur votre dépôt privé"
  else
    warn "Commit local effectué ; il sera poussé automatiquement à la prochaine synchronisation."
  fi
fi

# ---------------------------------------------------------
# Étape 5 : Test de synchronisation & option barre des menus macOS
# ---------------------------------------------------------
step "5/5 Vérification finale"

if [ -x "$TARGET_DIR/scripts/sync-skills.sh" ]; then
  sh "$TARGET_DIR/scripts/sync-skills.sh" pull >/dev/null 2>&1 || true
  ok "Test de synchronisation exécuté"
fi

swiftbar_dir="$HOME/Library/Application Support/SwiftBar/Plugins"
if [ -d "$swiftbar_dir" ]; then
  ok "SwiftBar détecté ! Pour activer l'indicateur de quota dans la barre des menus :"
  printf '     ln -sf "%s/scripts/macos-quota.5m.sh" "%s/ag-quota.5m.sh"\n' "$TARGET_DIR" "$swiftbar_dir"
else
  printf '  [i] Quota CLI rapide sur macOS : sh "%s/scripts/quota-check.sh"\n' "$TARGET_DIR"
  printf '      (Optionnel : installez SwiftBar puis liez scripts/macos-quota.5m.sh pour la barre des menus.)\n'
fi

printf '\nInstallation terminée !\n'
printf '  1. Ouvrez (ou redémarrez) Antigravity.\n'
printf '  2. Pour une 2e machine, clonez simplement VOTRE dépôt privé :\n'
printf '     git clone %s "%s"\n\n' "$REPO_URL" "$TARGET_DIR"
