<#
.SYNOPSIS
    Affiche deux chiffres côte à côte (sans fond) dans le System Tray Windows :
    - Gauche : % restant du quota 5 heures
    - Droite : % restant du quota hebdomadaire
    Se lance automatiquement avec Antigravity (via le hook SessionStart d'ag-skills)
    et se ferme automatiquement quand Antigravity est quitté.
#>

[CmdletBinding()]
param(
    [int]$RefreshMinutes = 5
)

$ErrorActionPreference = 'Continue'

# Garde-fou entreprise : sortie propre en mode PowerShell Constrained Language (AppLocker/WDAC)
if ($ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage') {
    exit 0
}

# --- Instance unique (Mutex) ---
$createdNew = $false
$mutex = New-Object System.Threading.Mutex($true, 'Local\AntigravityQuotaTray_v1', [ref]$createdNew)
if (-not $createdNew) {
    exit 0
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

# P/Invoke pour libérer proprement les handles HICON (zéro fuite GDI)
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class TrayNative {
    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool DestroyIcon(IntPtr hIcon);
}
"@

$script:signalFile      = Join-Path $env:TEMP 'ag-quota-refresh.signal'
$script:lastSignalWrite = [DateTime]::MinValue
$script:lastFetch       = [DateTime]::MinValue
$script:isFetching      = $false
$script:missingAgCount  = 0

# État courant des 2 quotas (pour le clignotement à 1 % et 0 %)
$script:pct5h     = -1
$script:pctWeekly = -1
$script:tip5h     = 'Antigravity 5h : chargement...'
$script:tipWeekly = 'Antigravity Semaine : chargement...'
$script:blinkOn   = $true
$script:trayShown = $false

function Resolve-AgyPath {
    $cmd = Get-Command 'agy' -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    $defaultPath = Join-Path $env:LOCALAPPDATA 'agy\bin\agy.exe'
    if (Test-Path -LiteralPath $defaultPath) { return $defaultPath }
    return $null
}

function Test-AntigravityRunning {
    $procs = Get-Process -Name 'Antigravity', 'agy' -ErrorAction SilentlyContinue
    return ($null -ne $procs -and @($procs).Count -gt 0)
}

function Get-ColorForPercent {
    param([int]$Percent)
    if ($Percent -lt 0)   { return '#9CA3AF' } # Gris discret (chargement / indispo)
    if ($Percent -ge 34)  { return '#6BA4E8' } # Bleu doux (100% à 34%)
    if ($Percent -ge 11)  { return '#DED08B' } # Jaune pâle (33% à 11%)
    return '#D66B6B'                           # Rouge doux (10% à 0%)
}

function New-NumberIcon {
    param(
        [string]$Text,
        [int]$Percent,
        [bool]$Hidden = $false
    )

    $size = 32
    $bmp = New-Object System.Drawing.Bitmap($size, $size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    try {
        $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAliasGridFit
        $g.Clear([System.Drawing.Color]::Transparent)

        if (-not $Hidden -and -not [string]::IsNullOrEmpty($Text)) {
            $hex = Get-ColorForPercent $Percent
            $textColor = [System.Drawing.ColorTranslator]::FromHtml($hex)

            # Anneau segmenté en 4 arcs (coupes fines à 12h, 3h, 6h, 9h -> repères 25/50/75/100 %)
            if ($Percent -ge 0) {
                $ringRect = New-Object System.Drawing.RectangleF(0.8, 0.8, ($size - 1.6), ($size - 1.6))
                $trackColor = [System.Drawing.Color]::FromArgb(45, $textColor.R, $textColor.G, $textColor.B)
                $trackPen = New-Object System.Drawing.Pen($trackColor, 1.4)
                $trackPen.StartCap = [System.Drawing.Drawing2D.LineCap]::Flat
                $trackPen.EndCap   = [System.Drawing.Drawing2D.LineCap]::Flat

                $arcPen = New-Object System.Drawing.Pen($textColor, 1.7)
                $arcPen.StartCap = [System.Drawing.Drawing2D.LineCap]::Flat
                $arcPen.EndCap   = [System.Drawing.Drawing2D.LineCap]::Flat

                $halfGap = 3.5 # 7 degrés d'écart net entre chaque quart
                $pctClamped = [Math]::Max(0, [Math]::Min(100, $Percent))
                $activeEnd = -90.0 + (360.0 * $pctClamped / 100.0)

                for ($q = 0; $q -lt 4; $q++) {
                    $segStart = -90.0 + ($q * 90.0) + $halfGap
                    $segEnd   = -90.0 + (($q + 1) * 90.0) - $halfGap
                    $g.DrawArc($trackPen, $ringRect, [float]$segStart, [float]($segEnd - $segStart))

                    $fillEnd = [Math]::Min($segEnd, $activeEnd)
                    if ($fillEnd -gt $segStart) {
                        $g.DrawArc($arcPen, $ringRect, [float]$segStart, [float]($fillEnd - $segStart))
                    }
                }

                $arcPen.Dispose()
                $trackPen.Dispose()
            }

            # Chiffre maximisé et centré optiquement au pixel près via GraphicsPath + GetBounds()
            $family = New-Object System.Drawing.FontFamily('Segoe UI')
            $sf = [System.Drawing.StringFormat]::GenericTypographic.Clone()
            $path = New-Object System.Drawing.Drawing2D.GraphicsPath
            $emSize = if ($Text.Length -ge 3) { 16.0 } elseif ($Text.Length -eq 1) { 23.0 } else { 21.5 }
            $path.AddString($Text, $family, [int][System.Drawing.FontStyle]::Bold, [float]$emSize, (New-Object System.Drawing.PointF(0, 0)), $sf)

            $bounds = $path.GetBounds()
            if ($bounds.Width -gt 0 -and $bounds.Height -gt 0) {
                $maxDiag = 24.5
                $diag = [Math]::Sqrt(($bounds.Width * $bounds.Width) + ($bounds.Height * $bounds.Height))
                $scale = if ($diag -gt $maxDiag) { [float]($maxDiag / $diag) } else { [float]1.0 }

                $cx = $bounds.X + ($bounds.Width / 2.0)
                $cy = $bounds.Y + ($bounds.Height / 2.0)

                $matrix = New-Object System.Drawing.Drawing2D.Matrix
                $matrix.Translate([float]($size / 2.0), [float]($size / 2.0))
                if ($scale -lt 1.0) { $matrix.Scale($scale, $scale) }
                $matrix.Translate([float](-$cx), [float](-$cy))
                $path.Transform($matrix)
                $matrix.Dispose()
            }

            $brush = New-Object System.Drawing.SolidBrush($textColor)
            $g.FillPath($brush, $path)

            $brush.Dispose()
            $path.Dispose()
            $sf.Dispose()
            $family.Dispose()
        }

        $hIcon = $bmp.GetHicon()
        $icon = [System.Drawing.Icon]::FromHandle($hIcon).Clone()
        [void][TrayNative]::DestroyIcon($hIcon)
        return $icon
    } finally {
        $g.Dispose()
        $bmp.Dispose()
    }
}

function Set-NotifyIconSafe {
    param(
        [System.Windows.Forms.NotifyIcon]$NotifyIcon,
        [System.Drawing.Icon]$NewIcon,
        [string]$Tooltip
    )
    $old = $NotifyIcon.Icon
    $NotifyIcon.Icon = $NewIcon
    if ($Tooltip.Length -gt 63) { $Tooltip = $Tooltip.Substring(0, 60) + '...' }
    $NotifyIcon.Text = $Tooltip
    if ($null -ne $old) { $old.Dispose() }
}

function Render-Icons {
    $t5 = if ($script:pct5h -ge 0)     { "$($script:pct5h)" }     else { '--' }
    $tw = if ($script:pctWeekly -ge 0) { "$($script:pctWeekly)" } else { '--' }

    # Clignotement à 1 % et 0 %
    $hide5 = ($script:pct5h -ge 0 -and $script:pct5h -le 1) -and (-not $script:blinkOn)
    $hideW = ($script:pctWeekly -ge 0 -and $script:pctWeekly -le 1) -and (-not $script:blinkOn)

    Set-NotifyIconSafe $icon5h     (New-NumberIcon $t5 $script:pct5h     $hide5) $script:tip5h
    Set-NotifyIconSafe $iconWeekly (New-NumberIcon $tw $script:pctWeekly $hideW) $script:tipWeekly
}

function Format-ResetTime {
    param(
        [string]$IsoUtc,
        [bool]$IncludeDate = $false
    )
    if ([string]::IsNullOrWhiteSpace($IsoUtc)) { return '' }
    try {
        $local = [DateTimeOffset]::Parse($IsoUtc).ToLocalTime()
        if ($IncludeDate) { return $local.ToString('dd/MM HH:mm') }
        return $local.ToString('HH:mm')
    } catch {
        return $IsoUtc
    }
}

function Parse-AgyUsageJson {
    param([string]$JsonText)

    $result = [pscustomobject]@{
        FiveHourPct   = -1
        FiveHourReset = ''
        WeeklyPct     = -1
        WeeklyReset   = ''
        RawError      = ''
    }

    try {
        $data = $JsonText | ConvertFrom-Json
        $groups = @()
        if ($data.command -and $data.command.data -and $data.command.data.groups) {
            $groups = @($data.command.data.groups)
        }

        foreach ($grp in $groups) {
            foreach ($b in @($grp.buckets)) {
                if ($null -eq $b -or $null -eq $b.remaining_fraction) { continue }
                $pct = [int][Math]::Round([double]$b.remaining_fraction * 100)
                if ($b.id -eq 'gemini-5h' -or ($b.window -eq '5h' -and $result.FiveHourPct -lt 0)) {
                    $result.FiveHourPct   = $pct
                    $result.FiveHourReset = Format-ResetTime ([string]$b.reset_time) $false
                } elseif ($b.id -eq 'gemini-weekly' -or ($b.window -eq 'weekly' -and $result.WeeklyPct -lt 0)) {
                    $result.WeeklyPct   = $pct
                    $result.WeeklyReset = Format-ResetTime ([string]$b.reset_time) $true
                }
            }
        }
    } catch {
        $result.RawError = $_.Exception.Message
    }
    return $result
}

# --- Menu contextuel commun ---
$menu = New-Object System.Windows.Forms.ContextMenuStrip
$itemHeader5h = $menu.Items.Add('Quota 5h : --')
$itemHeader5h.Enabled = $false
$itemHeaderWk = $menu.Items.Add('Quota Semaine : --')
$itemHeaderWk.Enabled = $false
[void]$menu.Items.Add('-')
$itemRefresh = $menu.Items.Add('Rafraîchir maintenant')
$itemExit    = $menu.Items.Add('Quitter')

# --- 2 icônes côte à côte (5h à gauche, Semaine à droite) ---
$iconWeekly = New-Object System.Windows.Forms.NotifyIcon
$iconWeekly.ContextMenuStrip = $menu
$iconWeekly.Visible = $false

$icon5h = New-Object System.Windows.Forms.NotifyIcon
$icon5h.ContextMenuStrip = $menu
$icon5h.Visible = $false

function Invoke-SkillsPullAsync {
    try {
        $syncScript = Join-Path $PSScriptRoot 'sync-skills.ps1'
        if (-not (Test-Path -LiteralPath $syncScript -PathType Leaf)) { return }
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = 'powershell.exe'
        $psi.Arguments = "-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$syncScript`" -Mode pull"
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $null = [System.Diagnostics.Process]::Start($psi)
    } catch {
        # Silencieux : ne bloque jamais le tray
    }
}

function Show-TrayIcons {
    if ($script:trayShown) { return }
    $script:trayShown = $true
    # Windows 11 insère chaque nouvelle icône par la gauche :
    # afficher Semaine en 1er (droite), pause 150ms, puis 5h en 2e (gauche).
    Set-NotifyIconSafe $iconWeekly (New-NumberIcon '--' -1 $false) $script:tipWeekly
    $iconWeekly.Visible = $true
    Start-Sleep -Milliseconds 150
    Set-NotifyIconSafe $icon5h (New-NumberIcon '--' -1 $false) $script:tip5h
    $icon5h.Visible = $true

    $timerRefresh.Start()
    $timerSignal.Start()
    Invoke-SkillsPullAsync
    Update-Quotas
}

function Hide-TrayIcons {
    if (-not $script:trayShown) { return }
    $script:trayShown = $false
    $timerRefresh.Stop()
    $timerSignal.Stop()
    $timerBlink.Stop()
    $script:blinkOn = $true
    $icon5h.Visible = $false
    $iconWeekly.Visible = $false
}

function Close-TrayApp {
    $timerRefresh.Stop()
    $timerSignal.Stop()
    $timerBlink.Stop()
    $timerWatchdog.Stop()
    $icon5h.Visible = $false
    $iconWeekly.Visible = $false
    $icon5h.Dispose()
    $iconWeekly.Dispose()
    [System.Windows.Forms.Application]::Exit()
}

function Update-Quotas {
    if ($script:isFetching) { return }
    $script:isFetching = $true
    $script:lastFetch = Get-Date
    try {
        $agyPath = Resolve-AgyPath
        if (-not $agyPath) {
            $script:pct5h     = -1
            $script:pctWeekly = -1
            $script:tip5h     = 'Quota 5h : agy CLI introuvable'
            $script:tipWeekly = 'Quota Semaine : agy CLI introuvable'
            $itemHeader5h.Text = $script:tip5h
            $itemHeaderWk.Text = $script:tipWeekly
            Render-Icons
            return
        }

        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $agyPath
        $psi.Arguments = 'usage --json'
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true

        $proc = [System.Diagnostics.Process]::Start($psi)
        $stdout = $proc.StandardOutput.ReadToEnd()
        $null = $proc.WaitForExit(15000)
        if (-not $proc.HasExited) {
            try { $proc.Kill() } catch {}
            return
        }

        $parsed = Parse-AgyUsageJson $stdout
        $script:pct5h     = $parsed.FiveHourPct
        $script:pctWeekly = $parsed.WeeklyPct

        $script:tip5h     = if ($script:pct5h -ge 0)     { "Quota 5h : $($script:pct5h)% restant" }     else { 'Quota 5h : indisponible' }
        $script:tipWeekly = if ($script:pctWeekly -ge 0) { "Quota Semaine : $($script:pctWeekly)% restant" } else { 'Quota Semaine : indisponible' }
        if ($parsed.FiveHourReset) { $script:tip5h     += " (reset $($parsed.FiveHourReset))" }
        if ($parsed.WeeklyReset)   { $script:tipWeekly += " (reset $($parsed.WeeklyReset))" }

        $itemHeader5h.Text = $script:tip5h
        $itemHeaderWk.Text = $script:tipWeekly

        if (($script:pct5h -ge 0 -and $script:pct5h -le 1) -or ($script:pctWeekly -ge 0 -and $script:pctWeekly -le 1)) {
            if (-not $timerBlink.Enabled) { $timerBlink.Start() }
        } else {
            if ($timerBlink.Enabled) { $timerBlink.Stop() }
            $script:blinkOn = $true
        }

        Render-Icons
    } catch {
        # Ne jamais faire planter le tray
    } finally {
        $script:isFetching = $false
    }
}

$itemRefresh.Add_Click({ Update-Quotas })
$itemExit.Add_Click({ Close-TrayApp })

# Timer de clignotement (700 ms, actif uniquement quand un chiffre <= 1 %)
$timerBlink = New-Object System.Windows.Forms.Timer
$timerBlink.Interval = 700
$timerBlink.Add_Tick({
    $script:blinkOn = -not $script:blinkOn
    Render-Icons
})

# Timer de rafraîchissement périodique (5 minutes, actif uniquement quand Antigravity tourne)
$timerRefresh = New-Object System.Windows.Forms.Timer
$timerRefresh.Interval = [Math]::Max(60000, $RefreshMinutes * 60 * 1000)
$timerRefresh.Add_Tick({ Update-Quotas })

# Timer léger (3s) pour réagir au signal du hook Stop d'Antigravity (anti-rebond 15s)
$timerSignal = New-Object System.Windows.Forms.Timer
$timerSignal.Interval = 3000
$timerSignal.Add_Tick({
    if (-not $script:trayShown) { return }
    if (Test-Path -LiteralPath $script:signalFile) {
        $wt = (Get-Item -LiteralPath $script:signalFile -ErrorAction SilentlyContinue).LastWriteTime
        if ($wt -gt $script:lastSignalWrite) {
            $script:lastSignalWrite = $wt
            if (((Get-Date) - $script:lastFetch).TotalSeconds -ge 15) {
                Update-Quotas
            }
        }
    }
})

# Watchdog (2s) : affiche les icônes dès qu'Antigravity démarre, les masque 2 à 4s après sa fermeture
$timerWatchdog = New-Object System.Windows.Forms.Timer
$timerWatchdog.Interval = 2000
$timerWatchdog.Add_Tick({
    if (Test-AntigravityRunning) {
        $script:missingAgCount = 0
        if (-not $script:trayShown) {
            Show-TrayIcons
        }
    } else {
        $script:missingAgCount++
        if ($script:trayShown -and $script:missingAgCount -ge 2) {
            Hide-TrayIcons
        }
    }
})
$timerWatchdog.Start()

# Vérification initiale immédiate au démarrage de la boucle WinForms
$timerInit = New-Object System.Windows.Forms.Timer
$timerInit.Interval = 300
$timerInit.Add_Tick({
    $timerInit.Stop()
    $timerInit.Dispose()
    if (Test-AntigravityRunning) {
        Show-TrayIcons
    }
})
$timerInit.Start()

try {
    [System.Windows.Forms.Application]::Run()
} finally {
    $mutex.ReleaseMutex()
    $mutex.Dispose()
}
