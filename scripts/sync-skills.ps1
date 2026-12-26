[CmdletBinding()]
param(
    [ValidateSet('pull', 'push')]
    [string]$Mode = 'pull'
)

$ErrorActionPreference = 'Continue'
$env:GIT_TERMINAL_PROMPT = '0'

# Cross-platform guard: delegate to POSIX script if executed via PowerShell Core on macOS/non-Windows
if ($IsMacOS -or [Environment]::OSVersion.Platform -ne 'Win32NT') {
    $shScript = Join-Path $PSScriptRoot 'sync-skills.sh'
    if (Test-Path -LiteralPath $shScript -PathType Leaf) {
        & sh $shScript $Mode
        exit $LASTEXITCODE
    }
    Write-Output '{}'
    exit 0
}

$repoDir = Split-Path -Parent $PSScriptRoot
$logFile = Join-Path $PSScriptRoot 'sync.log'
$script:isFullLanguage = ($ExecutionContext.SessionState.LanguageMode -eq 'FullLanguage')

function Write-SyncLog {
    param([string]$Message)
    try {
        $safeMsg = $Message -replace 'https?://[^@\s]+@', 'https://***@'
        $ts = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
        Add-Content -LiteralPath $logFile -Value "[$ts] [$Mode] $safeMsg" -Encoding UTF8
    } catch {
        # Never block hook on log failure
    }
}

function Read-TextFileUtf8 {
    param([string]$Path)
    if ($script:isFullLanguage) {
        try {
            return [System.IO.File]::ReadAllText($Path, [System.Text.UTF8Encoding]::new($false))
        } catch {
            # Fallback to cmdlet under restricted environments
        }
    }
    return (Get-Content -LiteralPath $Path -Raw -Encoding UTF8)
}

function Write-TextFileUtf8 {
    param(
        [string]$Path,
        [string]$Content
    )
    if ($script:isFullLanguage) {
        try {
            [System.IO.File]::WriteAllText($Path, $Content, [System.Text.UTF8Encoding]::new($false))
            return
        } catch {
            # Fallback to cmdlet under restricted environments
        }
    }
    Set-Content -LiteralPath $Path -Value $Content -NoNewline -Encoding UTF8
}

function Invoke-Git {
    param([string[]]$ArgsList)
    $out = & git -C $repoDir @ArgsList 2>&1
    return [pscustomobject]@{
        ExitCode = $LASTEXITCODE
        Output   = ($out | Out-String).Trim()
    }
}

function Get-CurrentBranch {
    $res = Invoke-Git @('symbolic-ref', '--short', 'HEAD')
    if ($res.ExitCode -eq 0 -and -not [string]::IsNullOrWhiteSpace($res.Output)) {
        return $res.Output.Trim()
    }
    return 'main'
}

function Enter-SyncLock {
    $lockObj = [pscustomobject]@{ Type = 'none'; Mutex = $null; Dir = $null; Acquired = $false }
    if ($script:isFullLanguage) {
        try {
            $m = New-Object System.Threading.Mutex($false, 'Local\AntigravitySkillsSync_v1')
            try {
                $acquired = $m.WaitOne(15000)
            } catch [System.Threading.AbandonedMutexException] {
                $acquired = $true
            }
            $lockObj.Type = 'mutex'
            $lockObj.Mutex = $m
            $lockObj.Acquired = $acquired
            return $lockObj
        } catch {
            # Fallback to lockdir below
        }
    }

    # CLM-safe fallback: atomic directory lock with stale-lock cleanup (> 60s)
    $lockDir = Join-Path $env:TEMP 'ag-skills-sync.lock'
    $deadline = (Get-Date).AddSeconds(15)
    while ((Get-Date) -lt $deadline) {
        try {
            if (Test-Path -LiteralPath $lockDir -PathType Container) {
                $age = (Get-Date) - (Get-Item -LiteralPath $lockDir -ErrorAction SilentlyContinue).LastWriteTime
                if ($age.TotalSeconds -gt 60) {
                    Remove-Item -LiteralPath $lockDir -Force -ErrorAction SilentlyContinue
                }
            }
            New-Item -ItemType Directory -Path $lockDir -ErrorAction Stop | Out-Null
            $lockObj.Type = 'dir'
            $lockObj.Dir = $lockDir
            $lockObj.Acquired = $true
            return $lockObj
        } catch {
            Start-Sleep -Milliseconds 200
        }
    }
    return $lockObj
}

