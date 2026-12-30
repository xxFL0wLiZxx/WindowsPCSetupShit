[CmdletBinding()]
param(
    [switch]$benchmark = $false,
    [switch]$work = $false,
    [switch]$noSoftInstall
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
    # shortcut: passes on switches only, extend it if a parameter with a value is added
    $switches = $PSBoundParameters.GetEnumerator() | Where-Object { $_.Value -is [switch] -and $_.Value } | ForEach-Object { "-$($_.Key)" }
    try {
        Start-Process powershell.exe `
            -Verb RunAs `
            -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" $switches"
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
function writeProp($verb, $name, $value) {
    Write-Host "  $verb " -ForegroundColor DarkGray -NoNewline
    Write-Host $name -ForegroundColor Yellow -NoNewline
    Write-Host ' => ' -ForegroundColor DarkGray -NoNewline
    Write-Host $value -ForegroundColor Green
}
function setProp($path, $name, $value) {
    writeProp 'SETTING:' $name $value
    try { Set-ItemProperty -Path $path -Name $name -Value $value -Force | Out-Null }
    catch { addFailure "Set $path\$name" $_ }
}
# winget refuses to remove per-user programs when run as administrator, so this runs the program's own uninstaller.
# OneDrive's returns an error code even when it worked, so success = the program's registry key is gone.
function uninstallProgram($name) {
    foreach ($root in 'HKEY_CURRENT_USER\Software', 'HKEY_LOCAL_MACHINE\Software', 'HKEY_LOCAL_MACHINE\Software\WOW6432Node') {
        $key = "$root\Microsoft\Windows\CurrentVersion\Uninstall\$name"
        if (!(Test-Path "Registry::$key")) { continue }
        $command = [Microsoft.Win32.Registry]::GetValue($key, 'QuietUninstallString', $null)
        if (!$command) { $command = [Microsoft.Win32.Registry]::GetValue($key, 'UninstallString', $null) }
        if ($command -notmatch '^\s*"?(.+?\.exe)"?\s*(.*)$') { throw "no usable uninstall command in $key" }
        [Diagnostics.Process]::Start($Matches[1], $Matches[2]).WaitForExit(120000) | Out-Null
        # Some uninstallers finish in a second process
        for ($s = 0; $s -lt 30 -and (Test-Path "Registry::$key"); $s++) { Start-Sleep 1 }
        if (Test-Path "Registry::$key") { throw "still installed after running: $command" }
    }
}
step 'Loading Appx module' { Import-Module Appx }
$CONFIG = $null
step 'Loading config.psd1' { $script:CONFIG = Import-PowerShellDataFile -Path $PSScriptRoot\config.psd1 }

# INSTALL BASE SOFTWARE
# 0x8A150012 = source already removed
step 'Removing msstore source from winget' { winget source remove msstore } 0x8A150012
if (!$noSoftInstall) {
    $SOFT = @()
    step 'Preparing software list' {
        $script:SOFT = @(if ($benchmark) { $CONFIG.SOFT_BENCHMARK_ONLY } else { $CONFIG.SOFT })
        if ($work) { $script:SOFT += $CONFIG.WORK_SOFT }
    }
    foreach ($i in $SOFT) {
        # 0x8A15002B, 0x8A150061 = already installed, nothing newer
        step "Installing $i" { winget install $i --accept-source-agreements --accept-package-agreements } 0x8A15002B, 0x8A150061
    }
}

# SET PASSWD AGE UNLIMITED
step 'Setting password age to unlimited...' { net accounts /maxpwage:unlimited }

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
# Everything (voidtools) replaces Windows Search, so without the software install it stays as it is
if ($benchmark -or !$noSoftInstall) {
    # Disabled before stopping, so that nothing can start it again in between
    step 'Disabling Windows Search indexing (1/2)' { Set-Service WSearch -StartupType Disabled }
    # -Force also stops services that depend on it, like Windows Media Player sharing
    step 'Disabling Windows Search indexing (2/2)' { Stop-Service WSearch -Force }
}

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
step 'Disabling taskbar widgets' { reg.exe add "HKLM\SOFTWARE\Policies\Microsoft\Dsh" /v AllowNewsAndInterests /t REG_DWORD /d 0 /f }


# REMOVE TRASH
$TRASH_PROGRAMS = @()
step 'Preparing list of programs to uninstall' { $script:TRASH_PROGRAMS = $CONFIG.TRASH_PROGRAMS }
foreach ($i in $TRASH_PROGRAMS) { step "Uninstalling $i" { uninstallProgram $i } }
# The default profile runs OneDriveSetup at the first sign-in of every new user
step 'Stopping OneDrive setup for new users (1/3)' { reg.exe load HKLM\PC_PREP_DEFAULT "$env:SystemDrive\Users\Default\NTUSER.DAT" }
# 1 = value already removed
step 'Stopping OneDrive setup for new users (2/3)' { reg.exe delete HKLM\PC_PREP_DEFAULT\Software\Microsoft\Windows\CurrentVersion\Run /v OneDriveSetup /f } 1
step 'Stopping OneDrive setup for new users (3/3)' { reg.exe unload HKLM\PC_PREP_DEFAULT }

# (?!) matches nothing; an empty pattern would match, and remove, every app
$TRASH = '(?!)'
step 'Preparing list of apps to remove' {
    $list = @(if ($benchmark) { $CONFIG.BENCHMARK_TRASH }) + $CONFIG.TRASH -join '|'
    if (!$list) { throw 'the list of apps to remove is empty' }
    $script:TRASH = $list
}
# Provisioned = installed by Windows for every new user
$PROVISIONED = @()
step 'Looking for provisioned apps to remove' { $script:PROVISIONED = @(Get-AppxProvisionedPackage -Online | Where-Object DisplayName -Match $TRASH) }
foreach ($app in $PROVISIONED) {
    step "Deprovisioning $($app.PackageName)" { Remove-AppxProvisionedPackage -Online -AllUsers -PackageName $app.PackageName -ErrorAction Stop | Out-Null }
}
# -AllUsers needs the bundle, not the package inside it; Main then catches apps without a bundle
foreach ($kind in 'Bundle', 'Main') {
    $APPS = @()
    step "Looking for installed apps to remove ($kind)" { $script:APPS = @(Get-AppxPackage -AllUsers -PackageTypeFilter $kind | Where-Object Name -Match $TRASH) }
    foreach ($app in $APPS) {
        if ($app.NonRemovable) {
            Write-Host "Skipping $($app.Name), Windows does not allow removing it" -ForegroundColor DarkGray
            continue
        }
        step "Removing $($app.PackageFullName)" { Remove-AppxPackage -AllUsers -Package $app.PackageFullName -ErrorAction Stop }
    }
}
# Stops Windows from silently installing suggested apps again, and turns off tips and suggestions
$ContentKey = "Registry::HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager"
foreach ($name in 'SilentInstalledAppsEnabled', 'PreInstalledAppsEnabled', 'OemPreInstalledAppsEnabled', 'SubscribedContent-338389Enabled', 'SoftLandingEnabled') { setProp $ContentKey $name 0 }
# reg.exe because the key does not exist on a fresh Windows and setProp does not create keys
step 'Disabling "finish setting up this device" suggestions' { reg.exe add "HKCU\Software\Microsoft\Windows\CurrentVersion\UserProfileEngagement" /v ScoobeSystemSettingEnabled /t REG_DWORD /d 0 /f }
# Start pins like LinkedIn are links to apps that are not installed, so removing apps leaves them.
# policy.txt points Windows to this file; it clears all pins once, at the next sign-in.
step 'Writing empty Start pins layout' { Set-Content "$env:ProgramData\start_pins.json" '{"applyOnce":true,"pinnedList":[]}' -Encoding Ascii }
$LGPO = Join-Path $PSScriptRoot "LGPO.exe"
step 'Applying group policies...' { & $LGPO /t $PSScriptRoot\policy.txt }

if ($FAILED.Count) {
    Write-Host "`nFinished with $($FAILED.Count) error(s):" -ForegroundColor Red
    $FAILED | ForEach-Object { Write-Host " - $_" -ForegroundColor Red }
    Read-Host 'Press ENTER to close' | Out-Null
}
else { Write-Host "Done." -ForegroundColor Green }
