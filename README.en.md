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

[Français](README.md) | **English**

Personal **Antigravity** plugin template (**GitHub Template**) to automatically sync your global skills and rules across multiple computers (**Windows & macOS**) using **your own private GitHub repository**, with visual quota tracking.

> **Important:** This repository is an **empty template** (no personal skills included). Create your own **Private** repository from this template before using it.

---

## Quick Start (1st machine)

### Option A — Double-click launcher (no terminal needed)

Download the launcher from the [latest GitHub Release](https://github.com/goulvant/Ranx-AG-Skills/releases/latest):

- **Windows:** download `Install-AG-Skills.cmd` and double-click it.
- **macOS:** download `Install-AG-Skills-macOS.zip`, unzip it, and double-click `Install-AG-Skills.command` *(on first run, right-click → **Open** if macOS prompts about a downloaded file)*.

### Option B — One-line command (recommended on locked-down corporate PCs)

**Windows (PowerShell):**

```powershell
irm https://raw.githubusercontent.com/goulvant/Ranx-AG-Skills/main/setup.ps1 | iex
```

**macOS (Terminal):**

```sh
curl -fsSL https://raw.githubusercontent.com/goulvant/Ranx-AG-Skills/main/setup.sh | sh
```

The wizard will:
1. Check `git`, your Git identity (`user.name` / `user.email`), and the official `agy` CLI (optional, only needed for quota tracking).
2. Run a quick environment diagnostic (compatible with **locked-down corporate PCs** without admin rights).
3. Offer to automatically create **your private repository** from this template (if `gh` CLI is signed in) or let you paste the URL of your private repository.
4. Clone the plugin into `~/.gemini/config/plugins/ag-skills`, customize `plugin.json` and `rules/AGENTS.md`, and run a sync test.

### Manual setup

1. On this GitHub page, click **"Use this template" → "Create a new repository"** and choose **Private**.
2. Clone **your** private repository:
   - **Windows (PowerShell):**
     ```powershell
     git clone https://github.com/YOUR_ACCOUNT/YOUR_REPO.git "$env:USERPROFILE\.gemini\config\plugins\ag-skills"
     ```
   - **macOS (Terminal):**
     ```sh
     git clone https://github.com/YOUR_ACCOUNT/YOUR_REPO.git "$HOME/.gemini/config/plugins/ag-skills"
     ```
3. Open Antigravity: the sync hooks (`SessionStart` and `Stop`) activate immediately.

## Adding a 2nd machine

Once your private repository is created and configured, simply clone **your** private repository into `~/.gemini/config/plugins/ag-skills` on any other Windows or Mac computer (hooks activate the next time Antigravity starts).

---

## Corporate PC Compatibility (strict security policies)

This setup is designed to work even on locked-down enterprise workstations:

- **Zero administrator privileges** (`sudo` / UAC elevation not required) and **zero external dependencies** (no Homebrew, Python, or `jq` needed).
- **Windows — PowerShell Constrained Language Mode (AppLocker / WDAC):** Git sync of your skills stays 100% functional using native cmdlets. The graphical System Tray indicator (which requires WinForms/.NET) gracefully skips itself without throwing errors.
- **Windows — WSH / `.vbs` blocked by GPO:** automatic detection via the registry (`Windows Script Host\Settings\Enabled`) with transparent fallback to direct launch without `.vbs`.
- **Windows — 3-tier detached launch chain** for the quota indicator:
  1. User-level Scheduled Task (no admin rights)
  2. `CIM Win32_Process.Create` fallback
  3. `Start-Process -WindowStyle Hidden` fallback
- **Instant Tray opt-out:** create an empty `scripts/.no-tray` file (gitignored) or set `AG_SKILLS_NO_TRAY=1`.
- **Corporate proxies / certificates:**
  - Windows: `git config --global http.sslBackend schannel`
  - macOS: `git config --global credential.helper osxkeychain`
- **Log protection:** any credentials present in HTTPS URLs are automatically redacted (`https://***@`) in `scripts/sync.log`.

---

## Quota Indicator

> **Only want the quota indicators (no Git or GitHub repository required)?**
>
> - **Double-click launcher** ([latest Release](https://github.com/goulvant/Ranx-AG-Skills/releases/latest)): `Install-AG-Quota.cmd` (Windows) or `Install-AG-Quota-macOS.zip` (macOS).
> - **Or 1-line command:**
>   - Windows: `irm https://raw.githubusercontent.com/goulvant/Ranx-AG-Skills/main/setup-quota.ps1 | iex`
>   - macOS: `curl -fsSL https://raw.githubusercontent.com/goulvant/Ranx-AG-Skills/main/setup-quota.sh | sh`
> - Clean uninstaller included (`Uninstall-AG-Quota.cmd` on Windows, `--uninstall` on macOS).

### Windows (System Tray — automatic)

- **Smart standby mode** (shortcut created in the Windows Startup folder, no admin rights):
  - The 2 icons appear when Antigravity launches and disappear 2–4 seconds after it closes (`0` network calls while idle).
  - Also triggers a silent, non-blocking background `pull` of your skills as soon as Antigravity opens, even when resuming an existing conversation.
  - Refreshes every **5 minutes** + at the end of each turn (`Stop`).
- Displays **2 circled numbers (4 × 25% arcs) with a transparent background**, side by side: **5-hour window** (left) and **Weekly window** (right), with a hover tooltip (local reset time/date):
  - `100% – 34%`: soft blue (`#6BA4E8`)
  - `33% – 11%`: pale yellow (`#DED08B`)
  - `10% – 0%`: soft red (`#D66B6B`), blinking at `1%` and `0%`
- *(On first launch in Windows 11, drag the 2 icons out of the `^` chevron to pin them to the taskbar.)*

### macOS (native CLI + optional SwiftBar/xbar)

- **Quick check in Terminal** (zero dependencies, uses `agy` + native JXA):
  ```sh
  sh ~/.gemini/config/plugins/ag-skills/scripts/quota-check.sh
  ```
- **macOS menu bar (optional, via SwiftBar / xbar):**
  ```sh
  ln -sf "$HOME/.gemini/config/plugins/ag-skills/scripts/macos-quota.5m.sh" \
         "$HOME/Library/Application Support/SwiftBar/Plugins/ag-quota.5m.sh"
  ```

---

## How Sync Works

- **As soon as Antigravity opens (Windows, with Tray enabled):** a silent, asynchronous `pull` runs immediately in the background to fetch the latest skills without waiting for a new conversation.
- **On every session start (`SessionStart`):**
  1. `git pull --rebase --autostash` to fetch the latest version of your skills.
  2. **Safe auto-migration** of any personal skills found in `~/.gemini/config/skills/` into `plugins/ag-skills/skills/` (copy + SHA-256 verification before removing the old folder; on conflict, no file is overwritten and a warning is written to `scripts/sync.log`).
  3. Automatic push if local skills were migrated or if offline commits were pending.
- **At the end of every turn (`Stop`):** detects any local change (or new skill), updates the synced skills table, commits, and pushes automatically to GitHub (instant exit with zero network calls when nothing changed).
- **Offline / Conflict:** never blocks Antigravity; any errors are logged in `scripts/sync.log`.

## Synced Skills

The automatically maintained table of synced skills is located in [README.md](README.md#skills-synchronisés) (updated by `sync-skills.ps1` / `sync-skills.sh`).
