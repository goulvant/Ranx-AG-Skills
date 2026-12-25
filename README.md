<p>
  <img src="assets/logo.png" alt="AG - Skills" width="72" align="absmiddle" />
  &nbsp;&nbsp;
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/title-dark.png" />
    <source media="(prefers-color-scheme: light)" srcset="assets/title-light.png" />
    <img src="assets/title-dark.png" alt="AG - Skills" height="42" align="absmiddle" />
  </picture>
  &nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;
  <img src="assets/logo-quota.png" alt="AG - Quota" width="72" align="absmiddle" />
  &nbsp;&nbsp;
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/title-quota-dark.png" />
    <source media="(prefers-color-scheme: light)" srcset="assets/title-quota-light.png" />
    <img src="assets/title-quota-dark.png" alt="AG - Quota" height="42" align="absmiddle" />
  </picture>
</p>

**Français** | [English](README.en.md)

Modèle (**GitHub Template**) de plugin personnel **Antigravity** pour synchroniser automatiquement vos skills et règles globaux entre plusieurs ordinateurs (**Windows & macOS**) via **votre propre dépôt GitHub privé**, avec suivi visuel des quotas.

> **Important :** ce dépôt est un **modèle vide** (aucun skill personnel inclus). Créez d'abord votre propre dépôt **Privé** à partir de ce template avant de l'utiliser.

---

## Installation rapide (1re machine)

### Option A — Lanceur double-cliquable (sans ouvrir de terminal)

