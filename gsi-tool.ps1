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
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $PSCommandPath, '-Admin')
    if ($Lang)           { $argList += @('-Lang', $Lang) }
    if ($Serial)         { $argList += @('-Serial', $Serial) }
    if ($StrictVersions) { $argList += '-StrictVersions' }
    try {
        Start-Process -FilePath 'powershell.exe' -ArgumentList $argList -Verb RunAs
    } catch {
        Write-Host "UAC elevation failed: $_" -ForegroundColor Red
        exit 1
    }
    exit 0
}
# ---------------------------------------------------------------------------

$Script:TOOL_VERSION = '1.2.0'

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
$Script:ADB_PATH        = $null
$Script:FASTBOOT_PATH   = $null
$Script:ADB_VER         = $null
$Script:FASTBOOT_VER    = $null
$Script:SEVENZIP_VER    = $null
$Script:STRICT_VERSIONS = [bool]$StrictVersions
$Script:VBMETA_PENDING  = $false   # vbmeta approved, waiting to be flashed
$Script:IMG_SHA_DONE    = $false   # image hash verified this session


# ==============================================================================
# Load Modules
# ==============================================================================
foreach ($mod in @("i18n.ps1", "core.ps1", "images.ps1", "flash.ps1")) {
    $modPath = Join-Path $PSScriptRoot "lib\$mod"
    if (-not (Test-Path $modPath)) {
        Write-Host "FATAL: Missing module $modPath" -ForegroundColor Red
        exit 1
    }
    . $modPath
}

function Invoke-UserTool([string]$ScriptName) {
    $toolPath = Join-Path $PSScriptRoot "lib\$ScriptName"
    if (-not (Test-Path $toolPath)) {
        LogErr "Missing script: $toolPath"
        Say "Missing $toolPath" "Red"
        return
    }
    $toolArgs = @("-Lang", $Script:LANG)
    if ($Serial) { $toolArgs += @("-Serial", $Serial) }
    Log "=== START $ScriptName $($toolArgs -join ' ') ==="
    & $toolPath @toolArgs 2>&1 | Tee-Object -FilePath $Script:LOG -Append
    Log "=== END $ScriptName (rc=$LASTEXITCODE) ==="
}
# ==============================================================================
# MENUS
# ==============================================================================
function Show-MainMenu {
    Clear-Host
    Say "$(T 'MainMenuTitle') $($Script:FULL_VERSION) (PowerShell)" 'Cyan'
    Say "$(T 'LogFile'): $($Script:LOG)" 'Gray'
    Say '========================================================' 'Cyan'
    Say "  1. $(T 'MenuCheckDev')"
    Say "  2. $(T 'MenuFromAndroid')"
    Say "  3. $(T 'MenuFromRecovery')"
    Say "  4. $(T 'MenuFromBoot')"
    Say "  5. $(T 'MenuAlreadyFb')"
    Say "  6. $(T 'ServiceMenu')"
    Say "  0. $(T 'Exit')"
    Say '========================================================' 'Cyan'
    $choice = Read-Host -Prompt (T 'Input')
    Log "Main menu: choice=$choice"
    return $choice
}

function Show-ActionMenu {
    Clear-Host
    Say ((T 'ActiveSlotLine') -f $Script:CURRENT_SLOT, $Script:IS_AB) 'Cyan'
    Say '========================================================' 'Cyan'
    Say "  1. $(T 'ActionUpdate')"
    Say "  2. $(T 'ActionReset')"
    Say "  3. $(T 'ActionSlot')"
    Say "  4. $(T 'ActionSwitch')"
    Say "  5. $(T 'ActionDirty')"
    Say "  0. $(T 'Back')"
    Say '========================================================' 'Cyan'
    $choice = Read-Host -Prompt (T 'Input')
    Log "Action menu: choice=$choice"
    return $choice
}

function Show-ServiceMenu {
    Clear-Host
    Say "==== $(T 'ServiceMenu') ====" 'Cyan'
    Say "  1. $(T 'Backing')"
    Say "  2. $(T 'FlashingGki')"
    Say "  3. $(T 'EmergencyFix')"
    Say "  4. $(T 'PartBackupMenu')"
    Say "  5. $(T 'SideloadMenu')"
    Say "  6. $(T 'UserBackupMenu')"
    Say "  7. $(T 'UserRecoverMenu')"
    Say "  0. $(T 'Back')"
    $choice = Read-Host -Prompt (T 'Input')
    Log "Service menu: choice=$choice"
    return $choice
}

