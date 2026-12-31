# ==============================================================================
# GSI FLASH & SERVICE TOOL (PowerShell edition)
# Flash GSI, manage A/B slots, back up /data, service partitions.
#
# Repository: https://codeberg.org/godflesh-77/gsi-tool
# Mirror:     https://github.com/godflesh-77/gsi-tool (read-only)
# License:    MIT
# ==============================================================================

[CmdletBinding()]
param(
    [ValidateSet('en','ru')][string]$Lang,
    [switch]$Version,
    [switch]$Help,
    [switch]$StrictVersions,
    [switch]$ForceUnlock,
    [switch]$Admin,
    [string]$Serial
)

$null = [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = 'Continue'

# --- UAC self-restart ------------------------------------------------------
# If -Admin was requested but we're not elevated, re-launch elevated with
# the same arguments. The original process exits immediately; work is done
# by the elevated instance. Runs before any UI/log setup.
if ($Admin -and -not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    $elevateExe = 'powershell.exe'
    if ($PSVersionTable.PSEdition -eq 'Core' -and $PSVersionTable.PSVersion.Major -ge 7) { $elevateExe = 'pwsh.exe' }
    $qPath = '"' + ($PSCommandPath -replace '"', '\"') + '"'
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $qPath, '-Admin')
    if ($Lang)           { $argList += @('-Lang', $Lang) }
    if ($Serial)         { $argList += @('-Serial', ('"' + ($Serial -replace '"', '\"') + '"')) }
    if ($StrictVersions) { $argList += '-StrictVersions' }
    try {
        Start-Process -FilePath $elevateExe -ArgumentList $argList -Verb RunAs
    } catch {
        Write-Host "UAC elevation failed: $_" -ForegroundColor Red
        exit 1
    }
    exit 0
}
# ---------------------------------------------------------------------------

# ==============================================================================
# Configuration & Defaults
# ==============================================================================
$Script:TOOL_VERSION = '1.2.1'

$buildHash = $null
if (Get-Command git -ErrorAction SilentlyContinue) {
    Push-Location $PSScriptRoot
    try { $buildHash = & git rev-parse --short HEAD 2>$null } catch { }
    Pop-Location
}
if (-not $buildHash) { $buildHash = Get-Date -Format 'yyyyMMdd.HHmm' }
$Script:BUILD        = $buildHash
$Script:FULL_VERSION = "$($Script:TOOL_VERSION)+build.$buildHash"

$Script:WAIT_ADB        = 15
$Script:WAIT_FASTBOOT   = 60
$Script:REBOOT_TIMEOUT  = 30
$Script:FLASH_TIMEOUT   = 3600
$Script:BACKUP_TIMEOUT  = 3600
$Script:MARGIN_MB       = 256
$Script:IS_AB           = $true
$Script:CURRENT_SLOT    = 'a'
$Script:SEVENZIP        = $null
$Script:LOG             = $null

# ==============================================================================
# Load Modules & Initialize Log/Language
# ==============================================================================
$Script:ROOT_DIR = $PSScriptRoot
$Script:STRICT_VERSIONS = [bool]$StrictVersions
$Script:FORCE_UNLOCK = [bool]$ForceUnlock
foreach ($mod in @("i18n.libps", "core.libps", "images.libps", "flash.libps", "backup.libps", "recover.libps")) {
    $modPath = Join-Path $PSScriptRoot "lib/$mod"
    if (-not (Test-Path $modPath)) { Write-Host "FATAL: Missing module $modPath" -ForegroundColor Red; exit 1 }
    . ([scriptblock]::Create([System.IO.File]::ReadAllText($modPath)))
}

$Script:LANG = Resolve-Language
if ($Version) { Write-Host "gsi-tool $($Script:FULL_VERSION) (PowerShell)"; exit 0 }
if ($Help) { Write-Host ((T 'HelpText') -f $Script:FULL_VERSION, $Script:BUILD); exit 0 }