Téléchargez le lanceur depuis la [dernière Release GitHub](https://github.com/goulvant/Ranx-AG-Skills/releases/latest) :

- **Windows** : téléchargez `Install-AG-Skills.cmd` puis double-cliquez dessus.
- **macOS** : téléchargez `Install-AG-Skills-macOS.zip`, décompressez-le puis double-cliquez sur `Install-AG-Skills.command` *(au premier lancement, clic droit → **Ouvrir** si macOS affiche l'alerte de fichier téléchargé)*.

### Option B — Commande 1-ligne (recommandée sur PC d'entreprise verrouillé)

**Windows (PowerShell) :**

```powershell
irm https://raw.githubusercontent.com/goulvant/Ranx-AG-Skills/main/setup.ps1 | iex
```

**macOS (Terminal) :**

```sh
curl -fsSL https://raw.githubusercontent.com/goulvant/Ranx-AG-Skills/main/setup.sh | sh
```

L'assistant :
1. Vérifie `git`, votre identité Git (`user.name` / `user.email`) et le CLI officiel `agy` (optionnel, utile uniquement pour les quotas).
2. Effectue un diagnostic rapide de l'environnement (compatible **PC d'entreprise verrouillé** sans droits admin).
3. Vous propose de créer automatiquement **votre dépôt privé** depuis ce template (si `gh` CLI est connecté) ou de coller l'URL de votre dépôt privé.
4. Clone le plugin dans `~/.gemini/config/plugins/ag-skills`, personnalise `plugin.json` et `rules/AGENTS.md`, puis lance un test de synchronisation.

### Méthode manuelle

1. Sur cette page GitHub, cliquez sur **« Use this template » → « Create a new repository »** et choisissez **Private**.
2. Clonez **votre** dépôt privé :
   - **Windows (PowerShell)** :
     ```powershell
     git clone https://github.com/VOTRE_COMPTE/VOTRE_DEPOT.git "$env:USERPROFILE\.gemini\config\plugins\ag-skills"
     ```
   - **macOS (Terminal)** :
     ```sh
     git clone https://github.com/VOTRE_COMPTE/VOTRE_DEPOT.git "$HOME/.gemini/config/plugins/ag-skills"
     ```
3. Ouvrez Antigravity : les hooks de synchronisation (`SessionStart` et `Stop`) s'activent immédiatement.

## Installation sur une 2ᵉ machine

Une fois votre dépôt privé créé et configuré, sur tout autre Windows ou Mac il suffit de cloner **votre** dépôt privé dans `~/.gemini/config/plugins/ag-skills` (les hooks s'activent dès l'ouverture suivante d'Antigravity).

---

## Compatibilité PC d'entreprise (fortes politiques de sécurité)

Ce système est conçu pour fonctionner même sur des postes professionnels stricts :

- **Zéro droits administrateur** (`sudo` / élévation UAC non requis) et **zéro dépendance externe** (pas besoin de Homebrew, Python ni `jq`).
- **Windows — PowerShell Constrained Language Mode (AppLocker / WDAC)** : la synchronisation Git des skills reste 100 % fonctionnelle grâce à des cmdlets natives. L'indicateur graphique System Tray (qui requiert WinForms/.NET) se désactive proprement sans erreur.
- **Windows — Blocage WSH / `.vbs` par GPO** : détection automatique via le registre (`Windows Script Host\Settings\Enabled`) avec bascule transparente vers un lancement direct sans `.vbs`.
- **Windows — Chaîne de lancement à 3 niveaux** pour l'indicateur de quota :
  1. Tâche planifiée utilisateur (sans droits admin)
  2. Fallback `CIM Win32_Process.Create`
  3. Fallback `Start-Process -WindowStyle Hidden`
- **Opt-out instantané du Tray** : créez un fichier vide `scripts/.no-tray` (ignoré par Git) ou définissez `AG_SKILLS_NO_TRAY=1`.
- **Proxies / certificats d'entreprise** :
  - Windows : `git config --global http.sslBackend schannel`
  - macOS : `git config --global credential.helper osxkeychain`
- **Protection des journaux** : les éventuels identifiants présents dans une URL HTTPS sont automatiquement masqués (`https://***@`) dans `scripts/sync.log`.

---

## Indicateur de quota

> **Vous souhaitez uniquement les indicateurs de quota (sans Git ni dépôt GitHub) ?**
>
> - **Lanceur double-cliquable** ([dernière Release](https://github.com/goulvant/Ranx-AG-Skills/releases/latest)) : `Install-AG-Quota.cmd` (Windows) ou `Install-AG-Quota-macOS.zip` (macOS).
> - **Ou en 1 commande** :
>   - Windows : `irm https://raw.githubusercontent.com/goulvant/Ranx-AG-Skills/main/setup-quota.ps1 | iex`
>   - macOS : `curl -fsSL https://raw.githubusercontent.com/goulvant/Ranx-AG-Skills/main/setup-quota.sh | sh`
> - Désinstallation propre incluse (`Uninstall-AG-Quota.cmd` sous Windows, `--uninstall` sous macOS).

### Windows (System Tray — automatique)

- **Mode veille intelligent** (raccourci créé dans le dossier Démarrage Windows, sans droits admin) :
  - Les 2 icônes apparaissent dès l'ouverture d'Antigravity et disparaissent 2 à 4 secondes après sa fermeture (`0` appel réseau en veille).
  - Déclenche aussi en arrière-plan (asynchrone, sans fenêtre) un `pull` automatique de vos skills dès l'ouverture d'Antigravity, même en reprenant une conversation existante.
  - Rafraîchissement toutes les **5 minutes** + à chaque fin de tour (`Stop`).
- Affiche **2 chiffres cerclés (4 arcs de 25 %) sans fond**, côte à côte : **5 heures** (gauche) et **Semaine** (droite), avec infobulle au survol (heure/date de reset locale) :
  - `100 % – 34 %` : bleu doux (`#6BA4E8`)
  - `33 % – 11 %` : jaune pâle (`#DED08B`)
  - `10 % – 0 %` : rouge doux (`#D66B6B`), clignotant à `1 %` et `0 %`
- *(Au premier lancement sous Windows 11, glisser les 2 icônes hors du chevron `^` pour les épingler dans la barre des tâches.)*

### macOS (CLI natif + SwiftBar/xbar optionnel)

- **Vérification rapide dans le Terminal** (zéro dépendance, utilise `agy` + JXA natif) :
  ```sh
  sh ~/.gemini/config/plugins/ag-skills/scripts/quota-check.sh
  ```
- **Barre des menus macOS (optionnel, via SwiftBar / xbar)** :
  ```sh
  ln -sf "$HOME/.gemini/config/plugins/ag-skills/scripts/macos-quota.5m.sh" \
         "$HOME/Library/Application Support/SwiftBar/Plugins/ag-quota.5m.sh"
  ```

---

## Fonctionnement de la synchronisation

- **Dès l'ouverture d'Antigravity (Windows, avec le Tray actif)** : un `pull` asynchrone et transparent est déclenché immédiatement en arrière-plan pour récupérer les derniers skills sans attendre l'ouverture d'une nouvelle conversation.
- **Au démarrage de chaque session (`SessionStart`)** :
  1. `git pull --rebase --autostash` pour récupérer la dernière version de vos skills.
  2. **Auto-migration sécurisée** des skills personnels éventuellement présents dans `~/.gemini/config/skills/` vers `plugins/ag-skills/skills/` (copie + vérification SHA-256 avant suppression de l'ancien dossier ; en cas de conflit, aucun fichier n'est écrasé et un avertissement est écrit dans `scripts/sync.log`).
  3. Push automatique si des skills locaux ont été migrés ou si des commits hors-ligne étaient en attente.
- **À la fin de chaque tour (`Stop`)** : détecte toute modification locale (ou nouveau skill), met à jour le tableau ci-dessous, commit et push automatiquement vers GitHub (sortie instantanée sans appel réseau s'il n'y a rien à synchroniser).
- **Hors-ligne / Conflit** : ne bloque jamais Antigravity ; les erreurs éventuelles sont consignées dans `scripts/sync.log`.

## Skills synchronisés

<!-- SKILLS_TABLE_START -->
| Skill | Fichiers | Description / Portée | Mise à jour |
| --- | :---: | --- | :---: |
| *(Aucun skill synchronisé pour le moment)* | 0 | Créez un skill dans `skills/<nom>/SKILL.md` | — |
<!-- SKILLS_TABLE_END -->
