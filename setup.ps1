<#
.SYNOPSIS
    Assistant d'installation interactif pour Ranx-AG-Skills (Windows).
    Compatible PC personnels et PC d'entreprise à fortes politiques de sécurité.
#>

[CmdletBinding()]
param(
    [string]$RepoUrl = '',
    [switch]$NoTray,
    [switch]$SkipAgyInstall
)

$ErrorActionPreference = 'Stop'
$templateRepo = 'goulvant/Ranx-AG-Skills'
$templateUrl  = "https://github.com/$templateRepo"
$targetDir    = Join-Path $env:USERPROFILE '.gemini\config\plugins\ag-skills'

function Write-Step {
    param([string]$Message)
    Write-Host ""
    Write-Host "=== $Message ===" -ForegroundColor Cyan
}

function Write-Ok   { param([string]$m) Write-Host "  [OK] $m" -ForegroundColor Green }
function Write-Warn { param([string]$m) Write-Host "  [!]  $m" -ForegroundColor Yellow }
function Write-Err  { param([string]$m) Write-Host "  [X]  $m" -ForegroundColor Red }

function Test-WshEnabled {
    foreach ($hive in @('HKLM:\Software\Microsoft\Windows Script Host\Settings', 'HKCU:\Software\Microsoft\Windows Script Host\Settings')) {
        try {
            if (Test-Path -LiteralPath $hive) {
                $val = (Get-ItemProperty -LiteralPath $hive -Name 'Enabled' -ErrorAction SilentlyContinue).Enabled
                if ($null -ne $val -and [int]$val -eq 0) { return $false }
            }
        } catch {}
    }
    return $true
}

Write-Host ""
Write-Host "==============================================" -ForegroundColor Blue
Write-Host "   AG - Skills — Assistant d'installation     " -ForegroundColor White
Write-Host "   (Windows · Mode entreprise compatible)     " -ForegroundColor DarkGray
Write-Host "==============================================" -ForegroundColor Blue

# ---------------------------------------------------------
# Étape 1 : Vérification des prérequis
# ---------------------------------------------------------
Write-Step "1/5 Vérification des prérequis"

if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    Write-Err "Git est introuvable dans le PATH."
    Write-Host "Installez Git puis relancez cet assistant :"
    Write-Host "  winget install --id Git.Git -e --source winget"
    Write-Host "  ou : https://git-scm.com/download/win"
    exit 1
}
$gitVer = (git --version) -join ''
Write-Ok "Git détecté ($gitVer)"

$gitName = (git config --global user.name 2>$null)
$gitMail = (git config --global user.email 2>$null)
if ([string]::IsNullOrWhiteSpace($gitName)) {
    $gitName = Read-Host "  Votre nom/pseudo pour les commits Git (ex. Prenom Nom)"
    if (-not [string]::IsNullOrWhiteSpace($gitName)) {
        git config --global user.name $gitName
    }
}
if ([string]::IsNullOrWhiteSpace($gitMail)) {
    $gitMail = Read-Host "  Votre e-mail Git (ex. vous@users.noreply.github.com)"
    if (-not [string]::IsNullOrWhiteSpace($gitMail)) {
        git config --global user.email $gitMail
    }
}
if ($gitName -and $gitMail) {
    Write-Ok "Identité Git configurée : $gitName <$gitMail>"
}

# Vérification du CLI officiel agy (optionnel, requis uniquement pour l'indicateur de quota)
$agyBin = Join-Path $env:LOCALAPPDATA 'agy\bin\agy.exe'
$hasAgy = (Test-Path -LiteralPath $agyBin -PathType Leaf) -or ($null -ne (Get-Command agy -ErrorAction SilentlyContinue))
if ($hasAgy) {
    Write-Ok "CLI officiel agy détecté"
} elseif (-not $SkipAgyInstall -and -not $NoTray) {
    Write-Warn "CLI officiel agy non trouvé (requis uniquement pour l'indicateur de quota)."
    $ans = Read-Host "  Installer le CLI officiel agy maintenant ? [O/n]"
    if ($ans -eq '' -or $ans -match '^[OoYy]') {
        try {
            Invoke-RestMethod -Uri 'https://antigravity.google/cli/install.ps1' | Invoke-Expression
            Write-Ok "CLI agy installé"
        } catch {
            Write-Warn "Installation automatique d'agy impossible ($($_.Exception.Message)). La synchro des skills fonctionnera quand même."
        }
    }
}

# ---------------------------------------------------------
# Étape 2 : Diagnostic sécurité / PC d'entreprise
# ---------------------------------------------------------
Write-Step "2/5 Diagnostic sécurité (PC d'entreprise)"

