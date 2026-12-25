<#
.SYNOPSIS
    Installation autonome de l'indicateur de quota Antigravity (Windows System Tray).
    Ne nécessite ni Git, ni compte GitHub, ni dépôt privé, ni droits administrateur.
#>

[CmdletBinding()]
param(
    [string]$InstallDir = (Join-Path $env:LOCALAPPDATA 'AG-Quota'),
    [string]$BaseRawUrl = 'https://raw.githubusercontent.com/goulvant/Ranx-AG-Skills/main',
    [switch]$NoStartup,
    [switch]$NoLaunch,
    [switch]$SkipAgyInstall,
    [switch]$NonInteractive,
    [switch]$Uninstall
)

$ErrorActionPreference = 'Stop'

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

function Download-ScriptFile {
    param(
        [string]$RelativePath,
        [string]$DestinationPath
    )
    $localCandidate = $null
    if ($PSScriptRoot) {
        $cand = Join-Path $PSScriptRoot $RelativePath
        if (Test-Path -LiteralPath $cand -PathType Leaf) {
            $localCandidate = $cand
        }
    }

    if ($localCandidate -and -not $env:AG_QUOTA_FORCE_REMOTE) {
        Copy-Item -LiteralPath $localCandidate -Destination $DestinationPath -Force
        return
    }

    $url = "$($BaseRawUrl.TrimEnd('/'))/$($RelativePath -replace '\\', '/')"
    $curl = Get-Command 'curl.exe' -ErrorAction SilentlyContinue
    if ($curl) {
        & $curl.Source -fsSL $url -o $DestinationPath
        if ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $DestinationPath -PathType Leaf) -and (Get-Item -LiteralPath $DestinationPath).Length -gt 0) {
            return
        }
    }

    $ProgressPreference = 'SilentlyContinue'
    try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch {}
    Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $DestinationPath
    if (-not (Test-Path -LiteralPath $DestinationPath -PathType Leaf) -or (Get-Item -LiteralPath $DestinationPath).Length -le 0) {
        throw "Fichier téléchargé vide ou introuvable : $url"
    }
}

$startupDir   = [Environment]::GetFolderPath('Startup')
$shortcutPath = Join-Path $startupDir 'AG-Quota-Tray.lnk'

Write-Host ""
Write-Host "==============================================" -ForegroundColor Blue
Write-Host "   AG - Quota — Indicateur System Tray        " -ForegroundColor White
Write-Host "   (Windows · Installation autonome)          " -ForegroundColor DarkGray
Write-Host "==============================================" -ForegroundColor Blue

# ---------------------------------------------------------
# Mode désinstallation
# ---------------------------------------------------------
if ($Uninstall) {
    Write-Step "Désinstallation de AG - Quota"

    if (Test-Path -LiteralPath $shortcutPath -PathType Leaf) {
        Remove-Item -LiteralPath $shortcutPath -Force -ErrorAction SilentlyContinue
        Write-Ok "Raccourci de démarrage supprimé : $shortcutPath"
    }

    if (Test-Path -LiteralPath $InstallDir) {
        Remove-Item -LiteralPath $InstallDir -Recurse -Force -ErrorAction SilentlyContinue
        Write-Ok "Dossier supprimé : $InstallDir"
    } else {
        Write-Warn "Dossier déjà absent : $InstallDir"
    }

    Write-Host ""
    Write-Host "Désinstallation terminée." -ForegroundColor Green
    exit 0
}

# ---------------------------------------------------------
# Étape 1 : Diagnostic environnement
# ---------------------------------------------------------
Write-Step "1/4 Vérification de l'environnement"

$langMode = $ExecutionContext.SessionState.LanguageMode
if ($langMode -ne 'FullLanguage') {
    Write-Err "PowerShell est en mode restreint ($langMode — AppLocker/WDAC)."
    Write-Host "  L'indicateur graphique System Tray nécessite WinForms/.NET (FullLanguage)."
    Write-Host "  Sur ce poste d'entreprise, utilisez le CLI 'agy usage' dans un terminal."
    exit 1
}
Write-Ok "PowerShell LanguageMode : FullLanguage"

$wshEnabled = Test-WshEnabled
if ($wshEnabled) {
    Write-Ok "Windows Script Host (WSH) : autorisé"
} else {
    Write-Warn "Windows Script Host (.vbs) bloqué par GPO -> lancement direct sans .vbs utilisé."
}

$agyBin = Join-Path $env:LOCALAPPDATA 'agy\bin\agy.exe'
$hasAgy = (Test-Path -LiteralPath $agyBin -PathType Leaf) -or ($null -ne (Get-Command agy -ErrorAction SilentlyContinue))
if ($hasAgy) {
    Write-Ok "CLI officiel agy détecté"
} elseif (-not $SkipAgyInstall -and -not $NonInteractive) {
    Write-Warn "CLI officiel agy non trouvé (requis pour lire vos quotas Antigravity)."
    $ans = Read-Host "  Installer le CLI officiel agy maintenant ? [O/n]"
    if ($ans -eq '' -or $ans -match '^[OoYy]') {
        try {
            Invoke-RestMethod -Uri 'https://antigravity.google/cli/install.ps1' | Invoke-Expression
            Write-Ok "CLI agy installé"
        } catch {
            Write-Warn "Installation automatique d'agy impossible ($($_.Exception.Message))."
            Write-Host "     Installez-le manuellement puis relancez : https://antigravity.google/cli/install.ps1"
        }
    }
} else {
    Write-Warn "CLI officiel agy non détecté (installation ignorée)."
}

