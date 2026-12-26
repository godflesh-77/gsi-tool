# ==============================================================================
# Super reconstruction
# ==============================================================================
function Invoke-FreeSuperSpace {
    param([string]$Slot, [string]$SystemImg)
    Log "=== Invoke-FreeSuperSpace slot=$Slot img=$SystemImg ==="
    if (-not $Slot) { $Slot = $Script:CURRENT_SLOT }
    if (-not $SystemImg -or -not (Test-Path -LiteralPath $SystemImg)) {
        LogErr 'SYSTEM_IMG not set or missing'
        Say 'SYSTEM_IMG not set or missing' 'Red'; return $false
    }
    $integrity = Test-SparseIntegrity $SystemImg
    Log "Sparse integrity: $integrity"
    if ($integrity -match '^suspect:') {
        Say "Sparse image looks suspicious: $integrity" 'Yellow'
        if (-not (Confirm (T 'ContinueAnyway'))) { return $false }
    } elseif ($integrity -eq 'error') {
        Say 'Sparse integrity check error' 'Yellow'
    }
    $rawSize = Get-ImageSize $SystemImg
    if ($rawSize -le 0) { LogErr 'Cannot detect image size'; Say 'Cannot detect image size' 'Red'; return $false }
    $partSize = Get-PartitionSize $rawSize
    Log "raw=$rawSize part=$partSize (margin=$($Script:MARGIN_MB)MB)"
    Say ("raw=$rawSize, part=$partSize (margin=$($Script:MARGIN_MB)MB)") 'Gray'

    if (-not (Invoke-VerifyImageSha $SystemImg)) { return $false }

    $tpart = Get-SysPart $Slot
    $opp = if ($Slot -eq 'a') { 'b' } else { 'a' }

    # All confirmations happen HERE, while we are still in the bootloader:
    # vbmeta is a physical partition and cannot be flashed from fastbootd.
    Say '--------------------------------------------------------' 'Cyan'
    Say (T 'RebuildSuper') 'Cyan'
    Say ((T 'TargetPart') -f $tpart) 'Gray'
    Say ((T 'NewSize') -f $partSize) 'Gray'
    Say (T 'NotTouching') 'Gray'
    Say '--------------------------------------------------------' 'Cyan'
    if (-not (Confirm)) { Log 'Rebuild cancelled by user'; return $false }

    if ($partSize -gt 4GB) {
        Say (T 'SuperBigWarn') 'Yellow'
        if (-not (Confirm)) { return $false }
    }

    if (-not (Invoke-VbmetaFlash)) { return $false }

    if (-not (Test-Userspace)) {
        Say (T 'RebootToFb') 'Cyan'
        Log (T 'NotInFbReboot')
        [void](Invoke-Fb -Tolerant 'reboot' 'fastboot')
        if (-not (Wait-Fastboot)) { return $false }
    }

    Log "Deleting logical partitions (system/product/system_ext) in slots $Slot/$opp"
    if ($Script:IS_AB) {
        foreach ($s in @($Slot, $opp)) {
            foreach ($p in @('system','product','system_ext')) {
                [void](Invoke-Fb 'delete-logical-partition' "${p}_${s}")
            }
        }
    } else {
        foreach ($p in @('system','product','system_ext')) {
            [void](Invoke-Fb 'delete-logical-partition' $p)
        }
    }

    Log "Creating $tpart size=$partSize"
    Say "Creating $tpart ($partSize bytes)..." 'Cyan'
    if (-not (Invoke-Fb 'create-logical-partition' $tpart "$partSize")) {
        LogErr "create-logical-partition failed"
        Say (T 'CreateFailed') 'Red'
        Say (T 'CreateFailed2') 'Red'
        return $false
    }
    Log "Partition $tpart recreated: $partSize bytes"
    return $true
}

# ==============================================================================
# vbmeta
# ==============================================================================
function Confirm-Vbmeta {
    # PREPARE stage only: checks the file, warns, asks. The actual flashing
    # happens later in Invoke-VbmetaFlash — after SHA256 verification and
    # the user's final confirmation of the rebuild.
    $vb = Join-Path $PSScriptRoot 'vbmeta.img'
    if (-not (Test-Path -LiteralPath $vb)) {
        LogWarn 'vbmeta.img not found, asking user'
        Say (T 'VbMissing') 'Yellow'
        return (Confirm (T 'VbContinueNo'))
    }
    if (Test-Userspace) {
        LogWarn 'In Fastbootd, vbmeta is a physical partition'
        Say (T 'VbInUserspace') 'Yellow'
    }
    Log "vbmeta.img found ($vb), will flash after image verification"
    $Script:VBMETA_PENDING = $true
    return $true
}

