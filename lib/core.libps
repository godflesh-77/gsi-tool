function Say([string]$text, [string]$color = 'White') {
    Write-Host $text -ForegroundColor $color
}

function Log([string]$text) {
    $line = "[$(Get-Date -Format 'HH:mm:ss')] [INFO]  $text"
    Write-Host $line -ForegroundColor DarkGray
    if ($Script:LOG) { Add-Content -LiteralPath $Script:LOG -Value $line -Encoding UTF8 }
}
function LogWarn([string]$text) {
    $line = "[$(Get-Date -Format 'HH:mm:ss')] [WARN]  $text"
    Write-Host $line -ForegroundColor Yellow
    if ($Script:LOG) { Add-Content -LiteralPath $Script:LOG -Value $line -Encoding UTF8 }
}
function LogErr([string]$text) {
    $line = "[$(Get-Date -Format 'HH:mm:ss')] [ERROR] $text"
    Write-Host $line -ForegroundColor Red
    if ($Script:LOG) { Add-Content -LiteralPath $Script:LOG -Value $line -Encoding UTF8 }
}
function LogRaw([string]$text) {
    if ($Script:LOG -and $text) { Add-Content -LiteralPath $Script:LOG -Value $text -Encoding UTF8 }
}

function Pause() {
    Write-Host ''
    Write-Host -NoNewline (T 'PressKey')
    try {
        [void][Console]::ReadKey($true)
    } catch {
        Read-Host | Out-Null
    }
    Write-Host ''
}

function Confirm([string]$prompt = $null) {
    if (-not $prompt) { $prompt = T 'EnterConfirm' }
    $r = Read-Host -Prompt $prompt
    $result = ($r -match '^[Yy]')
    Log "Confirm '$prompt' -> $result"
    return $result
}

# ==============================================================================
# CLI flags
# ==============================================================================
if ($Version) { Write-Output $Script:TOOL_VERSION; exit 0 }
if ($Help) {
    Write-Output "GSI Flash Tool $($Script:TOOL_VERSION)"
    Write-Output "Build: $($Script:BUILD)"
    Write-Output "Usage: gsi-tool.ps1 [-Lang en|ru] [-Serial <serial>] [-StrictVersions] [-Admin] [-Version] [-Help]"
    exit 0
}

# ==============================================================================
# Environment checks
# ==============================================================================
if (-not [Environment]::Is64BitOperatingSystem) {
    Write-Host 'Windows 10/11 x64 required.' -ForegroundColor Red
    exit 1
}
if (-not [Environment]::Is64BitProcess) {
    Write-Host 'PowerShell is running in 32-bit mode. Restart from 64-bit cmd/powershell.' -ForegroundColor Red
    exit 1
}

# ==============================================================================
# Log init
# ==============================================================================
$logDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'logs'
if (-not (Test-Path -LiteralPath $logDir)) { New-Item -ItemType Directory -Path $logDir | Out-Null }
$ts = Get-Date -Format 'yyyyMMdd_HHmmss'
$Script:LOG = Join-Path $logDir "gsi-tool_${Script:TOOL_VERSION}_$ts.log"
Add-Content -LiteralPath $Script:LOG -Value "=== SESSION START $(Get-Date) ===" -Encoding UTF8
Add-Content -LiteralPath $Script:LOG -Value "Version: $($Script:TOOL_VERSION)" -Encoding UTF8
Add-Content -LiteralPath $Script:LOG -Value "Build:   $($Script:BUILD)" -Encoding UTF8
Add-Content -LiteralPath $Script:LOG -Value "Lang: $($Script:Lang) (PSUICulture=$PSUICulture, CurrentUI=$([System.Globalization.CultureInfo]::CurrentUICulture.Name), Installed=$([System.Globalization.CultureInfo]::InstalledUICulture.Name))" -Encoding UTF8
Add-Content -LiteralPath $Script:LOG -Value "StrictVersions: $($Script:STRICT_VERSIONS)" -Encoding UTF8
Add-Content -LiteralPath $Script:LOG -Value "Serial: $(if ($Script:Serial) { $Script:Serial } else { '(auto)' })" -Encoding UTF8
Add-Content -LiteralPath $Script:LOG -Value "PSScriptRoot: $PSScriptRoot" -Encoding UTF8

# ==============================================================================
# Tool detection + version check
# ==============================================================================
function Get-ExePath([string]$name) {
    $cmd = Get-Command $name -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    $local = Join-Path $PSScriptRoot "$name.exe"
    if (Test-Path -LiteralPath $local) { return $local }
    return $null
}