# ---------------------------------------------------------
# Étape 2 : Installation des fichiers
# ---------------------------------------------------------
Write-Step "2/4 Installation des fichiers dans $InstallDir"

if (-not (Test-Path -LiteralPath $InstallDir -PathType Container)) {
    New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null
}

$trayScriptPath = Join-Path $InstallDir 'quota-tray.ps1'
$vbsScriptPath  = Join-Path $InstallDir 'launch-tray.vbs'

Download-ScriptFile -RelativePath 'scripts\quota-tray.ps1' -DestinationPath $trayScriptPath
Write-Ok "Installé : $trayScriptPath"

Download-ScriptFile -RelativePath 'scripts\launch-tray.vbs' -DestinationPath $vbsScriptPath
Write-Ok "Installé : $vbsScriptPath"

# Génération d'un désinstallateur local en 1 clic
$uninstallCmdPath = Join-Path $InstallDir 'Uninstall-AG-Quota.cmd'
$uninstallContent = @"
@echo off
chcp 65001 >nul 2>&1
echo Desinstallation de AG - Quota...
if exist "%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup\AG-Quota-Tray.lnk" del /f /q "%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup\AG-Quota-Tray.lnk" >nul 2>&1
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Start-Sleep -Milliseconds 300; Remove-Item -LiteralPath '$InstallDir' -Recurse -Force -ErrorAction SilentlyContinue"
echo [OK] AG - Quota desinstalle.
pause
"@
Set-Content -LiteralPath $uninstallCmdPath -Value $uninstallContent -Encoding UTF8
Write-Ok "Désinstallateur créé : $uninstallCmdPath"

# ---------------------------------------------------------
# Étape 3 : Démarrage automatique utilisateur (sans admin)
# ---------------------------------------------------------
Write-Step "3/4 Démarrage automatique (mode veille intelligent)"

$setupStartup = -not $NoStartup
if ($setupStartup -and -not $NonInteractive) {
    $ansStart = Read-Host "  Lancer automatiquement avec Windows (mode veille 0 reseau hors Antigravity) ? [O/n]"
    if ($ansStart -match '^[Nn]') {
        $setupStartup = $false
    }
}

if ($setupStartup) {
    try {
        $wsh = New-Object -ComObject WScript.Shell
        $sc  = $wsh.CreateShortcut($shortcutPath)
        if ($wshEnabled) {
            $sc.TargetPath       = 'wscript.exe'
            $sc.Arguments        = "`"$vbsScriptPath`""
        } else {
            $sc.TargetPath       = 'powershell.exe'
            $sc.Arguments        = "-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$trayScriptPath`""
        }
        $sc.WorkingDirectory = $InstallDir
        $sc.WindowStyle      = 7
        $sc.Description      = 'Antigravity Quota System Tray (5h & Semaine)'
        $sc.Save()
        Write-Ok "Raccourci de démarrage créé : $shortcutPath"
    } catch {
        Write-Warn "Impossible de créer le raccourci de démarrage ($($_.Exception.Message))."
    }
} else {
    Write-Warn "Démarrage automatique non activé."
}

# ---------------------------------------------------------
# Étape 4 : Lancement immédiat
# ---------------------------------------------------------
Write-Step "4/4 Lancement de l'indicateur"

if (-not $NoLaunch) {
    try {
        if ($wshEnabled) {
            Start-Process -FilePath 'wscript.exe' -ArgumentList "`"$vbsScriptPath`"" -WindowStyle Hidden
        } else {
            Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-NonInteractive', '-WindowStyle', 'Hidden', '-ExecutionPolicy', 'Bypass', '-File', $trayScriptPath) -WindowStyle Hidden
        }
        Write-Ok "Indicateur lancé en arrière-plan (apparaît dès qu'Antigravity est ouvert)"
    } catch {
        Write-Warn "Lancement automatique impossible ($($_.Exception.Message))."
    }
} else {
    Write-Ok "Lancement différé (-NoLaunch)."
}

Write-Host ""
Write-Host "Installation de AG - Quota terminée !" -ForegroundColor Green
Write-Host "  1. Ouvrez Antigravity : les 2 icônes (5h à gauche, Semaine à droite) apparaissent automatiquement."
Write-Host "  2. Sous Windows 11, cliquez sur le chevron '^' près de l'horloge et glissez les 2 icônes pour les épingler."
Write-Host "  3. Pour désinstaller plus tard, double-cliquez sur :"
Write-Host "     $uninstallCmdPath"
Write-Host ""