function Invoke-VbmetaFlash {
    if (-not $Script:VBMETA_PENDING) { return $true }
    $vb = Join-Path $PSScriptRoot 'vbmeta.img'
    Log "Flashing vbmeta: $vb"
    Say (T 'VbFlashing') 'Cyan'
    if (-not (Invoke-FbFlash '--disable-verity' '--disable-verification' 'flash' 'vbmeta' $vb)) {
        $Script:VBMETA_PENDING = $false
        return (Confirm (T 'VbContinueNo'))
    }
    $vbs = Join-Path $PSScriptRoot 'vbmeta_system.img'
    if (Test-Path -LiteralPath $vbs) {
        Log "Flashing vbmeta_system: $vbs"
        Say (T 'VbFlashing') 'Cyan'
        if (-not (Invoke-FbFlash '--disable-verity' '--disable-verification' 'flash' 'vbmeta_system' $vbs)) {
            $Script:VBMETA_PENDING = $false
            return (Confirm (T 'VbContinueNo'))
        }
        Log 'vbmeta_system flashed OK'
    }
    $Script:VBMETA_PENDING = $false
    Log 'vbmeta flashed OK'
    return $true
}

# ==============================================================================
# Backup /data via ADB stream
# ==============================================================================
function Backup-DataStream {
    Clear-Host
    Log "=== Backup-DataStream ==="
    Say (T 'BackupTitle') 'Cyan'

    if (-not $Script:SEVENZIP) {
        Say (T 'BackupNo7Zip') 'Red'
        LogErr 'Backup requires 7-Zip'
        Pause; return
    }
    if (-not (Wait-Adb)) { Pause; return }

    Say (T 'BackupWarning') 'Yellow'
    Say (T 'BackupCriticalWarn') 'Yellow'
    Say (T 'BackupCriticalHint') 'Yellow'

    # --- mount check ---
    Log "Mount check: /data"
    $mountArgs = @()
    if ($Script:Serial) { $mountArgs += @('-s', $Script:Serial) }
    $mountArgs += @('shell', "mount | grep -E '/data|f2fs|ext4' || true")
    try {
        $mountOut = & $Script:ADB_PATH @mountArgs 2>&1 | Out-String
        if ($mountOut) { LogRaw "mount: $($mountOut.Trim())" }
    } catch { LogWarn "mount check failed: $_" }
    Say (T 'BackupMountOk') 'Gray'
    if (-not (Confirm (T 'BackupMountAsk'))) { Log 'Backup cancelled at mount prompt'; return }

    # --- excludes support probe ---
    $excludes = '--exclude=media --exclude=dalvik-cache --exclude=tombstones --exclude=dropbox'
    $probeArgs = @()
    if ($Script:Serial) { $probeArgs += @('-s', $Script:Serial) }
    $probeArgs += @('shell', "echo ADB_OK; if tar --help 2>&1 | grep -q -- '--exclude'; then echo RC=0; else echo RC=1; fi")
    $probeOut = ''
    try { $probeOut = & $Script:ADB_PATH @probeArgs 2>&1 | Out-String } catch { }
    if ($probeOut -notmatch 'ADB_OK') {
        LogErr "adb shell probe failed (adb lost connection?)"
        Say ((T 'BackupFailed') -f $Script:LOG) 'Red'
        Pause; return
    }
    $useExcludes = ($probeOut -match 'RC=0\s*$')
    if (-not $useExcludes) {
        LogWarn 'tar --exclude not supported, doing full backup'
        Say (T 'BackupNoExcl') 'Yellow'
        $excludes = ''
    }

    # --- output path ---
    $backupDir = Join-Path $PSScriptRoot ("backups\data_" + (Get-Date -Format 'yyyyMMdd_HHmmss'))
    New-Item -ItemType Directory -Path $backupDir -Force | Out-Null
    $outFile = Join-Path $backupDir 'userdata_backup.tar.7z'
    Log "Backup target: $outFile"

    $remoteTar = "tar -c -C /data $excludes ."

    # --- start adb exec-out tar ---
    $adbArgs = @()
    if ($Script:Serial) { $adbArgs += @('-s', $Script:Serial) }
    $adbArgs += @('exec-out', $remoteTar)

    $adbProc = New-Object System.Diagnostics.Process
    $adbProc.StartInfo.FileName               = $Script:ADB_PATH
    $adbProc.StartInfo.Arguments              = Format-Args $adbArgs
    $adbProc.StartInfo.RedirectStandardOutput = $true
    $adbProc.StartInfo.RedirectStandardError  = $false
    $adbProc.StartInfo.UseShellExecute        = $false
    $adbProc.StartInfo.CreateNoWindow         = $true

    # --- start 7z (stream writer) ---
    $szProc = New-Object System.Diagnostics.Process
    $szProc.StartInfo.FileName               = $Script:SEVENZIP
    $szProc.StartInfo.Arguments              = "a -sidata.tar -t7z -mx=9 -bso0 -bsp0 `"$outFile`""
    $szProc.StartInfo.RedirectStandardInput  = $true
    $szProc.StartInfo.RedirectStandardOutput = $false
    $szProc.StartInfo.RedirectStandardError  = $false
    $szProc.StartInfo.UseShellExecute        = $false
    $szProc.StartInfo.CreateNoWindow         = $true

    $started = $false
    try {
        Log "Starting adb exec-out tar"
        [void]$adbProc.Start()
        Log "Starting 7z (writer)"
        [void]$szProc.Start()
        $started = $true

        $buffer      = New-Object byte[] 65536
        $totalBytes  = [UInt64]0
        $lastUpdate  = [DateTime]::UtcNow
        $sw          = [System.Diagnostics.Stopwatch]::StartNew()

        while (($read = $adbProc.StandardOutput.BaseStream.Read($buffer, 0, $buffer.Length)) -gt 0) {
            $szProc.StandardInput.BaseStream.Write($buffer, 0, $read)
            $totalBytes += $read
            if (([DateTime]::UtcNow - $lastUpdate).TotalMilliseconds -ge 500) {
                $mb    = [Math]::Round($totalBytes / 1MB, 1)
                $speed = if ($sw.Elapsed.TotalSeconds -gt 0) { [Math]::Round($totalBytes / 1MB / $sw.Elapsed.TotalSeconds, 1) } else { 0 }
                Write-Progress -Activity (T 'BackupProgress') `
                               -Status   ((T 'BackupStatusFmt') -f $mb, $speed) `
                               -PercentComplete -1
                $lastUpdate = [DateTime]::UtcNow
            }
        }
        Log "adb stdout EOF, total=$totalBytes bytes"

        $szProc.StandardInput.BaseStream.Flush()
        $szProc.StandardInput.Close()
        $adbProc.WaitForExit()
        $szProc.WaitForExit()
        Write-Progress -Activity (T 'BackupProgress') -Completed

        $adbRc = $adbProc.ExitCode
        $szRc  = $szProc.ExitCode
        try { $adbProc.Dispose() } catch { }
        try { $szProc.Dispose()  } catch { }

        Log "adb exit=$adbRc  7z exit=$szRc"

        # Both must succeed. If adb died mid-stream, 7z happily returns 0 with
        # a truncated archive — reject that case explicitly.
        if ($adbRc -ne 0 -or $szRc -ne 0) {
            LogErr "Backup pipeline failed: adb=$adbRc  7z=$szRc"
            Say ((T 'BackupFailed') -f $Script:LOG) 'Red'
            if (Test-Path -LiteralPath $outFile) {
                try { Remove-Item -LiteralPath $outFile -Force -ErrorAction SilentlyContinue } catch { }
                LogWarn "Removed incomplete archive: $outFile"
            }
            Pause; return
        }

        # 0-byte archive protection (defensive)
        if ((Test-Path -LiteralPath $outFile) -and ((Get-Item -LiteralPath $outFile).Length -eq 0)) {
            LogErr "Backup produced 0-byte archive"
            Say ((T 'BackupFailed') -f $Script:LOG) 'Red'
            try { Remove-Item -LiteralPath $outFile -Force -ErrorAction SilentlyContinue } catch { }
            Pause; return
        }

        if (Test-Path -LiteralPath $outFile) {
            $sz = (Get-Item -LiteralPath $outFile).Length
            $mb = [Math]::Round($sz / 1MB, 1)
            Say ((T 'BackupDone') -f $outFile, $mb) 'Green'
            Log "Backup OK: $outFile ($sz bytes)"
        }
        Pause
    } catch {
        LogErr "Backup exception: $_"
        Say ((T 'BackupFailed') -f $Script:LOG) 'Red'
        Write-Progress -Activity (T 'BackupProgress') -Completed
        if ($started) {
            try { if (-not $adbProc.HasExited) { $adbProc.Kill() } } catch { }
            try { if (-not $szProc.HasExited)  { $szProc.Kill()  } } catch { }
        }
        # Release handles even if Kill failed or was never needed
        try { $adbProc.Dispose() } catch { }
        try { $szProc.Dispose()  } catch { }
        # Remove incomplete archive
        if ($outFile -and (Test-Path -LiteralPath $outFile)) {
            try { Remove-Item -LiteralPath $outFile -Force -ErrorAction SilentlyContinue } catch { }
            LogWarn "Removed incomplete archive: $outFile"
        }
        Pause
    }
}

# ==============================================================================
# GKI / Emergency
# ==============================================================================

function Backup-CriticalPartitions {
    Clear-Host
    Log "=== Backup-CriticalPartitions ==="
    Say (T 'PartBackupTitle') 'Cyan'
    Say (T 'PartBackupInfo')  'Gray'

    if (-not (Wait-Adb)) { Pause; return }

    # Root check
    $idArgs = @()
    if ($Script:Serial) { $idArgs += @('-s', $Script:Serial) }
    $idArgs += @('shell', 'id')
    $idOut = ''
    try { $idOut = & $Script:ADB_PATH @idArgs 2>&1 | Out-String } catch { }
    if ($idOut -notmatch 'uid=0') {
        LogErr "root required (id: $($idOut.Trim()))"
        Say (T 'PartBackupRootWarn') 'Yellow'
        Say (T 'PartBackupNoRoot')   'Red'
        Pause; return
    }

    $backupDir = Join-Path $PSScriptRoot ("backups\partitions_" + (Get-Date -Format 'yyyyMMdd_HHmmss'))
    New-Item -ItemType Directory -Path $backupDir -Force | Out-Null
    Log "Partition backup target: $backupDir"

    $parts = @('nvram','persist','modemst1','modemst2','fsg','fsc','misc','bluetooth','oem')
    $meta  = @()
    $meta += "Generated: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
    $meta += "Tool version: $($Script:TOOL_VERSION)"
    $meta += "Serial: $(if ($Script:Serial) { $Script:Serial } else { '(auto)' })"
    $meta += ""
    $meta += ("{0,-12} {1,14}  {2}" -f 'Partition','Size(bytes)','SHA256')

    $okCount = 0
    foreach ($p in $parts) {
        # existence check
        $chkArgs = @()
        if ($Script:Serial) { $chkArgs += @('-s', $Script:Serial) }
        $chkArgs += @('shell', "[ -e /dev/block/by-name/$p ] && echo YES || echo NO")
        $chk = ''
        try { $chk = & $Script:ADB_PATH @chkArgs 2>&1 | Out-String } catch { }
        if ($chk -notmatch 'YES') {
            LogWarn "Partition not present: $p"
            Say ((T 'PartBackupNoPart') -f $p) 'Yellow'
            continue
        }

        Say ((T 'PartBackupProgress') -f $p) 'Cyan'
        $outFile = Join-Path $backupDir "$p.img.gz"

        $ddArgs = @()
        if ($Script:Serial) { $ddArgs += @('-s', $Script:Serial) }
        $ddArgs += @('exec-out', "dd if=/dev/block/by-name/$p bs=1M")

        $adbProc = New-Object System.Diagnostics.Process
        $adbProc.StartInfo.FileName               = $Script:ADB_PATH
        $adbProc.StartInfo.Arguments              = Format-Args $ddArgs
        $adbProc.StartInfo.RedirectStandardOutput = $true
        $adbProc.StartInfo.RedirectStandardError  = $true
        $adbProc.StartInfo.UseShellExecute        = $false
        $adbProc.StartInfo.CreateNoWindow         = $true

        $fs = $null; $gz = $null
        try {
            [void]$adbProc.Start()
            $errTask = $adbProc.StandardError.ReadToEndAsync()
            $fs = [IO.File]::Create($outFile)
            $gz = New-Object System.IO.Compression.GZipStream($fs, [System.IO.Compression.CompressionLevel]::Optimal)

            $buffer = New-Object byte[] 65536
            $total  = [UInt64]0
            while (($read = $adbProc.StandardOutput.BaseStream.Read($buffer, 0, $buffer.Length)) -gt 0) {
                $gz.Write($buffer, 0, $read)
                $total += $read
            }
            $gz.Close(); $gz = $null
            $fs.Close(); $fs = $null
            $adbProc.WaitForExit()

            if ($adbProc.ExitCode -ne 0) {
                LogErr "dd exit code: $($adbProc.ExitCode) for $p"
                if (Test-Path -LiteralPath $outFile) { Remove-Item -LiteralPath $outFile -Force -EA SilentlyContinue }
                continue
            }
            if ($total -eq 0) {
                LogWarn "Zero bytes read for $p (empty or inaccessible)"
                if (Test-Path -LiteralPath $outFile) { Remove-Item -LiteralPath $outFile -Force -EA SilentlyContinue }
                continue
            }

            $hash = (Get-FileHash -LiteralPath $outFile -Algorithm SHA256).Hash.ToLower()
            $csz  = (Get-Item -LiteralPath $outFile).Length
            $meta += ("{0,-12} {1,14}  {2}" -f "$p.gz", $csz, $hash)
            $meta += ("  (raw: $total bytes)")
            Log "Backup OK: $p -> $outFile ($total raw, $csz gz, sha=$hash)"
            $okCount++
        } catch {
            LogErr "Backup failed for $p : $_"
            if ($gz) { try { $gz.Close() } catch { } }
            if ($fs) { try { $fs.Close() } catch { } }
            if (-not $adbProc.HasExited) { try { $adbProc.Kill() } catch { } }
            if (Test-Path -LiteralPath $outFile) { Remove-Item -LiteralPath $outFile -Force -EA SilentlyContinue }
        } finally {
            try { $adbProc.Dispose() } catch { }
        }
    }

    $metaFile = Join-Path $backupDir 'metadata.txt'
    $meta | Set-Content -LiteralPath $metaFile -Encoding UTF8
    Log "Metadata written: $metaFile"

    if ($okCount -gt 0) {
        Say ((T 'PartBackupDone') -f $okCount, $backupDir) 'Green'
    } else {
        Say ((T 'PartBackupFailed') -f 'no partitions backed up') 'Red'
    }
    Pause
}

function Sideload-RecoveryZip {
    Clear-Host
    Log "=== Sideload-RecoveryZip ==="
    Say (T 'SideloadTitle') 'Cyan'

    $zips = @(Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.zip' -File -ErrorAction SilentlyContinue)
    if ($zips.Count -eq 0) {
        LogWarn "No .zip files found"
        Say (T 'SideloadNoZip') 'Red'
        Pause; return
    }

    while ($true) {
        Say (T 'SideloadSelect') 'Cyan'
        for ($i = 0; $i -lt $zips.Count; $i++) {
            Write-Host ("   {0}) {1}" -f ($i+1), $zips[$i].Name)
        }
        $zipFile = $null
        while ($true) {
            $r = Read-Host -Prompt (T 'Input')
            if ($r -eq '0') { return }
            $n = 0
            if ([int]::TryParse($r, [ref]$n) -and $n -ge 1 -and $n -le $zips.Count) {
                $zipFile = $zips[$n-1].FullName
                break
            }
            Say (T 'InvalidChoice') 'Yellow'
        }

        Log "Selected ZIP: $zipFile"
        Say (T 'SideloadReady') 'Yellow'
        $ans = Read-Host
        if ($ans -match '^(?i)reboot') {
            Log "Rebooting to sideload mode"
            Say (T 'SideloadReboot') 'Cyan'
            [void](Invoke-Adb 'reboot' 'sideload')
            Start-Sleep -Seconds 5
        } else {
            Say (T 'SideloadManual') 'Yellow'
        }

        $w = 0; $state = ''
        while ($w -lt 30) {
            $aArgs = @()
            if ($Script:Serial) { $aArgs += @('-s', $Script:Serial) }
            $aArgs += @('get-state')
            try { $state = (& $Script:ADB_PATH @aArgs 2>$null | Out-String).Trim() } catch { $state = '' }
            if ($state -eq 'device') { break }
            Start-Sleep -Seconds 1; $w++
        }
        if ($state -ne 'device') {
            LogErr "no adb device after reboot (state: '$state')"
            Say ((T 'SideloadFailed') -f (Split-Path $zipFile -Leaf)) 'Red'
            if (-not (Confirm (T 'SideloadAnother'))) { break }
            continue
        }

        $cmdArgs = @()
        if ($Script:Serial) { $cmdArgs += @('-s', $Script:Serial) }
        $cmdArgs += @('sideload', $zipFile)

        Log "adb sideload $zipFile"
        Say ((T 'Sideloading') -f (Split-Path $zipFile -Leaf)) 'Cyan'

        $proc = New-Object System.Diagnostics.Process
        $proc.StartInfo.FileName               = $Script:ADB_PATH
        $proc.StartInfo.Arguments              = Format-Args $cmdArgs
        $proc.StartInfo.RedirectStandardOutput = $true
        $proc.StartInfo.RedirectStandardError  = $true
        $proc.StartInfo.UseShellExecute        = $false
        $proc.StartInfo.CreateNoWindow         = $true

        try {
            [void]$proc.Start()
            $outTask = $proc.StandardOutput.ReadToEndAsync()

            $buffer = New-Object byte[] 1024
            $stream = $proc.StandardError.BaseStream
            $errText = ""
            while ($true) {
                $read = $stream.Read($buffer, 0, $buffer.Length)
                if ($read -le 0) { break }
                $str = [System.Text.Encoding]::UTF8.GetString($buffer, 0, $read)
                Write-Host -NoNewline $str
                $errText += $str
            }

            $proc.WaitForExit()
            $out = $outTask.Result
            if ($out) { Write-Host $out }

            $exitCode = $proc.ExitCode
            try { $proc.Dispose() } catch { }

            if ($exitCode -eq 0 -and $errText -match 'Total xfer: 1\.00x') {
                Log "Sideload OK: $zipFile"
                Say ((T 'SideloadDone') -f (Split-Path $zipFile -Leaf)) 'Green'
            } else {
                LogErr "Sideload failed: $zipFile (rc=$exitCode)"
                Say ((T 'SideloadFailed') -f (Split-Path $zipFile -Leaf)) 'Red'
            }
        } catch {
            LogErr "Sideload exception: $_"
            Say ((T 'SideloadFailed') -f (Split-Path $zipFile -Leaf)) 'Red'
            if (-not $proc.HasExited) { try { $proc.Kill() } catch { } }
            try { $proc.Dispose() } catch { }
        }

        if (-not (Confirm (T 'SideloadAnother'))) {
            break
        }
    }
    Pause
}

function Install-GkiKernels {
    Clear-Host
    Log "=== Install-GkiKernels ==="
    $boot = Select-BootImage -Mask 'boot*.img' -Prompt (T 'SelectBoot')
    if (-not $boot) { return }
    $vb = Select-BootImage -Mask 'vendor_boot*.img' -Prompt (T 'SelectVendor')
    if (-not $vb) { return }
    Log "boot=$boot vendor_boot=$vb"

    if (-not (Wait-Adb)) { Pause; return }
    [void](Invoke-Adb 'reboot' 'bootloader')
    if (-not (Wait-Fastboot)) { Pause; return }
    if (-not (Test-BootloaderUnlocked)) { Pause; return }

    $slot = Get-CurrentSlot
    if (Confirm ((T 'FlashToSlot') -f $slot)) {
        if (-not (Invoke-FbFlash 'flash' "boot_$slot" $boot)) { Pause; return }
        if (-not (Invoke-FbFlash 'flash' "vendor_boot_$slot" $vb)) { Pause; return }
        if (-not $Script:IS_AB) { [void](Invoke-Fb 'erase' 'cache') }
        Log "GKI kernels flashed OK"
    }
    Pause
}

function Restore-EmergencySlots {
    Clear-Host
    Log "=== Restore-EmergencySlots ==="
    $b = Select-BootImage -Mask 'boot*.img' -Prompt (T 'SelectStableBoot')
    if (-not $b) { return }
    $v = Select-BootImage -Mask 'vendor_boot*.img' -Prompt (T 'SelectStableVb')
    if (-not $v) { return }
    Log "boot=$b vendor_boot=$v"

    if (-not (Wait-Fastboot)) { Pause; return }
    if (-not (Test-BootloaderUnlocked)) { Pause; return }

    Log "Writing to both slots"
    if (-not (Invoke-FbFlash 'flash' 'boot_a'        $b)) { Pause; return }
    if (-not (Invoke-FbFlash 'flash' 'vendor_boot_a' $v)) { Pause; return }
    if (-not (Invoke-FbFlash 'flash' 'boot_b'        $b)) { Pause; return }
    if (-not (Invoke-FbFlash 'flash' 'vendor_boot_b' $v)) { Pause; return }
    [void](Invoke-Fb 'set_active' 'a')
    Log "Dual-slot restore OK"
    [void](Invoke-Fb 'reboot')
    Pause
    exit 0
}

