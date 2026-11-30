# Shortcuts.psm1 - Firefox shortcut manipulation

$script:Shell = $null

function Initialize-Shortcuts {
    $script:Shell = New-Object -ComObject WScript.Shell
}

function Get-ShellObject {
    if (-not $script:Shell) {
        Initialize-Shortcuts
    }
    return $script:Shell
}

function Get-IconFilePath {
    # Path part of an IconLocation such as "C:\x\firebatpro.ico,0" (drops the ",index" and quotes).
    param([string]$IconLocation)

    if (-not $IconLocation) { return "" }
    return ($IconLocation -replace ',\s*-?\d+\s*$', '').Trim().Trim('"')
}

function Get-ShortcutIconState {
    # Missing: no such shortcut. Current: icon is $IconPath. Stale: a firebatpro icon at another
    # path (for example the folder before it moved). Default: anything else.
    param(
        [string]$ShortcutPath,
        [string]$IconPath
    )

    if (-not (Test-Path $ShortcutPath)) {
        return "Missing"
    }

    $shell = Get-ShellObject
    $lnk = $shell.CreateShortcut($ShortcutPath)
    $current = Get-IconFilePath $lnk.IconLocation

    if ($IconPath -and $current -ieq (Get-IconFilePath $IconPath)) {
        return "Current"
    }
    if ($current -like "*firebatpro*") {
        return "Stale"
    }
    return "Default"
}

function Test-IsFirebatShortcut {
    # Without -IconPath: true for a shortcut carrying any firebatpro icon (used to find what to restore).
    # With -IconPath: true only when the icon is exactly that path, so a stale path counts as not done.
    param(
        [string]$ShortcutPath,
        [string]$IconPath
    )

    $state = Get-ShortcutIconState -ShortcutPath $ShortcutPath -IconPath $IconPath
    if ($IconPath) {
        return $state -eq "Current"
    }
    return $state -eq "Current" -or $state -eq "Stale"
}

function Set-FirebatShortcut {
    param(
        [string]$ShortcutPath,
        [string]$FirefoxExe,
        [string]$FirefoxDir,
        [string]$ProfileName,
        [string]$IconPath
    )

    if (-not (Test-Path $ShortcutPath)) {
        return $false
    }

    # Skip if already configured
    if (Test-IsFirebatShortcut -ShortcutPath $ShortcutPath -IconPath $IconPath) {
        return $false
    }

    $shell = Get-ShellObject
    $lnk = $shell.CreateShortcut($ShortcutPath)
    $lnk.TargetPath = $FirefoxExe
    $lnk.Arguments = "-P `"$ProfileName`""
    $lnk.IconLocation = "$IconPath,0"
    $lnk.WorkingDirectory = $FirefoxDir
    $lnk.Save()

    return $true
}

function Reset-FirefoxShortcut {
    param(
        [string]$ShortcutPath,
        [string]$FirefoxExe,
        [string]$FirefoxDir
    )

    if (-not (Test-Path $ShortcutPath)) {
        return $false
    }

    $shell = Get-ShellObject
    $lnk = $shell.CreateShortcut($ShortcutPath)
    $lnk.TargetPath = $FirefoxExe
    $lnk.Arguments = ""
    $lnk.IconLocation = "$FirefoxExe,0"
    $lnk.WorkingDirectory = $FirefoxDir
    $lnk.Save()

    return $true
}

function Test-IsElevated {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Test-ShortcutNeedsElevation {
    # True when the path is in an all-users location (ProgramData, Public, Program Files, Windows),
    # which only an administrator can write. Decided by path prefix; never opens the file.
    param([string]$ShortcutPath)

    if (-not $ShortcutPath) { return $false }
    foreach ($name in 'ProgramData', 'PUBLIC', 'ProgramFiles', 'ProgramW6432', 'SystemRoot') {
        $root = [Environment]::GetEnvironmentVariable($name)
        if (-not $root) { continue }
        $root = $root.TrimEnd('\') + '\'
        if ($ShortcutPath.StartsWith($root, [System.StringComparison]::OrdinalIgnoreCase)) {
            return $true
        }
    }
    return $false
}

function New-ShortcutFailure {
    param([string]$ShortcutPath, $ErrorRecord)

    $reason = "$($ErrorRecord.Exception.Message)".Trim()
    $needsAdmin = (Test-ShortcutNeedsElevation $ShortcutPath) -or
        ($reason -match 'unable to save|access.*denied|0x80070005|0x80070020')
    return [pscustomobject]@{
        Path = $ShortcutPath
        Reason = $reason
        NeedsAdmin = [bool]$needsAdmin
    }
}

function Update-AllShortcuts {
    # Applies the icon to every shortcut, carrying on past any that cannot be saved.
    # Returns Updated, AlreadyCorrect, Missing (counts) and Failed (objects with Path, Reason, NeedsAdmin).
    param(
        [string[]]$ShortcutLocations,
        [string]$FirefoxExe,
        [string]$FirefoxDir,
        [string]$ProfileName,
        [string]$IconPath
    )

    $updated = 0
    $alreadyCorrect = 0
    $missing = 0
    $failed = @()
    foreach ($path in $ShortcutLocations) {
        try {
            $iconState = Get-ShortcutIconState -ShortcutPath $path -IconPath $IconPath
            if ($iconState -eq "Missing") { $missing++; continue }
            if ($iconState -eq "Current") { $alreadyCorrect++; continue }
            if (Set-FirebatShortcut -ShortcutPath $path -FirefoxExe $FirefoxExe -FirefoxDir $FirefoxDir -ProfileName $ProfileName -IconPath $IconPath) {
                $updated++
            }
        } catch {
            $failed += New-ShortcutFailure -ShortcutPath $path -ErrorRecord $_
        }
    }
    return [pscustomobject]@{
        Updated = $updated
        AlreadyCorrect = $alreadyCorrect
        Missing = $missing
        Failed = @($failed)
    }
}

function Reset-AllShortcuts {
    # Restores every shortcut, carrying on past any that cannot be saved.
    # Returns Restored (count) and Failed (objects with Path, Reason, NeedsAdmin).
    param(
        [string[]]$ShortcutLocations,
        [string]$FirefoxExe,
        [string]$FirefoxDir
    )

    $restored = 0
    $failed = @()
    foreach ($path in $ShortcutLocations) {
        try {
            if (Reset-FirefoxShortcut -ShortcutPath $path -FirefoxExe $FirefoxExe -FirefoxDir $FirefoxDir) {
                $restored++
            }
        } catch {
            $failed += New-ShortcutFailure -ShortcutPath $path -ErrorRecord $_
        }
    }
    return [pscustomobject]@{
        Restored = $restored
        Failed = @($failed)
    }
}

Export-ModuleMember -Function Initialize-Shortcuts, Get-ShortcutIconState, Test-IsFirebatShortcut, Set-FirebatShortcut, Reset-FirefoxShortcut, Update-AllShortcuts, Reset-AllShortcuts, Test-ShortcutNeedsElevation, Test-IsElevated