# ==============================================================================
# Device Diagnostics
# ==============================================================================
function Show-DeviceInfo {
    Clear-Host; Say "==== $(T 'MenuCheckDev') ====" 'Cyan'
    $dArgs = @(); if ($Script:Serial) { $dArgs += @('-s', $Script:Serial) }
    Say '-- ADB --' 'Cyan'
    if ($Script:ADB_PATH) {
        # Parse real state lines (skip the "List of devices attached" header:
        # an unanchored match would treat the word "devices" as a device).
        $adbLines = @(Get-AdbDevices)
        $adbOut = ($adbLines -join "`n"); Write-Host $adbOut
        $adbDev = $adbLines | Select-Object -Skip 1 | ForEach-Object { $_.Trim() } | Where-Object { $_ -match '\s(device|recovery)$' } | Select-Object -First 1
        if ($adbDev) {
            # $null | closes child stdin so adb shell cannot consume menu input.
            $m  = "$($null | & $Script:ADB_PATH @dArgs shell getprop ro.product.model 2>$null)".Trim()
            $v  = "$($null | & $Script:ADB_PATH @dArgs shell getprop ro.build.version.release 2>$null)".Trim()
            $b  = "$($null | & $Script:ADB_PATH @dArgs shell getprop ro.build.display.id 2>$null)".Trim()
            $fl = "$($null | & $Script:ADB_PATH @dArgs shell getprop ro.boot.flash.locked 2>$null)".Trim()
            $vb = "$($null | & $Script:ADB_PATH @dArgs shell getprop ro.boot.verifiedbootstate 2>$null)".Trim()
            $suRaw = "$($null | & $Script:ADB_PATH @dArgs shell "su -c id 2>/dev/null || id" 2>$null)"
            $su = if ($suRaw.Trim()) { ($suRaw -split "`n")[0].Trim() } else { 'none' }
            Say "  Model   : $(if ($m) { $m } else { 'unknown' })"
            Say "  Android : $(if ($v) { $v } else { 'unknown' }) ($b)"
            Say "  Flash locked: $(if ($fl) { $fl } else { 'n/a' })  Verified boot: $(if ($vb) { $vb } else { 'n/a' })"
            Say "  Shell/SU: $(if ($su) { $su } else { 'none' })"
            Log "Device info (ADB): model=$m android=$v flash.locked=$fl vboot=$vb su=$su"
        } else { Log "Device check (ADB): no devices" }
    } else { Say "  adb: $((T 'ToolMissing'))" 'Red' }
    Write-Host ""; Say '-- Fastboot --' 'Cyan'
    if ($Script:FASTBOOT_PATH) {
        $fbLines = @(Get-FastbootDevices)
        $fbOut = ($fbLines -join "`n"); Write-Host $fbOut
        if ($fbOut -match 'fastbootd?') {
            $p = Get-FastbootVar 'product'; $u = Get-FastbootVar 'unlocked'
            $sc = Get-FastbootVar 'slot-count'; $cs = Get-FastbootVar 'current-slot'; $us = Get-FastbootVar 'is-userspace'
            Say "  Product : $(if ($p) { $p } else { 'unknown' }) | Unlocked: $(if ($u) { $u } else { 'unknown' }) | Slots: $(if ($sc) { $sc } else { '1' }) ($(if ($cs) { $cs } else { 'n/a' })) | Userspace: $(if ($us) { $us } else { 'no' })"
            Log "Device info (FB): product=$p unlocked=$u slots=$sc current=$cs userspace=$us"
        } else { Log "Device check (FB): no devices" }
    } else { Say "  fastboot: $((T 'ToolMissing'))" 'Red' }

    # --- Storage / super layout diagnostics (strictly read-only) ---
    if ($adbDev) {
        Write-Host ""; Say "==== $(T 'DiagTitle') ====" 'Cyan'
        Say (T 'DiagDf') 'Gray'
        $null | & $Script:ADB_PATH @dArgs shell df -h 2>$null | ForEach-Object { Write-Host $_ }
        Say (T 'DiagMapper') 'Gray'
        $map = "$($null | & $Script:ADB_PATH @dArgs shell "ls -1 /dev/block/mapper 2>/dev/null | grep -E 'system|product|vendor|odm'" 2>$null)"
        Write-Host (($map -replace "`r?`n", ' ').Trim())
        if ($su -match 'uid=0') {
            Say (T 'DiagSuper') 'Gray'
            $lpFile = Join-Path (Split-Path $Script:LOG -Parent) ("super_layout_{0}_{1}.txt" -f (Get-Date -Format 'yyyyMMdd_HHmmss'), $PID)
            $lp = "$($null | & $Script:ADB_PATH @dArgs shell lpdump 2>$null)"
            $lp | Set-Content -LiteralPath $lpFile -Encoding UTF8
            Write-Host $lp
            Say ((T 'DiagSavedFmt') -f $lpFile) 'Gray'
        } else {
            Say (T 'DiagNoLpdump') 'Yellow'
        }
    }
    Detect-DeviceProfile | Out-Null
}