$langMode = $ExecutionContext.SessionState.LanguageMode
$disableTray = [bool]$NoTray

if ($langMode -eq 'FullLanguage') {
    Write-Ok "PowerShell LanguageMode : FullLanguage"
} else {
    Write-Warn "PowerShell LanguageMode : $langMode (mode restreint AppLocker/WDAC)"
    Write-Host "     -> La synchro Git des skills reste 100% opérationnelle ; l'indicateur Tray sera automatiquement désactivé."
    $disableTray = $true
}

if (Test-WshEnabled) {
    Write-Ok "Windows Script Host (WSH) : autorisé"
} else {
    Write-Warn "Windows Script Host (.vbs) bloqué par GPO -> lancement direct sans .vbs utilisé automatiquement."
}

$sslBackend = (git config --global http.sslBackend 2>$null)
if ($sslBackend -eq 'schannel') {
    Write-Ok "Git SSL backend : schannel (certificats d'entreprise Windows pris en charge)"
} else {
    Write-Warn "Git SSL backend actuel : $(if ($sslBackend) { $sslBackend } else { 'par défaut' })"
    Write-Host "     En cas d'erreur SSL derrière un proxy d'entreprise, exécutez :"
    Write-Host "       git config --global http.sslBackend schannel"
}

if (-not $disableTray -and $langMode -eq 'FullLanguage') {
    $ansTray = Read-Host "  Activer l'indicateur visuel de quota (System Tray) ? [O/n]"
    if ($ansTray -match '^[Nn]') {
        $disableTray = $true
    }
}

# ---------------------------------------------------------
# Étape 3 : Choix / création du dépôt GitHub privé
# ---------------------------------------------------------
Write-Step "3/5 Configuration de votre dépôt GitHub privé"

$hasGh = $false
if (Get-Command gh -ErrorAction SilentlyContinue) {
    $null = gh auth status 2>&1
    if ($LASTEXITCODE -eq 0) { $hasGh = $true }
}

if ([string]::IsNullOrWhiteSpace($RepoUrl)) {
    if ($hasGh) {
        Write-Host "  GitHub CLI (gh) est connecté."
        Write-Host "  [1] Créer automatiquement un nouveau dépôt PRIVÉ à partir du template (recommandé)"
        Write-Host "  [2] Utiliser l'URL d'un dépôt privé déjà créé"
        $choice = Read-Host "  Votre choix [1/2]"
        if ($choice -eq '' -or $choice -eq '1') {
            $newName = Read-Host "  Nom de votre nouveau dépôt privé [ag-skills]"
            if ([string]::IsNullOrWhiteSpace($newName)) { $newName = 'ag-skills' }
            Write-Host "  Création du dépôt privé '$newName' depuis $templateRepo..."
            gh repo create $newName --template $templateRepo --private | Out-Null
            if ($LASTEXITCODE -ne 0) {
                Write-Err "Échec de la création via gh. Créez le dépôt manuellement puis relancez."
                exit 1
            }
            $RepoUrl = (gh repo view $newName --json url -q '.url').Trim()
            if ($RepoUrl -notmatch '\.git$') { $RepoUrl += '.git' }
            Write-Ok "Dépôt privé créé : $RepoUrl"
        }
    }

    if ([string]::IsNullOrWhiteSpace($RepoUrl)) {
        Write-Host ""
        Write-Host "  Sur GitHub, ouvrez : $templateUrl"
        Write-Host "  Cliquez sur 'Use this template' -> 'Create a new repository' (choisissez Private)."
        Write-Host ""
        $RepoUrl = (Read-Host "  Collez l'URL HTTPS de VOTRE dépôt privé (ex. https://github.com/vous/ag-skills.git)").Trim()
    }
}

if ([string]::IsNullOrWhiteSpace($RepoUrl)) {
    Write-Err "Aucune URL de dépôt fournie. Abandon."
    exit 1
}

if ($RepoUrl -match 'goulvant/Ranx-AG-Skills(\.git|/)?$') {
    Write-Err "Vous avez indiqué l'URL du template public ($templateRepo)."
    Write-Host "Créez d'abord VOTRE propre dépôt privé via 'Use this template', puis relancez avec son URL."
    exit 1
}

# Extraction propre de OWNER/REPO si GitHub HTTPS/SSH
$ownerRepo = ''
if ($RepoUrl -match 'github\.com[:/]([^/]+/[^/]+?)(?:\.git|/)?$') {
    $ownerRepo = $matches[1]
}