function Find-7Zip {
    $Script:SEVENZIP = $null
    $candidates = @(
        (Join-Path (Split-Path -Parent $PSScriptRoot) '7z.exe'),
        $(if ($env:ProgramFiles) { Join-Path $env:ProgramFiles '7-Zip\7z.exe' }),
        $(if (${env:ProgramFiles(x86)}) { Join-Path ${env:ProgramFiles(x86)} '7-Zip\7z.exe' })
    )
    foreach ($p in $candidates) {
        if (-not $p) { continue }
        if (Test-Path -LiteralPath $p) {
            $dll = Join-Path (Split-Path $p -Parent) '7z.dll'
            if (Test-Path -LiteralPath $dll) { $Script:SEVENZIP = $p; return $true }
        }
    }
    return $false
}

function Get-ToolVersion([string]$ExePath, [string]$Flag = '--version') {
    if (-not $ExePath) { return $null }
    try {
        $out = & $ExePath $Flag 2>&1 | Out-String
        $m = [regex]::Matches($out, '(?i)version\s+([0-9]+\.[0-9]+\.[0-9]+)')
        if ($m.Count -gt 0) { return $m[$m.Count - 1].Groups[1].Value }
        $m2 = [regex]::Matches($out, '([0-9]+\.[0-9]+\.[0-9]+)')
        if ($m2.Count -gt 0) { return $m2[0].Groups[1].Value }
    } catch { }
    return $null
}

function Get-7ZipVersion([string]$ExePath) {
    if (-not $ExePath) { return $null }
    try {
        $out = & $ExePath 2>&1 | Out-String
        $m = [regex]::Match($out, '(?i)7-Zip\s+([0-9]+\.[0-9]+)')
        if ($m.Success) { return $m.Groups[1].Value }
    } catch { }
    return $null
}

function Compare-ToolVersion([string]$Actual, [string]$Minimum) {
    if (-not $Actual) { return 0 }
    try {
        $a = $Actual
        $m = $Minimum
        while (($a -split '\.').Count -lt 3) { $a += '.0' }
        while (($m -split '\.').Count -lt 3) { $m += '.0' }
        return ([version]$a).CompareTo([version]$m)
    } catch { return 0 }
}

function Test-ToolVersions {
    Say (T 'ToolCheck') 'Cyan'
    Log "Tool version check (strict=$($Script:STRICT_VERSIONS))"
    $problems = 0

    if (-not $Script:ADB_PATH) {
        Say "  adb      : $((T 'ToolMissing'))" 'Red'
        LogErr "adb not found"
        $problems++
    } else {
        $v = Get-ToolVersion $Script:ADB_PATH
        $Script:ADB_VER = $v
        if (-not $v) {
            Say "  adb      : $((T 'VersionUnknown'))  ($($Script:ADB_PATH))" 'Yellow'
            LogWarn "adb version unknown"
            $problems++
        } elseif ((Compare-ToolVersion $v '33.0.0') -lt 0) {
            Say ("  adb      : $v  " + ((T 'VersionTooOld') -f '33.0.0')) 'Yellow'
            LogWarn "adb version too old: $v (need >= 33.0.0)"
            $problems++
        } else {
            Say "  adb      : $v  ($($Script:ADB_PATH))" 'Green'
            Log "adb: $v"
        }
    }

    if (-not $Script:FASTBOOT_PATH) {
        Say "  fastboot : $((T 'ToolMissing'))" 'Red'
        LogErr "fastboot not found"
        $problems++
    } else {
        $v = Get-ToolVersion $Script:FASTBOOT_PATH
        $Script:FASTBOOT_VER = $v
        if (-not $v) {
            Say "  fastboot : $((T 'VersionUnknown'))  ($($Script:FASTBOOT_PATH))" 'Yellow'
            LogWarn "fastboot version unknown"
            $problems++
        } elseif ((Compare-ToolVersion $v '33.0.0') -lt 0) {
            Say ("  fastboot : $v  " + ((T 'VersionTooOld') -f '33.0.0')) 'Yellow'
            LogWarn "fastboot version too old: $v (need >= 33.0.0)"
            $problems++
        } else {
            Say "  fastboot : $v  ($($Script:FASTBOOT_PATH))" 'Green'
            Log "fastboot: $v"
        }
    }

    if ($Script:SEVENZIP) {
        $v = Get-7ZipVersion $Script:SEVENZIP
        $Script:SEVENZIP_VER = $v
        if (-not $v) {
            Say "  7-Zip    : $((T 'VersionUnknown'))  ($($Script:SEVENZIP))" 'Yellow'
            LogWarn "7-Zip version unknown"
            $problems++
        } elseif ((Compare-ToolVersion $v '22.00') -lt 0) {
            Say ("  7-Zip    : $v  " + ((T 'VersionTooOld') -f '22.00')) 'Yellow'
            LogWarn "7-Zip version too old: $v (need >= 22.00)"
            $problems++
        } else {
            Say "  7-Zip    : $v  ($($Script:SEVENZIP))" 'Green'
            Log "7-Zip: $v"
        }
    } else {
        Say "  7-Zip    : $((T 'ToolMissing'))" 'Yellow'
        LogWarn "7-Zip not found"
    }

    return $problems
}