# ==============================================================================
# Interactive Menus & Fastbootd Connection
# ==============================================================================
function Show-MainMenu {
    Clear-Host; Say "$(T 'MainMenuTitle') $($Script:FULL_VERSION) (PowerShell)" 'Cyan'; Say "$(T 'LogFile'): $($Script:LOG)" 'Gray'
    Say '========================================================' 'Cyan'
    Say "  1. $(T 'MenuCheckDev')"; Say "  2. $(T 'MenuBackup')"
    Say "  3. $(T 'MenuFlash')"; Say "  4. $(T 'MenuService')"; Say "  0. $(T 'Exit')"
    Say '========================================================' 'Cyan'
    $c = Read-Prompt (T 'Input'); Log "Main menu: choice=[$c]"; return $c
}
function Show-BackupMenu {
    Clear-Host; Say "==== $(T 'MenuBackup') ====" 'Cyan'
    Say "  1. $(T 'UserBackupMenu')"; Say "  2. $(T 'UserRecoverMenu')"
    Say "  3. $(T 'Backing')"; Say "  4. $(T 'PartBackupMenu')"; Say "  0. $(T 'Back')"
    $c = Read-Prompt (T 'Input'); Log "Backup menu: choice=[$c]"; return $c
}
function Show-FlashEntryMenu {
    Clear-Host; Say "==== $(T 'FlashEntryTitle') ====" 'Cyan'
    Say "  1. $(T 'MenuFromAndroid')"; Say "  2. $(T 'MenuFromRecovery')"
    Say "  3. $(T 'MenuFromBoot')"; Say "  4. $(T 'MenuAlreadyFb')"; Say "  0. $(T 'Back')"
    $c = Read-Prompt (T 'Input'); Log "Flash entry menu: choice=[$c]"; return $c
}
function Show-ActionMenu {
    Clear-Host; Say "==== $(T 'MenuFlash') ====" 'Cyan'
    Say "  1. $(T 'ActionUpdate')"; Say "  2. $(T 'ActionReset')"; Say "  3. $(T 'ActionSlot')"
    Say "  4. $(T 'ActionSwitch')"; Say "  5. $(T 'ActionDirty')"; Say "  0. $(T 'Back')"
    Say '========================================================' 'Cyan'
    $c = Read-Prompt (T 'Input'); Log "Action menu: choice=[$c]"; return $c
}
function Show-ServiceMenu {
    Clear-Host; Say "==== $(T 'MenuService') ====" 'Cyan'
    Say "  1. $(T 'FlashingGki')"; Say "  2. $(T 'EmergencyFix')"; Say "  3. $(T 'SideloadMenu')"
    Say "  4. $(T 'MenuRecovery')"; Say "  5. $(T 'MenuLk')"
    Say "  6. $(T 'MenuGsiFix')"; Say "  7. $(T 'MenuGuide')"; Say "  0. $(T 'Back')"
    $c = Read-Prompt (T 'Input'); Log "Service menu: choice=[$c]"; return $c
}
function Connect-Fastbootd {
    while ($true) {
        $f = Show-FlashEntryMenu; if ($f -eq '0') { return $false }
        switch ($f) {
            '1' { if (Wait-Adb) { [void](Invoke-Adb 'reboot' 'fastboot'); if (Wait-Fastboot) { return $true } } }
            '2' { if (Wait-Adb) { [void](Invoke-Adb 'reboot' 'fastboot'); if (Wait-Fastboot) { return $true } } }
            '3' { if (Wait-Fastboot) { [void](Invoke-Fb -Tolerant 'reboot' 'fastboot'); if (Wait-Fastboot) { return $true } } }
            '4' { if (Wait-Fastboot) { return $true } }
        }
        Pause
    }
}