# ==============================================================================
# Do-Flash
# ==============================================================================
function Do-Flash {
    param([string]$Mode)
    Log "=== Do-Flash mode=$Mode ==="
    $img = Select-SystemImage
    if (-not $img) { return }
    $resolved = Resolve-SystemImage $img
    if (-not $resolved) { LogErr "Resolve-SystemImage failed for $img"; return }
    $img = $resolved

    if ($Mode -eq 'slot') {
        $slot = $null
        while (-not $slot) {
            $r = Read-Host -Prompt (T 'EnterSlot')
            if ($r -match '^[ab]$') { $slot = $r }
            elseif ($r -eq '')      { $slot = $Script:CURRENT_SLOT }
            else                    { Say (T 'InvalidChoice') 'Yellow' }
        }
        Log "Target slot: $slot"
        if (-not (Invoke-VerifyImageSha $img)) { return }
        if (-not (Confirm-Vbmeta)) { return }
        if (-not (Invoke-FreeSuperSpace -Slot $slot -SystemImg $img)) { return }
        if (-not (Invoke-FbFlash 'flash' (Get-SysPart $slot) $img)) { return }
        if (-not $Script:IS_AB) { [void](Invoke-Fb 'erase' 'cache') }
        if ($Script:IS_AB) {
            if (-not (Invoke-Fb 'set_active' $slot)) {
                LogErr "set_active $slot failed (MTK fastbootd?)"
                Say (T 'SetActiveFail') 'Red'
                Say '  DO NOT reboot into the flashed slot; switch slot from the bootloader.' 'Yellow'
                Pause
                return
            }
        }
        [void](Invoke-Fb 'reboot')
        Log "Flash OK (slot mode). Exiting."
        Say (T 'FlashOk') 'Green'
        Pause
        exit 0
    }
    if ($Mode -eq 'update') {
        if (-not (Invoke-VerifyImageSha $img)) { return }
        if (-not (Confirm-Vbmeta)) { return }
        if (-not (Invoke-FreeSuperSpace -Slot $Script:CURRENT_SLOT -SystemImg $img)) { return }
        if (-not (Invoke-FbFlash 'flash' (Get-SysPart $Script:CURRENT_SLOT) $img)) { return }
        if (-not $Script:IS_AB) { [void](Invoke-Fb 'erase' 'cache') }
        [void](Invoke-Fb 'reboot')
        Log "Flash OK (update mode). Exiting."
        Say (T 'FlashOk') 'Green'
        Pause
        exit 0
    }
    if ($Mode -eq 'reset') {
        if (-not (Invoke-VerifyImageSha $img)) { return }
        if (-not (Confirm-Vbmeta)) { return }
        if (-not (Invoke-FreeSuperSpace -Slot $Script:CURRENT_SLOT -SystemImg $img)) { return }
        [void](Invoke-Fb '-w')
        if (-not (Invoke-FbFlash 'flash' (Get-SysPart $Script:CURRENT_SLOT) $img)) { return }
        [void](Invoke-Fb 'reboot')
        Log "Flash OK (reset mode). Exiting."
        Say (T 'FlashOk') 'Green'
        Pause
        exit 0
    }
    if ($Mode -eq 'dirty') {
        if (-not (Test-BootloaderUnlocked)) { return }
        if (-not (Invoke-FbFlash 'flash' (Get-SysPart $Script:CURRENT_SLOT) $img)) { return }
        [void](Invoke-Fb 'reboot')
        Log "Flash OK (dirty mode). Exiting."
        Say (T 'FlashOk') 'Green'
        Pause
        exit 0
    }
}

# ==============================================================================
# MAIN FLOW
# ==============================================================================
$Script:ADB_PATH      = Get-ExePath 'adb'
$Script:FASTBOOT_PATH = Get-ExePath 'fastboot'