# ==============================================================================
# Fastboot / ADB wrappers
# ==============================================================================
function Format-Args([string[]]$Args) {
    return ($Args | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
}

function Invoke-Fb {
    param(
        [int]$TimeoutSec = 30,
        [switch]$Tolerant,
        [Parameter(ValueFromRemainingArguments=$true)][string[]]$Args
    )
    $cmdArgs = @()
    if ($Script:Serial) { $cmdArgs += @('-s', $Script:Serial) }
    $cmdArgs += $Args
    Log "fastboot $($Args -join ' ')"

    $proc = New-Object System.Diagnostics.Process
    $proc.StartInfo.FileName               = $Script:FASTBOOT_PATH
    $proc.StartInfo.Arguments              = Format-Args $cmdArgs
    $proc.StartInfo.RedirectStandardOutput = $true
    $proc.StartInfo.RedirectStandardError  = $true
    $proc.StartInfo.UseShellExecute        = $false
    $proc.StartInfo.CreateNoWindow         = $true

    try { [void]$proc.Start() } catch {
        LogErr "Cannot start fastboot: $_"
        return $false
    }

    $outTask = $proc.StandardOutput.ReadToEndAsync()
    $errTask = $proc.StandardError.ReadToEndAsync()

    if (-not $proc.WaitForExit($TimeoutSec * 1000)) {
        try { $proc.Kill() } catch { }
        try { $proc.Dispose() } catch { }
        LogErr "fastboot TIMEOUT after ${TimeoutSec}s"
        return $false
    }

    try { [void]$outTask.Wait(2000) } catch { }
    try { [void]$errTask.Wait(2000) } catch { }

    $out = try { $outTask.Result } catch { '' }
    $err = try { $errTask.Result } catch { '' }
    $exitCode = $proc.ExitCode
    try { $proc.Dispose() } catch { }

    if ($out) { LogRaw "  fb stdout: $($out.Trim())" }
    if ($err) { LogRaw "  fb stderr: $($err.Trim())" }
    if ($exitCode -ne 0) {
        if ($Tolerant) { Log "fastboot exit=$exitCode (tolerated)"; return $true }
        LogWarn "fastboot exit code: $exitCode"
        return $false
    }
    return $true
}

function Invoke-Adb {
    param(
        [int]$TimeoutSec = 30,
        [Parameter(ValueFromRemainingArguments=$true)][string[]]$Args
    )
    $cmdArgs = @()
    if ($Script:Serial) { $cmdArgs += @('-s', $Script:Serial) }
    $cmdArgs += $Args
    Log "adb $($Args -join ' ')"

    $proc = New-Object System.Diagnostics.Process
    $proc.StartInfo.FileName               = $Script:ADB_PATH
    $proc.StartInfo.Arguments              = Format-Args $cmdArgs
    $proc.StartInfo.RedirectStandardOutput = $true
    $proc.StartInfo.RedirectStandardError  = $true
    $proc.StartInfo.UseShellExecute        = $false
    $proc.StartInfo.CreateNoWindow         = $true

    try { [void]$proc.Start() } catch {
        LogErr "Cannot start adb: $_"
        return $false
    }

    $outTask = $proc.StandardOutput.ReadToEndAsync()
    $errTask = $proc.StandardError.ReadToEndAsync()

    if (-not $proc.WaitForExit($TimeoutSec * 1000)) {
        try { $proc.Kill() } catch { }
        try { $proc.Dispose() } catch { }
        LogErr "adb TIMEOUT after ${TimeoutSec}s"
        return $false
    }

    try { [void]$outTask.Wait(2000) } catch { }
    try { [void]$errTask.Wait(2000) } catch { }

    $out = try { $outTask.Result } catch { '' }
    $err = try { $errTask.Result } catch { '' }
    $exitCode = $proc.ExitCode
    try { $proc.Dispose() } catch { }

    if ($out) { LogRaw "  adb stdout: $($out.Trim())" }
    if ($err) { LogRaw "  adb stderr: $($err.Trim())" }
    if ($exitCode -ne 0) { LogWarn "adb exit code: $exitCode"; return $false }
    return $true
}

function Invoke-FbFlash {
    param([Parameter(ValueFromRemainingArguments=$true)][string[]]$Args)
    if (-not (Invoke-Fb -TimeoutSec $Script:FLASH_TIMEOUT @Args)) {
        LogErr "fb_flash FAILED: fastboot $($Args -join ' ')"
        Say (T 'Error') 'Red'
        Say "  fastboot $($Args -join ' ') FAILED. See log: $($Script:LOG)" 'Red'
        Say '  DO NOT REBOOT the device.' 'Red'
        return $false
    }
    Log "fb_flash OK: fastboot $($Args -join ' ')"
    return $true
}

function Get-AdbDevices {
    $cmdArgs = @()
    if ($Script:Serial) { $cmdArgs += @('-s', $Script:Serial) }
    $cmdArgs += 'devices'
    return (& $Script:ADB_PATH @cmdArgs 2>$null)
}

function Get-FastbootDevices {
    $cmdArgs = @()
    if ($Script:Serial) { $cmdArgs += @('-s', $Script:Serial) }
    $cmdArgs += 'devices'
    return (& $Script:FASTBOOT_PATH @cmdArgs 2>$null)
}

function Wait-Adb {
    param([int]$Timeout = $Script:WAIT_ADB)
    Write-Host -NoNewline (T 'WaitAdb')
    for ($i = 0; $i -lt $Timeout; $i++) {
        $devs = Get-AdbDevices | Select-Object -Skip 1 | ForEach-Object { $_.Trim() } | Where-Object { $_ -match '\s(device|recovery)$' }
        if ($devs) {
            Say " $((T 'Ok'))" 'Green'
            Log "ADB found: $($devs -join ', ')"
            return $true
        }
        Write-Host -NoNewline '.'
        Start-Sleep -Seconds 1
    }
    Say " $((T 'Timeout'))" 'Red'
    LogErr "Wait-Adb TIMEOUT ($Timeout s)"
    return $false
}

function Wait-Fastboot {
    param([int]$Timeout = $Script:WAIT_FASTBOOT)
    Write-Host -NoNewline (T 'WaitFastboot')
    for ($i = 0; $i -lt $Timeout; $i++) {
        $devs = Get-FastbootDevices | ForEach-Object { $_.Trim() } | Where-Object { $_ -match '\sfastbootd?$' }
        if ($devs) {
            Say " $((T 'Ok'))" 'Green'
            Log "Fastboot found: $($devs -join ', ')"
            return $true
        }
        Write-Host -NoNewline '.'
        Start-Sleep -Seconds 1
    }
    Say " $((T 'Timeout'))" 'Red'
    LogErr "Wait-Fastboot TIMEOUT ($Timeout s)"
    return $false
}

function Get-FastbootVar([string]$name) {
    $cmdArgs = @()
    if ($Script:Serial) { $cmdArgs += @('-s', $Script:Serial) }
    $cmdArgs += @('getvar', $name)
    $out = & $Script:FASTBOOT_PATH @cmdArgs 2>&1 | Out-String
    if ($out -match "$name\s*:\s*([^\s\r\n]+)") { return $Matches[1].Trim() }
    return $null
}

function Get-CurrentSlot {
    $v = Get-FastbootVar 'current-slot'
    Log "current-slot = $v"
    if ($v -match '^[ab]') { return $v.Substring(0,1) }
    LogWarn "current-slot not detected, fallback 'a'"
    return 'a'
}

function Get-SlotCount {
    $v = Get-FastbootVar 'slot-count'
    Log "slot-count = $v"
    if ($v) {
        try { return [int]$v } catch { LogWarn "slot-count unparseable: '$v', assuming A/B"; return 2 }
    }
    return 2
}

function Test-Userspace {
    $v = Get-FastbootVar 'is-userspace'
    Log "is-userspace = $v"
    return ($v -eq 'yes')
}

function Test-BootloaderUnlocked {
    Say (T 'CheckingBl') 'Cyan'
    $u = Get-FastbootVar 'unlocked'
    $s = Get-FastbootVar 'secure'
    $a = Get-FastbootVar 'get_unlock_ability'
    Log "Bootloader: unlocked=$u secure=$s get_unlock_ability=$a"
    if ($u -eq 'yes') { Say "  $((T 'BlUnlocked'))" 'Green'; Log "Bootloader UNLOCKED (unlocked=yes)"; return $true }
    if ($s -eq 'no')  { Say "  $((T 'BlUnlocked'))" 'Green'; Log "Bootloader UNLOCKED (secure=no)"; return $true }
    if ($a -eq '0')   { Say "  $((T 'BlOemDisabled'))" 'Red'; LogErr "OEM Unlock disabled"; return $false }
    Say "  $((T 'BlLocked'))" 'Red'
    LogErr "Bootloader LOCKED"
    return $false
}

function Get-SysPart([string]$slot) {
    if ($Script:IS_AB) { return "system_$slot" } else { return 'system' }
}