# ==============================================================================
# GSI Flash Orchestrator
# ==============================================================================
function Do-Flash([string]$Mode) {
    Log "=== Do-Flash mode=$Mode ==="
    $img = Select-SystemImage; if (-not $img) { return }
    $img = Resolve-SystemImage $img; if (-not $img) { LogErr "Resolve failed"; return }
    if ($Mode -eq 'dirty') {
        if (-not (Test-BootloaderUnlocked)) { return }
        if (Invoke-FbFlash 'flash' (Get-SysPart $Script:CURRENT_SLOT) $img) { Invoke-PostFlashReboot; Say (T 'FlashOk') 'Green'; Pause; exit 0 }
        return
    }
    $targetSlot = $Script:CURRENT_SLOT
    if ($Mode -eq 'slot') {
        while ($true) {
            $sc = (Read-Prompt (T 'EnterSlot')).ToLower()
            if (-not $sc) { $sc = $Script:CURRENT_SLOT }
            if ($sc -match '^[ab]$') { $targetSlot = $sc; break }
            Say (T 'InvalidChoice') 'Yellow'
        }
    }
    if (-not (Invoke-VerifyImageSha $img)) { return }
    if (-not (Confirm-Vbmeta)) { return }
    if (-not (Invoke-FreeSuperSpace $targetSlot $img)) { return }
    if ($Mode -eq 'reset') { [void](Invoke-Fb '-w') }
    if (-not (Invoke-FbFlash 'flash' (Get-SysPart $targetSlot) $img)) { return }
    if (-not $Script:IS_AB -and $Mode -ne 'reset') { [void](Invoke-Fb 'erase' 'cache') }
    if ($Mode -eq 'slot' -and $Script:IS_AB) {
        if (-not (Invoke-Fb 'set_active' $targetSlot)) { Say (T 'SetActiveFail') 'Red'; Pause; return }
    }
    Invoke-PostFlashReboot; Say (T 'FlashOk') 'Green'; Pause; exit 0
}


# ==============================================================================
# MAIN FLOW
# ==============================================================================
$Script:ADB_PATH      = Get-ExePath 'adb'
$Script:FASTBOOT_PATH = Get-ExePath 'fastboot'
Find-7Zip | Out-Null
$problems = Test-ToolVersions
if ($problems -gt 0) {
if ($Script:STRICT_VERSIONS) { Say (T 'StrictFail') 'Red'; exit 1 }
Say (T 'ToolsWarn') 'Yellow'; if (-not (Confirm)) { exit 1 }
}

while ($true) {
$c = Show-MainMenu
switch ($c) {
'0' { Log 'Exit from main menu'; Pause; exit 0 }
'1' { Show-DeviceInfo; Pause }
'2' {
while ($true) {
$b = Show-BackupMenu; if ($b -eq '0') { break }
switch ($b) { '1' { Invoke-UserBackup } '2' { Invoke-UserRecover } '3' { Backup-DataStream } '4' { Backup-CriticalPartitions } }
Pause
}
}
'3' {
while ($true) {
$a = Show-ActionMenu; if ($a -eq '0') { break }
if ($a -notmatch '^[1-5]$') { continue }
if (-not (Connect-Fastbootd)) { continue }
if (-not (Test-BootloaderUnlocked)) { Pause; continue }
$Script:IS_AB = ((Get-SlotCount) -ne 1)
$Script:CURRENT_SLOT = Get-CurrentSlot
Log "A/B=$($Script:IS_AB) CURRENT_SLOT=$($Script:CURRENT_SLOT)"
Say ((T 'ActiveSlotLine') -f $Script:CURRENT_SLOT, $Script:IS_AB) 'Cyan'
switch ($a) {
'1' { Do-Flash 'update' } '2' { Do-Flash 'reset' } '3' { Do-Flash 'slot' } '5' { Do-Flash 'dirty' }
'4' {
if (-not $Script:IS_AB) { Say (T 'NotAb') 'Yellow'; Pause; continue }
$newSlot = if ($Script:CURRENT_SLOT -eq 'a') { 'b' } else { 'a' }
if (Test-Userspace) { Say (T 'SetActiveWarn') 'Yellow'; if (-not (Confirm (T 'SetActiveTry'))) { continue } }
if (Invoke-Fb 'set_active' $newSlot) { $Script:CURRENT_SLOT = $newSlot; Say ((T 'CurrentSlotMsg') -f $Script:CURRENT_SLOT) 'Green' }
else { Say (T 'SetActiveFail') 'Red' }
Pause
}
}
Pause
}
}

'4' {
while ($true) {
$s = Show-ServiceMenu; if ($s -eq '0') { break }
switch ($s) { '1' { Install-GkiKernels } '2' { Restore-EmergencySlots } '3' { Sideload-RecoveryZip } '4' { Flash-CustomRecovery } '5' { Flash-PatchedLk } '6' { Apply-GsiModemFix } '7' { Show-DeviceGuide } }
Pause
}
}
default { Pause }
}
}
