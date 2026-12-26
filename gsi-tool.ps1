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
switch ($b) { '1' { Invoke-UserTool 'backup.ps1' } '2' { Invoke-UserTool 'recover.ps1' } '3' { Backup-DataStream } '4' { Backup-CriticalPartitions } }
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
}
}
'4' {
while ($true) {
$s = Show-ServiceMenu; if ($s -eq '0') { break }
switch ($s) { '1' { Install-GkiKernels } '2' { Restore-EmergencySlots } '3' { Sideload-RecoveryZip } }
Pause
}
}
default { Pause }
}
}