# ---------------------------------------------------------
# Étape 4 : Clonage et personnalisation locale
# ---------------------------------------------------------
Write-Step "4/5 Installation dans Antigravity"

$pluginsParent = Split-Path -Parent $targetDir
if (-not (Test-Path -LiteralPath $pluginsParent -PathType Container)) {
    New-Item -ItemType Directory -Path $pluginsParent -Force | Out-Null
}

if (Test-Path -LiteralPath $targetDir) {
    Write-Warn "Le dossier '$targetDir' existe déjà."
    $ansBk = Read-Host "  Le sauvegarder et réinstaller proprement ? [o/N]"
    if ($ansBk -notmatch '^[OoYy]') {
        Write-Host "  Installation annulée (dossier existant conservé)."
        exit 0
    }
    $backupDir = "$targetDir.backup-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
    Move-Item -LiteralPath $targetDir -Destination $backupDir
    Write-Ok "Ancien dossier sauvegardé dans : $backupDir"
}

git clone $RepoUrl $targetDir
if ($LASTEXITCODE -ne 0) {
    Write-Err "Échec du clonage de $RepoUrl. Vérifiez votre authentification GitHub."
    exit 1
}
Write-Ok "Plugin cloné dans : $targetDir"

# Désactivation explicite du tray si demandée ou imposée par la politique d'entreprise
if ($disableTray) {
    New-Item -ItemType File -Path (Join-Path $targetDir 'scripts\.no-tray') -Force | Out-Null
    Write-Ok "Indicateur Tray désactivé localement (scripts\.no-tray créé, ignoré par Git)."
}

# Personnalisation de plugin.json et rules/AGENTS.md
$repoCleanUrl = $RepoUrl -replace '\.git$', ''
$pluginJsonPath = Join-Path $targetDir 'plugin.json'
if (Test-Path -LiteralPath $pluginJsonPath -PathType Leaf) {
    $pj = Get-Content -LiteralPath $pluginJsonPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $pj.repository = $repoCleanUrl
    if (-not [string]::IsNullOrWhiteSpace($gitName)) {
        if ($pj.PSObject.Properties['author']) {
            $pj.author = $gitName
        } else {
            $pj | Add-Member -NotePropertyName 'author' -NotePropertyValue $gitName
        }
    }
    $jsonOut = ($pj | ConvertTo-Json -Depth 4) + "`r`n"
    Set-Content -LiteralPath $pluginJsonPath -Value $jsonOut -NoNewline -Encoding UTF8
}

$agentsPath = Join-Path $targetDir 'rules\AGENTS.md'
if ((Test-Path -LiteralPath $agentsPath -PathType Leaf) -and $ownerRepo) {
    $agContent = Get-Content -LiteralPath $agentsPath -Raw -Encoding UTF8
    $agContent = $agContent -replace 'votre dépôt GitHub privé', "votre dépôt GitHub privé ``$ownerRepo``"
    Set-Content -LiteralPath $agentsPath -Value $agContent -NoNewline -Encoding UTF8
}

$st = git -C $targetDir status --porcelain
if (-not [string]::IsNullOrWhiteSpace($st)) {
    git -C $targetDir add plugin.json rules/AGENTS.md
    git -C $targetDir commit -m "chore: configure personal repository ($ownerRepo)" | Out-Null
    $null = git -C $targetDir push 2>&1
    if ($LASTEXITCODE -eq 0) {
        Write-Ok "Configuration personnalisée poussée sur votre dépôt privé"
    } else {
        Write-Warn "Commit local effectué ; il sera poussé automatiquement à la prochaine synchronisation."
    }
}

# ---------------------------------------------------------
# Étape 5 : Test de synchronisation & rappel Windows 11
# ---------------------------------------------------------
Write-Step "5/5 Vérification finale"

$syncScript = Join-Path $targetDir 'scripts\sync-skills.ps1'
if (Test-Path -LiteralPath $syncScript -PathType Leaf) {
    & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $syncScript -Mode pull | Out-Null
    Write-Ok "Test de synchronisation exécuté"
}

Write-Host ""
Write-Host "Installation terminée !" -ForegroundColor Green
Write-Host "  1. Ouvrez (ou redémarrez) Antigravity."
if (-not $disableTray) {
    Write-Host "  2. Sous Windows 11, cliquez sur le chevron '^' près de l'horloge"
    Write-Host "     et faites glisser les 2 icônes de quota (5h à gauche, Semaine à droite) pour les épingler."
}
Write-Host "  3. Pour une 2e machine, clonez simplement VOTRE dépôt privé :"
Write-Host "     git clone $RepoUrl `"$targetDir`""
Write-Host ""