Find-7Zip | Out-Null
$problems = Test-ToolVersions
if ($problems -gt 0) {
    if ($Script:STRICT_VERSIONS) {
        Say (T 'StrictFail') 'Red'
        LogErr "Strict version check failed ($problems problem(s)); aborting"
        exit 1
    }
    Say (T 'ToolsWarn') 'Yellow'
    if (-not (Confirm)) { exit 1 }
}

while ($true) {
    $Script:Proceed = $false
    while (-not $Script:Proceed) {
        $c = Show-MainMenu
        switch ($c) {
            '0' { Log 'Exit from main menu'; Pause; exit 0 }
            '6' {
                while ($true) {
                    $s = Show-ServiceMenu
                    if ($s -eq '0') { break }
                    switch ($s) {
                        '1' { Backup-DataStream }
                        '2' { Install-GkiKernels }
                        '3' { Restore-EmergencySlots }
                        '4' { Backup-CriticalPartitions }
                        '5' { Sideload-RecoveryZip }
                        '6' { Invoke-UserTool 'backup.ps1' }
                        '7' { Invoke-UserTool 'recover.ps1' }
                        default { Log "Unknown service choice: $s" }
                    }
                }
            }
            '5' { if (Wait-Fastboot) { $Script:Proceed = $true } }
            '4' { if (Wait-Fastboot) { [void](Invoke-Fb -Tolerant 'reboot' 'fastboot'); if (Wait-Fastboot) { $Script:Proceed = $true } } }
            '3' { if (Wait-Adb)   { [void](Invoke-Adb 'reboot' 'fastboot'); if (Wait-Fastboot) { $Script:Proceed = $true } } }
            '2' { if (Wait-Adb)   { [void](Invoke-Adb 'reboot' 'fastboot'); if (Wait-Fastboot) { $Script:Proceed = $true } } }
            '1' {
                Log "Devices: adb / fastboot"
                $dArgs = @()
                if ($Script:Serial) { $dArgs += @('-s', $Script:Serial) }
                Say '-- ADB --' 'Cyan'
                if ($Script:ADB_PATH)      { & $Script:ADB_PATH @dArgs devices }      else { Say "  adb: $((T 'ToolMissing'))" 'Red' }
                Say '-- Fastboot --' 'Cyan'
                if ($Script:FASTBOOT_PATH) { & $Script:FASTBOOT_PATH @dArgs devices } else { Say "  fastboot: $((T 'ToolMissing'))" 'Red' }
            }
            default { }
        }
        if (-not $Script:Proceed) { Pause }
    }

    if (-not (Test-BootloaderUnlocked)) { Pause; continue }
    if ((Get-SlotCount) -eq 1) { $Script:IS_AB = $false } else { $Script:IS_AB = $true }
    $Script:CURRENT_SLOT = Get-CurrentSlot
    Log "A/B=$($Script:IS_AB) CURRENT_SLOT=$($Script:CURRENT_SLOT)"

    $Script:BackToMain = $false
    while (-not $Script:BackToMain) {
        $a = Show-ActionMenu
        switch ($a) {
            '0' { Log 'Back to main menu'; $Script:BackToMain = $true }
            '4' {
                if (-not $Script:IS_AB) { Say (T 'NotAb') 'Yellow'; Pause; continue }
                $newSlot = if ($Script:CURRENT_SLOT -eq 'a') { 'b' } else { 'a' }
                if (Test-Userspace) {
                    LogWarn "set_active in fastbootd: may fail on MTK"
                    Say (T 'SetActiveWarn') 'Yellow'
                    if (-not (Confirm (T 'SetActiveTry'))) { continue }
                }
                if (Invoke-Fb 'set_active' $newSlot) {
                    $Script:CURRENT_SLOT = $newSlot
                    Log "Switched active slot to $($Script:CURRENT_SLOT)"
                    Say ((T 'CurrentSlotMsg') -f $Script:CURRENT_SLOT) 'Green'
                } else {
                    LogErr "set_active $newSlot FAILED"
                    Say (T 'SetActiveFail') 'Red'
                }
                Pause
            }
            '1' { Do-Flash 'update' }
            '2' { Do-Flash 'reset' }
            '3' { Do-Flash 'slot' }
            '5' { Do-Flash 'dirty' }
            default { }
        }
    }
}