function Exit-SyncLock {
    param($LockObj)
    if (-not $LockObj) { return }
    try {
        if ($LockObj.Type -eq 'mutex' -and $LockObj.Mutex) {
            if ($LockObj.Acquired) {
                try { $LockObj.Mutex.ReleaseMutex() } catch {}
            }
            $LockObj.Mutex.Dispose()
        } elseif ($LockObj.Type -eq 'dir' -and $LockObj.Acquired -and $LockObj.Dir) {
            Remove-Item -LiteralPath $LockObj.Dir -Force -ErrorAction SilentlyContinue
        }
    } catch {
        # Never block exit on lock release
    }
}

function Abort-RebaseIfNeeded {
    $gitDir = Join-Path $repoDir '.git'
    if ((Test-Path -LiteralPath (Join-Path $gitDir 'rebase-merge')) -or (Test-Path -LiteralPath (Join-Path $gitDir 'rebase-apply'))) {
        $null = Invoke-Git @('rebase', '--abort')
    }
}

function Get-AheadCount {
    $res = Invoke-Git @('rev-list', '--count', '@{u}..HEAD')
    if ($res.ExitCode -eq 0 -and $res.Output -match '^\d+$') {
        return [int]$res.Output
    }
    return 0
}

function Test-FoldersIdentical {
    param(
        [string]$SourceDir,
        [string]$TargetDir
    )
    $srcFiles = @(Get-ChildItem -LiteralPath $SourceDir -Recurse -File)
    $dstFiles = @(Get-ChildItem -LiteralPath $TargetDir -Recurse -File)
    if ($srcFiles.Count -ne $dstFiles.Count) {
        return $false
    }
    foreach ($sf in $srcFiles) {
        $rel = $sf.FullName.Substring($SourceDir.Length).TrimStart('\', '/')
        $dfPath = Join-Path $TargetDir $rel
        if (-not (Test-Path -LiteralPath $dfPath -PathType Leaf)) {
            return $false
        }
        $h1 = (Get-FileHash -LiteralPath $sf.FullName -Algorithm SHA256).Hash
        $h2 = (Get-FileHash -LiteralPath $dfPath -Algorithm SHA256).Hash
        if ($h1 -ne $h2) {
            return $false
        }
    }
    return $true
}

function Migrate-LegacySkills {
    $migrated = $false
    try {
        $pluginsDir = Split-Path -Parent $repoDir
        $configDir = Split-Path -Parent $pluginsDir
        if ((Split-Path -Leaf $configDir) -ne 'config') {
            return $false
        }
        $legacySkillsDir = Join-Path $configDir 'skills'
        $pluginSkillsDir = Join-Path $repoDir 'skills'

        if (-not (Test-Path -LiteralPath $legacySkillsDir -PathType Container)) {
            return $false
        }
        if ($legacySkillsDir -eq $pluginSkillsDir) {
            return $false
        }
        if (-not (Test-Path -LiteralPath $pluginSkillsDir -PathType Container)) {
            $null = New-Item -ItemType Directory -Path $pluginSkillsDir -Force
        }

        $candidates = @(Get-ChildItem -LiteralPath $legacySkillsDir -Directory -ErrorAction SilentlyContinue)
        foreach ($dir in $candidates) {
            $skillMd = Join-Path $dir.FullName 'SKILL.md'
            if (-not (Test-Path -LiteralPath $skillMd -PathType Leaf)) {
                continue
            }

            $dest = Join-Path $pluginSkillsDir $dir.Name
            if (-not (Test-Path -LiteralPath $dest)) {
                Copy-Item -LiteralPath $dir.FullName -Destination $dest -Recurse -Force -ErrorAction Stop
                if ((Test-Path -LiteralPath (Join-Path $dest 'SKILL.md') -PathType Leaf) -and (Test-FoldersIdentical -SourceDir $dir.FullName -TargetDir $dest)) {
                    Remove-Item -LiteralPath $dir.FullName -Recurse -Force -ErrorAction Stop
                    $migrated = $true
                } else {
                    Write-SyncLog "Migration verification failed for '$($dir.Name)': kept original in $legacySkillsDir"
                }
            } else {
                if (Test-FoldersIdentical -SourceDir $dir.FullName -TargetDir $dest) {
                    Remove-Item -LiteralPath $dir.FullName -Recurse -Force -ErrorAction Stop
                } else {
                    Write-SyncLog "Conflict on legacy skill '$($dir.Name)': differs from $dest. Original preserved in $($dir.FullName) (no data overwritten)."
                }
            }
        }
    } catch {
        Write-SyncLog "Legacy migration error: $($_.Exception.Message)"
    }
    return $migrated
}

function Get-SkillFrontmatterDescription {
    param([string]$SkillMdPath)
    try {
        $raw = Read-TextFileUtf8 -Path $SkillMdPath
        if ($raw -notmatch '(?s)^---\s*\r?\n(.*?)\r?\n---') { return '' }
        $fm = $matches[1] -split '\r?\n'
        $desc = ''
        for ($i = 0; $i -lt $fm.Count; $i++) {
            if ($fm[$i] -match '^description:\s*(.*)$') {
                $val = $matches[1].Trim()
                if ($val -match '^[>|]-?$') {
                    $lines = @()
                    for ($j = $i + 1; $j -lt $fm.Count; $j++) {
                        if ($fm[$j] -match '^\s+(.+)$') {
                            $lines += $matches[1].Trim()
                        } elseif ($fm[$j] -match '^\S') {
                            break
                        }
                    }
                    $desc = ($lines -join ' ')
                } else {
                    $desc = $val.Trim('"').Trim("'")
                }
                break
            }
        }
        $desc = ($desc -replace '\s*À activer.*$', '').Trim().TrimEnd('.')
        $desc = ($desc -replace '\|', '\|')
        if ($desc.Length -gt 140) {
            $desc = $desc.Substring(0, 137).TrimEnd() + '...'
        }
        return $desc
    } catch {
        return ''
    }
}

function Update-SkillsReadmeTable {
    try {
        $readmePath = Join-Path $repoDir 'README.md'
        $skillsDir  = Join-Path $repoDir 'skills'
        if (-not (Test-Path -LiteralPath $readmePath -PathType Leaf)) { return }
        if (-not (Test-Path -LiteralPath $skillsDir -PathType Container)) { return }

        $startMarker = '<!-- SKILLS_TABLE_START -->'
        $endMarker   = '<!-- SKILLS_TABLE_END -->'
        $readme = Read-TextFileUtf8 -Path $readmePath
        $startIdx = $readme.IndexOf($startMarker)
        $endIdx   = $readme.IndexOf($endMarker)
        if ($startIdx -lt 0 -or $endIdx -lt 0 -or $endIdx -le $startIdx) { return }

        $existingDescs = @{}
        $block = $readme.Substring($startIdx + $startMarker.Length, $endIdx - ($startIdx + $startMarker.Length))
        foreach ($line in ($block -split '\r?\n')) {
            if ($line -match '^\|\s*\[([^\]]+)\]\([^\)]+\)\s*\|\s*\d+\s*\|\s*(.*?)\s*\|\s*[^|]*\|\s*$') {
                $existingDescs[$matches[1]] = $matches[2].Trim()
            }
        }

        $nl = if ($readme -match '\r\n') { "`r`n" } else { "`n" }
        $rows = @(
            '| Skill | Fichiers | Description / Portée | Mise à jour |',
            '| --- | :---: | --- | :---: |'
        )

        $skillRows = @()
        $dirs = @(Get-ChildItem -LiteralPath $skillsDir -Directory | Sort-Object Name)
        foreach ($dir in $dirs) {
            $skillMd = Join-Path $dir.FullName 'SKILL.md'
            if (-not (Test-Path -LiteralPath $skillMd -PathType Leaf)) { continue }

            $name = $dir.Name
            $files = @(Get-ChildItem -LiteralPath $dir.FullName -Recurse -File)
            $count = $files.Count

            $desc = if ($existingDescs.ContainsKey($name) -and -not [string]::IsNullOrWhiteSpace($existingDescs[$name])) {
                $existingDescs[$name]
            } else {
                Get-SkillFrontmatterDescription -SkillMdPath $skillMd
            }

            $dirty = Invoke-Git @('status', '--porcelain', '--', "skills/$name")
            $dateStr = ''
            if (-not [string]::IsNullOrWhiteSpace($dirty.Output)) {
                $latest = ($files | Sort-Object LastWriteTime -Descending | Select-Object -First 1).LastWriteTime
                $dateStr = $latest.ToString('dd/MM/yyyy HH:mm')
            } else {
                $gitDate = Invoke-Git @('log', '-1', '--format=%ad', '--date=format:%d/%m/%Y %H:%M', '--', "skills/$name")
                if ($gitDate.ExitCode -eq 0 -and -not [string]::IsNullOrWhiteSpace($gitDate.Output)) {
                    $dateStr = $gitDate.Output
                } else {
                    $latest = ($files | Sort-Object LastWriteTime -Descending | Select-Object -First 1).LastWriteTime
                    $dateStr = $latest.ToString('dd/MM/yyyy HH:mm')
                }
            }

            $skillRows += "| [$name](skills/$name/SKILL.md) | $count | $desc | $dateStr |"
        }

        if ($skillRows.Count -eq 0) {
            $rows += '| *(Aucun skill synchronisé pour le moment)* | 0 | Créez un skill dans `skills/<nom>/SKILL.md` | — |'
        } else {
            $rows += $skillRows
        }

        $newBlock = $startMarker + $nl + ($rows -join $nl) + $nl + $endMarker
        $newReadme = $readme.Substring(0, $startIdx) + $newBlock + $readme.Substring($endIdx + $endMarker.Length)
        if ($newReadme -ne $readme) {
            Write-TextFileUtf8 -Path $readmePath -Content $newReadme
        }
    } catch {
        Write-SyncLog "README table update error: $($_.Exception.Message)"
    }
}

function Commit-And-Push {
    $status = Invoke-Git @('status', '--porcelain')
    $hasChanges = -not [string]::IsNullOrWhiteSpace($status.Output)
    $ahead = Get-AheadCount

    if (-not $hasChanges -and $ahead -eq 0) {
        return
    }

    if ($hasChanges -and ($status.Output -match '(?m)^.{2}\s+"?skills/')) {
        Update-SkillsReadmeTable
    }

    if ($hasChanges) {
        $null = Invoke-Git @('add', '-A')

        $authorName = (Invoke-Git @('config', 'user.name')).Output
        $authorEmail = (Invoke-Git @('config', 'user.email')).Output
        $commitArgs = @()
        $usedFallback = $false
        if ([string]::IsNullOrWhiteSpace($authorName)) {
            $fallbackUser = if ($env:USERNAME) { $env:USERNAME } else { 'ag-skills-user' }
            $commitArgs += @('-c', "user.name=$fallbackUser")
            $usedFallback = $true
        }
        if ([string]::IsNullOrWhiteSpace($authorEmail)) {
            $fallbackMail = if ($env:USERNAME) { "$env:USERNAME@users.noreply.github.com" } else { 'ag-skills@users.noreply.github.com' }
            $commitArgs += @('-c', "user.email=$fallbackMail")
            $usedFallback = $true
        }
        if ($usedFallback) {
            Write-SyncLog "Tip: configure git config --global user.name and user.email for clean commit attribution."
        }
        $ts = Get-Date -Format 'yyyy-MM-dd HH:mm'
        $hostLabel = if ($env:COMPUTERNAME) { $env:COMPUTERNAME } else { 'Windows' }
        $commitArgs += @('commit', '-m', "chore(skills): sync depuis $hostLabel ($ts)")

        $commit = Invoke-Git $commitArgs
        if ($commit.ExitCode -ne 0 -and $commit.Output -notmatch 'nothing to commit') {
            Write-SyncLog "Commit failed: $($commit.Output)"
        }
    }

    $branch = Get-CurrentBranch
    $pull = Invoke-Git @('pull', '--rebase', '--autostash', 'origin', $branch)
    if ($pull.ExitCode -ne 0) {
        Abort-RebaseIfNeeded
        Write-SyncLog "Pre-push pull failed: $($pull.Output)"
    } else {
        $push = Invoke-Git @('push')
        if ($push.ExitCode -ne 0) {
            Write-SyncLog "Push failed: $($push.Output)"
        }
    }
}

function Test-WshEnabled {
    foreach ($hive in @('HKLM:\Software\Microsoft\Windows Script Host\Settings', 'HKCU:\Software\Microsoft\Windows Script Host\Settings')) {
        try {
            if (Test-Path -LiteralPath $hive) {
                $val = (Get-ItemProperty -LiteralPath $hive -Name 'Enabled' -ErrorAction SilentlyContinue).Enabled
                if ($null -ne $val -and [int]$val -eq 0) {
                    return $false
                }
            }
        } catch {
            # Ignore registry read restrictions
        }
    }
    return $true
}

function Ensure-QuotaTrayRunning {
    try {
        # Explicit opt-out via env var or marker file (useful on strict corporate PCs)
        if ($env:AG_SKILLS_NO_TRAY -eq '1') { return }
        if (Test-Path -LiteralPath (Join-Path $PSScriptRoot '.no-tray') -PathType Leaf) { return }

        # Under PowerShell Constrained Language Mode (AppLocker/WDAC), WinForms/Mutex types are blocked
        if (-not $script:isFullLanguage) {
            Write-SyncLog "Quota tray skipped: PowerShell Constrained Language Mode active (core Git sync unaffected)."
            return
        }

        $trayScript = Join-Path $PSScriptRoot 'quota-tray.ps1'
        if (-not (Test-Path -LiteralPath $trayScript -PathType Leaf)) { return }
        $agyBin = Join-Path $env:LOCALAPPDATA 'agy\bin\agy.exe'
        if (-not (Test-Path -LiteralPath $agyBin -PathType Leaf) -and -not (Get-Command 'agy' -ErrorAction SilentlyContinue)) { return }

        $existing = $null
        if ([System.Threading.Mutex]::TryOpenExisting('Local\AntigravityQuotaTray_v1', [ref]$existing)) {
            $existing.Dispose()
            return
        }

        $vbsLauncher = Join-Path $PSScriptRoot 'launch-tray.vbs'
        $useVbs = (Test-Path -LiteralPath $vbsLauncher -PathType Leaf) -and (Test-WshEnabled)
        if ($useVbs) {
            $launchExe  = Join-Path $env:SystemRoot 'System32\wscript.exe'
            $launchArgs = "//B //Nologo `"$vbsLauncher`""
            $taskExe    = 'wscript.exe'
        } else {
            $launchExe  = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
            $launchArgs = "-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$trayScript`""
            $taskExe    = 'powershell.exe'
        }

        # Startup shortcut (no admin rights; best-effort for locked-down corporate PCs)
        try {
            $startupDir = [Environment]::GetFolderPath('Startup')
            if ($startupDir -and (Test-Path -LiteralPath $startupDir -PathType Container)) {
                $lnkPath = Join-Path $startupDir 'AntigravityQuotaTray.lnk'
                $needsShortcut = $true
                $wsh = New-Object -ComObject WScript.Shell
                if (Test-Path -LiteralPath $lnkPath -PathType Leaf) {
                    $existingLnk = $wsh.CreateShortcut($lnkPath)
                    if ($existingLnk.TargetPath -eq $launchExe -and $existingLnk.Arguments -eq $launchArgs) {
                        $needsShortcut = $false
                    }
                }
                if ($needsShortcut) {
                    $sc = $wsh.CreateShortcut($lnkPath)
                    $sc.TargetPath = $launchExe
                    $sc.Arguments = $launchArgs
                    $sc.WorkingDirectory = $PSScriptRoot
                    $sc.WindowStyle = 7
                    $sc.Description = 'Antigravity Quota Tray (veille automatique)'
                    $sc.Save()
                }
            }
        } catch {
            Write-SyncLog "Startup shortcut skipped: $($_.Exception.Message)"
        }

        # 3-tier detached launch fallback chain (survives hook teardown & corporate GPOs)
        # Tier 1: User-level Scheduled Task (no admin rights)
        $launched = $false
        try {
            $taskName = 'AntigravityQuotaTray'
            $task = Get-ScheduledTask -TaskName $taskName -ErrorAction Stop
            if (-not $task -or $task.Actions[0].Execute -ne $taskExe -or $task.Actions[0].Arguments -ne $launchArgs) {
                $action = New-ScheduledTaskAction -Execute $taskExe -Argument $launchArgs
                $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Hours 0)
                Register-ScheduledTask -TaskName $taskName -Action $action -Settings $settings -Force -ErrorAction Stop | Out-Null
            }
            Start-ScheduledTask -TaskName $taskName -ErrorAction Stop
            $launched = $true
        } catch {
            try {
                $taskName = 'AntigravityQuotaTray'
                $action = New-ScheduledTaskAction -Execute $taskExe -Argument $launchArgs
                $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Hours 0)
                Register-ScheduledTask -TaskName $taskName -Action $action -Settings $settings -Force -ErrorAction Stop | Out-Null
                Start-ScheduledTask -TaskName $taskName -ErrorAction Stop
                $launched = $true
            } catch {
                Write-SyncLog "Tray launch Tier 1 (ScheduledTask) unavailable: $($_.Exception.Message)"
            }
        }

        # Tier 2: Detached process via CIM Win32_Process.Create
        if (-not $launched) {
            try {
                $cmdLine = "`"$launchExe`" $launchArgs"
                $res = Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{ CommandLine = $cmdLine; CurrentDirectory = $PSScriptRoot } -ErrorAction Stop
                if ($res -and $res.ReturnValue -eq 0) {
                    $launched = $true
                }
            } catch {
                Write-SyncLog "Tray launch Tier 2 (CIM) unavailable: $($_.Exception.Message)"
            }
        }

        # Tier 3: Direct hidden Start-Process fallback
        if (-not $launched) {
            try {
                Start-Process -FilePath $launchExe -ArgumentList $launchArgs -WorkingDirectory $PSScriptRoot -WindowStyle Hidden -ErrorAction Stop | Out-Null
                $launched = $true
            } catch {
                Write-SyncLog "Tray launch Tier 3 (Start-Process) failed: $($_.Exception.Message)"
            }
        }
    } catch {
        Write-SyncLog "Quota tray launch error: $($_.Exception.Message)"
    }
}

function Notify-QuotaTrayRefresh {
    try {
        $signalFile = Join-Path $env:TEMP 'ag-quota-refresh.signal'
        Set-Content -LiteralPath $signalFile -Value (Get-Date -Format 'o') -Encoding ASCII -ErrorAction SilentlyContinue
    } catch {
        # Ignore signal error
    }
}

$syncLock = $null
try {
    $syncLock = Enter-SyncLock
    if (-not $syncLock.Acquired) {
        Write-SyncLog "Sync skipped: another sync instance is still running."
    } elseif ($Mode -eq 'pull') {
        Ensure-QuotaTrayRunning

        $branch = Get-CurrentBranch
        $pull = Invoke-Git @('pull', '--rebase', '--autostash', 'origin', $branch)
        if ($pull.ExitCode -ne 0) {
            Abort-RebaseIfNeeded
            Write-SyncLog "Pull failed (exit $($pull.ExitCode)): $($pull.Output)"
        }

        $migrated = Migrate-LegacySkills
        if ($migrated -or (Get-AheadCount) -gt 0) {
            Commit-And-Push
        }
    }
    elseif ($Mode -eq 'push') {
        Ensure-QuotaTrayRunning
        Notify-QuotaTrayRefresh
        $null = Migrate-LegacySkills
        Commit-And-Push
    }
} catch {
    Write-SyncLog "Unhandled error: $($_.Exception.Message)"
} finally {
    Exit-SyncLock -LockObj $syncLock
    # Strict protojson output expected by Antigravity hooks
    Write-Output '{}'
}

exit 0
