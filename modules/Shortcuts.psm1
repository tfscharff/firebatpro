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

function Update-AllShortcuts {
    param(
        [string[]]$ShortcutLocations,
        [string]$FirefoxExe,
        [string]$FirefoxDir,
        [string]$ProfileName,
        [string]$IconPath
    )

    $updated = 0
    foreach ($path in $ShortcutLocations) {
        if (Set-FirebatShortcut -ShortcutPath $path -FirefoxExe $FirefoxExe -FirefoxDir $FirefoxDir -ProfileName $ProfileName -IconPath $IconPath) {
            $updated++
        }
    }
    return $updated
}

function Reset-AllShortcuts {
    param(
        [string[]]$ShortcutLocations,
        [string]$FirefoxExe,
        [string]$FirefoxDir
    )

    $restored = 0
    foreach ($path in $ShortcutLocations) {
        if (Reset-FirefoxShortcut -ShortcutPath $path -FirefoxExe $FirefoxExe -FirefoxDir $FirefoxDir) {
            $restored++
        }
    }
    return $restored
}

Export-ModuleMember -Function Initialize-Shortcuts, Get-ShortcutIconState, Test-IsFirebatShortcut, Set-FirebatShortcut, Reset-FirefoxShortcut, Update-AllShortcuts, Reset-AllShortcuts
