[CmdletBinding()]
param(
    [switch]$benchmark = $false,
    [switch]$work = $false
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$isAdmin = (
    [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator
)

if (-not $isAdmin) {
    Write-Host "Requesting administrator rights, continuing in a new window..." -ForegroundColor Cyan
    try {
        Start-Process powershell.exe `
            -Verb RunAs `
            -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" $(if ($benchmark) { '-benchmark' }) $(if ($work) { '-work' })"
    }
    catch {
        Write-Host "Could not get administrator rights: $_" -ForegroundColor Red
        Read-Host 'Press ENTER to close' | Out-Null
    }
    exit
}
$FAILED = [System.Collections.Generic.List[string]]::new()
function addFailure($what, $reason) {
    $FAILED.Add("${what}: $reason")
    Write-Host "FAILED - ${what}: $reason" -ForegroundColor Red
}
# Runs one step; an exception or a non-zero exit code is recorded and the script goes on.
# Only the last program's exit code is seen, so run one program per step.
function step($what, $action, $okExitCodes = @()) {
    Write-Host "$what..." -ForegroundColor Cyan
    $global:LASTEXITCODE = 0
    try {
        & $action
        if ($LASTEXITCODE -ne 0 -and $LASTEXITCODE -notin $okExitCodes) { throw ('exit code {0} (0x{0:X8})' -f $LASTEXITCODE) }
    }
    catch { addFailure $what $_ }
}
function writeProp($verb, $name, $value, $target) {
    Write-Host "  $verb " -ForegroundColor DarkGray -NoNewline
    if ($target) { Write-Host "$target " -ForegroundColor Magenta -NoNewline }
    Write-Host $name -ForegroundColor Yellow -NoNewline
    Write-Host ' => ' -ForegroundColor DarkGray -NoNewline
    Write-Host $value -ForegroundColor Green
}
function createProp($path, $name, $property, $value, $target) {
    writeProp 'CREATING:' $name $value $target
    try { New-ItemProperty -Path $path -Name $name -PropertyType $property -Value $value -Force | Out-Null }
    catch { addFailure "Set $path\$name" $_ }
}
function setProp($path, $name, $value, $target) {
    writeProp 'SETTING:' $name $value $target
    try { Set-ItemProperty -Path $path -Name $name -Value $value -Force | Out-Null }
    catch { addFailure "Set $path\$name" $_ }
}
function Update-Path {
    $machinePath = [Environment]::GetEnvironmentVariable("Path", "Machine")
    $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
    $env:Path = "$machinePath;$userPath"
}
function VScodeCustomization {
    $DirPath = "Registry::HKEY_CLASSES_ROOT\Directory\shell\VSCode"
    $DirBgPath = "Registry::HKEY_CLASSES_ROOT\Directory\Background\shell\VSCode"
    $codePathFull = (Get-Command "code").Path
    if ($codePathFull.Contains("AppData")) {
        $ReplaceToThisPoint = $codePathFull.indexOf("\Programs")
        $codePathFull = $codePathFull.Replace($codePathFull.Substring(0, $ReplaceToThisPoint), "%LOCALAPPDATA%")
    }
    $VSCodeoffset = $codePathFull.IndexOf("\bin\code.cmd")
    $VSCodeExec = (Join-Path $codePathFull.Substring(0, $VSCodeOffset) "Code.exe")
    New-Item -Path $DirPath -Force | Out-Null
    New-Item -Path "$DirPath\command" -Force | Out-Null
    New-Item -Path $DirBgPath -Force | Out-Null
    New-Item -Path "$DirBgPath\command" -Force | Out-Null

    # VS Code's installer registers a VSCode.<ext> key for every file type it can edit
    $extensions = @(Get-Item "Registry::HKEY_CLASSES_ROOT\VSCode.*" | ForEach-Object { $_.PSChildName.Substring(6) }) + $CONFIG.VSCODE_EXTRA_EXT
    # Unknown = files without a registered type (LICENSE, Dockerfile)
    $fileTypes = @('Unknown', 'SystemFileAssociations\text') + ($extensions | ForEach-Object { "SystemFileAssociations\$_" })
    foreach ($type in $fileTypes) {
        $startPath = "Registry::HKEY_CLASSES_ROOT\$type\shell\VSCode"
        $typeName = Split-Path $type -Leaf
        try { New-Item -Path "$startPath\command" -Force | Out-Null }
        catch { addFailure "Create $startPath" $_; continue }
        setProp $startPath '(default)' 'Open file in VSCode' $typeName
        createProp $startPath 'Icon' ExpandString $VSCodeExec $typeName
        createProp "$startPath\command" '(default)' ExpandString "`"$VSCodeExec`" `"%1`"" $typeName
    }
    setProp $DirPath '(default)' 'Open folder in VSCode' 'Folder'
    createProp $DirPath 'Icon' ExpandString $VSCodeExec 'Folder'
    createProp "$DirPath\command" '(default)' ExpandString "`"$VSCodeExec`" `"%1`"" 'Folder'
    setProp $DirBgPath '(default)' 'Open folder in VSCode' 'Folder background'
    createProp $DirBgPath 'Icon' ExpandString $VSCodeExec 'Folder background'
    createProp "$DirBgPath\command" '(default)' ExpandString "`"$VSCodeExec`" `"%V`"" 'Folder background'
}
step 'Loading Appx module' { Import-Module Appx }
$CONFIG = $null
step 'Loading config.psd1' { $script:CONFIG = Import-PowerShellDataFile -Path $PSScriptRoot\config.psd1 }

# INSTALL BASE SOFTWARE
# 0x8A150012 = source already removed
step 'Removing msstore source from winget' { winget source remove msstore } 0x8A150012
$SOFT = @()
step 'Preparing software list' {
    $script:SOFT = @(if ($benchmark) { $CONFIG.SOFT_BENCHMARK_ONLY } else { $CONFIG.SOFT })
    if ($work) { $script:SOFT += $CONFIG.WORK_SOFT }
}
foreach ($i in $SOFT) {
    # 0x8A15002B, 0x8A150061 = already installed, nothing newer
    step "Installing $i" { winget install $i --accept-source-agreements --accept-package-agreements } 0x8A15002B, 0x8A150061
}

step 'Refreshing PATH...' { Update-Path }
# SET PASSWD AGE UNLIMITED
step 'Setting password age to unlimited...' { net accounts /maxpwage:unlimited }

#  VSCODE SHIT - ADD Open in VSCode to context menu
if (!$benchmark) { step "Adding 'Open in VSCode' to context menu..." { VScodeCustomization } }
# EXPLORER CUSTOMIZATION
Write-Host "Customizing Explorer, taskbar and search..." -ForegroundColor Cyan
$ExplorerKey = "Registry::HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced"
setProp $ExplorerKey 'TaskbarAl' 0
setProp $ExplorerKey 'HideFileExt' 0
setProp $ExplorerKey 'Hidden' 1
setProp $ExplorerKey 'ShowTaskViewButton' 0
setProp $ExplorerKey 'Start_IrisRecommendations' 0
setProp "Registry::HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\DesktopSpotlight\Settings" 'EnabledState' 0
setProp "Registry::HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Search" 'SearchboxTaskbarMode' 0

if ($benchmark) {
    Write-Host "Disabling Explorer visual effects (benchmark)..." -ForegroundColor Cyan
    setProp $ExplorerKey 'ListviewAlphaSelect' 0
    setProp $ExplorerKey 'ListviewShadow' 0
    setProp $ExplorerKey 'Start_TrackDocs' 0
    setProp $ExplorerKey 'TaskbarAnimations' 0
    setProp $ExplorerKey 'IconsOnly' 1
}

# RESTORE OLD CONTEXT MENU
step 'Restoring old context menu (1/2)' { reg.exe add "HKCU\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32" /f /ve }
step 'Restoring old context menu (2/2)' { reg.exe add "HKCU\Software\Classes\CLSID\{51668040-5e31-4023-bbe3-149163bd80f1}\InprocServer32" /ve /f }
# REMOVE TASKBAR WIDGETS
step 'Disabling taskbar widgets' { reg.exe add "HKLM\SOFTWARE\Policies\Microsoft\Windows\Windows Feeds" /v EnableFeeds /t REG_DWORD /d 0 /f }


# REMOVE TRASH
$APPS = @()
step 'Looking for preinstalled apps to remove' {
    $TRASH = if ($benchmark) { ($CONFIG.BENCHMARK_TRASH + $CONFIG.TRASH) -join "|" } else { $CONFIG.TRASH -join "|" }
    # An empty pattern would match, and remove, every app
    if (!$TRASH) { throw 'the list of apps to remove is empty' }
    $script:APPS = @(Get-AppxPackage -AllUsers | Where-Object Name -Match $TRASH)
}
foreach ($app in $APPS) {
    if ($app.NonRemovable) {
        Write-Host "Skipping $($app.Name), Windows does not allow removing it" -ForegroundColor DarkGray
        continue
    }
    step "Removing $($app.PackageFullName)" { Remove-AppxPackage -AllUsers -Package $app.PackageFullName -ErrorAction Stop }
}
$LGPO = Join-Path $PSScriptRoot "LGPO.exe"
step 'Applying group policies...' { & $LGPO /t $PSScriptRoot\policy.txt }

if ($FAILED.Count) {
    Write-Host "`nFinished with $($FAILED.Count) error(s):" -ForegroundColor Red
    $FAILED | ForEach-Object { Write-Host " - $_" -ForegroundColor Red }
    Read-Host 'Press ENTER to close' | Out-Null
}
else { Write-Host "Done." -ForegroundColor Green }
